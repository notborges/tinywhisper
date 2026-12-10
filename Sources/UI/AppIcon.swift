import AppKit

/// The icon of the installed app with this bundle identifier.
func appIcon(_ bundleID: String?) -> NSImage? {
    guard let id = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
    return NSWorkspace.shared.icon(forFile: url.path)
}
