import Foundation

/// macOS 27 hält Apps nur dann sichtbar, wenn sie aus /Applications (oder einem
/// Unterordner davon) laufen. Apps aus ~/Applications, Downloads oder
/// ~/Library/Application Support versteckt es beim Einklappen immer.
public enum ApplicationsFolder {
    public static let defaultFolders = ["/Applications"]

    public static func contains(_ path: String, folders: [String] = defaultFolders) -> Bool {
        let resolved = normalized(path)
        return folders.contains { folder in
            resolved.hasPrefix(normalized(folder) + "/")
        }
    }

    /// Apples eigene Prozesse (Kontrollzentrum, SystemUIServer …).
    public static func isAppleSystem(bundlePath: String?, bundleIdentifier: String?) -> Bool {
        if let identifier = bundleIdentifier, identifier.hasPrefix("com.apple.") {
            return true
        }
        guard let path = bundlePath else { return false }
        let resolved = normalized(path)
        return ["/System/", "/usr/", "/Library/Apple/"].contains { resolved.hasPrefix($0) }
    }

    static func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }
}
