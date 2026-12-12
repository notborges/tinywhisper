import CryptoKit
import Foundation
import Observation

enum InstallError: LocalizedError {
    case http(Int)
    case checksum(String)
    case space(Int64)
    case occupied
    case noConverter
    case convert(String)

    var errorDescription: String? {
        switch self {
        case .http(let code): "The download failed (HTTP \(code))."
        case .checksum(let file): "\(file) did not match its checksum, so it was discarded."
        case .space(let bytes): "Not enough disk space: the download and conversion need \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) free."
        case .occupied: "The model name is already in use. Check the Models folder before downloading again."
        case .noConverter: "The converter is missing from the app. Rebuild Tinywhisper with make."
        case .convert(let message): "The conversion failed. \(message)"
        }
    }
}

/// Installs models: downloads the original weights from Hugging Face at the pinned revision, checks every file, converts
/// them with the fstt-convert tool inside the app, and moves the result into the Models folder. The download is
/// deleted afterwards. It keeps going while the main window is closed.
@MainActor @Observable
final class Installer {
    enum Phase: Equatable {
        case downloading(Double)
        case converting
        case failed(String)
    }

    struct Installed: Equatable {
        let linked: Bool
        let size: String
    }

    /// Each row observes just its own transfer.
    @Observable fileprivate final class Transfer { var phase: Phase? }
    private let transfers = Dictionary(uniqueKeysWithValues: ModelFile.allCases.map { ($0, Transfer()) })
    private(set) var scanned = false
    private(set) var files: [ModelFile: Installed] = [:]
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var jobs: [ModelFile: Task<Void, Never>] = [:]
    private let engine: Engine

    init(engine: Engine) { self.engine = engine }

    func phase(_ model: ModelFile) -> Phase? { transfers[model]?.phase }

    func installed(_ model: ModelFile?) -> Bool { model.flatMap { files[$0] } != nil }

    /// One snapshot for the sidebar, Home, Modes and Models. Resolving a user-supplied link
    /// can touch an external disk, so never do it during layout or hover.
    func refreshFiles() {
        refresh?.cancel()
        refresh = Task {
            let current = await Self.scan()
            guard !Task.isCancelled else { return }
            if files != current { files = current }
            scanned = true
        }
    }

    nonisolated private static func scan() async -> [ModelFile: Installed] {
        var result: [ModelFile: Installed] = [:]
        for model in ModelFile.allCases where model.installed {
            let url = model.url
            let linked = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
            let bytes = (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            result[model] = Installed(linked: linked, size: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
        }
        return result
    }

    func install(_ model: ModelFile) {
        guard jobs[model] == nil else { return }
        transfers[model]?.phase = .downloading(0)
        jobs[model] = Task { [weak self] in
            var failure: String?
            do {
                try await self?.run(model)
            } catch is CancellationError {
            } catch {
                failure = error.localizedDescription
            }
            self?.finish(model, failure: failure)
        }
    }

    func cancel(_ model: ModelFile) { jobs[model]?.cancel() }

    /// Removes the model file, or only the link when the model was added from elsewhere.
    func delete(_ model: ModelFile) throws {
        try Self.removeFile(at: model.url)
        engine.reload()
        refreshFiles()
    }

    /// Also safe if a folder has replaced the file since the last scan.
    nonisolated static func removeFile(at url: URL) throws {
        guard unlink(url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// A file added while the download ran takes precedence over the download.
    nonisolated static func publish(_ part: URL, to url: URL) throws {
        guard renamex_np(part.path, url.path, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw InstallError.occupied }
            throw InstallError.convert(String(cString: strerror(errno)))
        }
    }

    private func finish(_ model: ModelFile, failure: String?) {
        jobs[model] = nil
        transfers[model]?.phase = failure.map(Phase.failed)
        if failure != nil { refreshFiles() }
    }

    nonisolated private func run(_ model: ModelFile) async throws {
        let source = model.source
        let fm = FileManager.default
        guard let converter = Bundle.main.url(forAuxiliaryExecutable: "fstt-convert") else { throw InstallError.noConverter }
        try fm.createDirectory(at: Paths.models, withIntermediateDirectories: true)
        if (try? fm.attributesOfItem(atPath: model.url.path)) != nil { throw InstallError.occupied }
        let free = (try? Paths.models.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? .max
        let needed = source.size * 2
        if free < needed { throw InstallError.space(needed) }

        let dir = Paths.downloads.appendingPathComponent(model.rawValue, isDirectory: true)
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        var done: Int64 = 0
        let total = Double(max(source.size, 1))
        for file in source.files {
            try Task.checkCancellation()
            let dest = dir.appendingPathComponent(file.path)
            let base = done
            try await Self.download(source.url(file), to: dest, size: file.size) { [weak self] bytes in
                let fraction = min(Double(base + bytes) / total, 1)
                guard case .downloading(let last) = self?.transfers[model]?.phase, fraction > last else { return }
                self?.transfers[model]?.phase = .downloading(fraction)
            }
            guard try await Self.sha256(dest) == file.sha256 else { throw InstallError.checksum(file.path) }
            done += file.size
        }

        await MainActor.run { transfers[model]?.phase = .converting }
        let input = source.nemo.map { dir.appendingPathComponent($0) } ?? dir
        let part = Paths.models.appendingPathComponent(".\(model.rawValue).part")
        try? Self.removeFile(at: part)
        defer { try? Self.removeFile(at: part) }
        try Task.checkCancellation()
        try await Self.convert(converter, input: input, output: part)
        try Task.checkCancellation()
        try Self.publish(part, to: model.url)
        await MainActor.run {
            engine.reload()
            refreshFiles()
        }
    }

    private final class Running: @unchecked Sendable {
        private var cancelAction: (() -> Void)?
        private var cancelled = false
        var observation: NSKeyValueObservation?
        private let lock = NSLock()
        private var lastPercent = 0

        func advanced(bytes: Int64, size: Int64) -> Bool {
            let percent = Int(100 * min(1, Double(bytes) / Double(max(1, size))))
            return lock.withLock {
                guard percent > lastPercent else { return false }
                lastPercent = percent
                return true
            }
        }

        func onCancel(_ action: @escaping () -> Void) {
            let alreadyCancelled = lock.withLock {
                cancelAction = action
                return cancelled
            }
            if alreadyCancelled { action() }
        }

        func cancel() {
            let action = lock.withLock {
                cancelled = true
                return cancelAction
            }
            action?()
        }
    }

    private static func download(_ url: URL, to dest: URL, size: Int64,
                                 progress: @escaping @MainActor (Int64) -> Void) async throws {
        let running = Running()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                let task = URLSession.shared.downloadTask(with: url) { tmp, response, error in
                    if let error {
                        c.resume(throwing: (error as? URLError)?.code == .cancelled ? CancellationError() : error)
                        return
                    }
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard let tmp, status == 200 else {
                        c.resume(throwing: InstallError.http(status))
                        return
                    }
                    do {
                        try? FileManager.default.removeItem(at: dest)
                        try FileManager.default.moveItem(at: tmp, to: dest)
                        c.resume()
                    } catch {
                        c.resume(throwing: error)
                    }
                }
                running.observation = task.observe(\.countOfBytesReceived) { [weak running] t, _ in
                    let bytes = t.countOfBytesReceived
                    guard running?.advanced(bytes: bytes, size: size) == true else { return }
                    Task { @MainActor in progress(bytes) }
                }
                running.onCancel { task.cancel() }
                task.resume()
            }
        } onCancel: {
            running.cancel()
        }
        running.observation = nil
    }

    nonisolated private static func sha256(_ url: URL) async throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func convert(_ tool: URL, input: URL, output: URL) async throws {
        let running = Running()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                let p = Process()
                p.executableURL = tool
                p.arguments = [input.path, output.path]
                let err = Pipe()
                p.standardError = err
                p.standardOutput = FileHandle.nullDevice
                p.terminationHandler = { p in
                    let message = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if p.terminationReason == .uncaughtSignal {
                        c.resume(throwing: CancellationError())
                    } else if p.terminationStatus != 0 {
                        c.resume(throwing: InstallError.convert(message.components(separatedBy: "\n").last ?? ""))
                    } else {
                        c.resume()
                    }
                }
                do {
                    try p.run()
                    running.onCancel { if p.isRunning { p.terminate() } }
                } catch {
                    c.resume(throwing: error)
                }
            }
        } onCancel: {
            running.cancel()
        }
    }
}
