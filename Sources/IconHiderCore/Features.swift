import Foundation

// MARK: - Automatisch wieder verstecken

/// Nach dem Zeigen verschwinden die Icons nach dieser Zeit von selbst.
public enum AutoHideDelay: Int, CaseIterable, Sendable {
    case off = 0
    case seconds5 = 5
    case seconds10 = 10
    case seconds20 = 20
    case seconds30 = 30
    case seconds60 = 60

    public var title: String {
        self == .off ? "Aus" : "\(rawValue) s"
    }

    public var interval: TimeInterval? {
        self == .off ? nil : TimeInterval(rawValue)
    }
}

public enum AutoHide {
    /// So lange wird nachgefragt, wenn gerade nicht versteckt werden darf.
    public static let recheckInterval: TimeInterval = 2

    /// Nicht verstecken, solange du in der Menüleiste bist oder ein Menü bzw.
    /// Popover offen ist – sonst verschwände das Icon unter dir.
    public static func mayHide(pointerInMenuBar: Bool, menuOrPopoverOpen: Bool) -> Bool {
        !pointerInMenuBar && !menuOrPopoverOpen
    }
}

// MARK: - Unterwegs

/// Am Schreibtisch (ein externer Bildschirm ist angeschlossen) oder unterwegs
/// (nur der eingebaute MacBook-Bildschirm).
public enum DisplaySituation: Equatable, Sendable {
    case desk
    case onTheGo

    /// `builtInFlags`: pro angeschlossenem Bildschirm, ob er eingebaut ist.
    public static func current(builtInFlags: [Bool]) -> DisplaySituation {
        !builtInFlags.isEmpty && builtInFlags.allSatisfy { $0 } ? .onTheGo : .desk
    }

    public var title: String {
        self == .desk ? "am Schreibtisch (externer Bildschirm)" : "unterwegs (nur MacBook-Bildschirm)"
    }
}

// MARK: - Neue Apps

public enum NewAppDetector {
    /// Apps, die Icon Hider noch nie gesehen hat. Apples eigene und Icon Hider selbst zählen nicht.
    public static func newApps(running: [RunningAppInfo], known: Set<String>, ownBundleIdentifier: String) -> [RunningAppInfo] {
        var seen = Set<String>()
        return running.filter { app in
            guard let identifier = app.bundleIdentifier,
                  identifier != ownBundleIdentifier,
                  !app.isApple,
                  !known.contains(identifier) else { return false }
            return seen.insert(identifier).inserted
        }
    }
}

// MARK: - Icon-Abstand

/// Wie eng macOS die Icons in der Menüleiste setzt. Enger heißt: mehr Icons passen
/// neben die Notch. Es sind zwei versteckte Systemeinstellungen; „Standard“ löscht sie.
public enum IconSpacing: String, CaseIterable, Sendable {
    case standard
    case tight
    case tighter

    public var title: String {
        switch self {
        case .standard: return "Standard"
        case .tight: return "Eng"
        case .tighter: return "Sehr eng"
        }
    }

    /// Abstand zwischen den Icons und Rand um jedes Icon, in Punkt. nil heißt: macOS-Standard.
    public var values: (spacing: Int, padding: Int)? {
        switch self {
        case .standard: return nil
        case .tight: return (8, 8)
        case .tighter: return (4, 5)
        }
    }

    /// Erkennt die aktuelle Einstellung aus den gespeicherten Werten.
    public static func matching(spacing: Int?, padding: Int?) -> IconSpacing? {
        guard let spacing, let padding else { return spacing == nil && padding == nil ? .standard : nil }
        return allCases.first { $0.values?.spacing == spacing && $0.values?.padding == padding }
    }
}
