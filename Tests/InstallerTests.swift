import Foundation
import Testing
@testable import tinywhisper

@Test func deletingAModelLeavesFoldersAndLinkTargetsAlone() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = root.appendingPathComponent(ModelFile.cohere.rawValue)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }

    let original = root.appendingPathComponent("original")
    try Data([1]).write(to: original)
    try fm.createSymbolicLink(at: model, withDestinationURL: original)
    try Installer.removeFile(at: model)
    #expect(!fm.fileExists(atPath: model.path))
    #expect(try Data(contentsOf: original) == Data([1]))

    try fm.createDirectory(at: model, withIntermediateDirectories: false)
    let child = model.appendingPathComponent("keep")
    try Data([2]).write(to: child)
    #expect(throws: POSIXError.self) { try Installer.removeFile(at: model) }
    #expect(try Data(contentsOf: child) == Data([2]))
}

@Test func downloadPreservesAModelAddedDuringConversion() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }

    let part = root.appendingPathComponent(".download.part")
    let model = root.appendingPathComponent(ModelFile.cleanup.rawValue)
    try Data([1]).write(to: part)
    try Data([2]).write(to: model)
    #expect(throws: InstallError.self) { try Installer.publish(part, to: model) }
    #expect(try Data(contentsOf: model) == Data([2]))

    try Installer.removeFile(at: model)
    try Installer.publish(part, to: model)
    #expect(try Data(contentsOf: model) == Data([1]))
    #expect(!fm.fileExists(atPath: part.path))
}
