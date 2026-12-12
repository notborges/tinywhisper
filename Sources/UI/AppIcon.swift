import AppKit

/// Resolve each bundle once across History, Home and Modes. Launch Services and icon lookups
/// otherwise repeat on every hover and every change to a mode's name.
@MainActor final class AppDetails {
    private static let cache: NSCache<NSString, AppDetails> = {
        let c = NSCache<NSString, AppDetails>()
        c.countLimit = 48
        return c
    }()

    let icon: NSImage?
    let name: String

    private init(_ id: String) {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) }
        name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
    }

    static func lookup(_ id: String) -> AppDetails {
        if let value = cache.object(forKey: id as NSString) { return value }
        let value = AppDetails(id)
        cache.setObject(value, forKey: id as NSString)
        return value
    }

    static func clear() { cache.removeAllObjects() }
}

@MainActor func appIcon(_ bundleID: String?) -> NSImage? {
    bundleID.flatMap { AppDetails.lookup($0).icon }
}
