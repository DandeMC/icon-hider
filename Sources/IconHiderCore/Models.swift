import Foundation

/// Wohin das Icon einer App gehört. Bewusst pro App und nicht pro Position:
/// macOS 27 kann ohnehin nur ganze Apps ein- oder ausblenden, und eine feste
/// Zuordnung muss nie aus wackeligen Positionen erraten werden.
public enum Placement: String, CaseIterable, Sendable, Codable {
    case visible
    case hidden
    /// Bleibt auch beim Zeigen versteckt; erreichbar über Schublade und Suche.
    case alwaysHidden

    public var title: String {
        switch self {
        case .visible: return "Sichtbar"
        case .hidden: return "Versteckt"
        case .alwaysHidden: return "Immer versteckt"
        }
    }
}

/// Was der Nutzer gerade will: Icons zeigen oder verstecken.
public enum BarMode: Sendable, Equatable {
    case expanded
    case collapsed
}

/// Was macOS gerade tun soll.
public enum Restriction: Equatable, Sendable {
    /// Keine Einschränkung: Alles ist sichtbar, Uhr und Kontrollzentrum funktionieren normal.
    case none
    /// Nur diese Bundle-IDs bleiben sichtbar (dazu macOS' eigene Elemente).
    case allowOnly([String])

    public var allowed: [String]? {
        if case .allowOnly(let list) = self { return list }
        return nil
    }
}

/// Eine laufende App, so wie die Kernlogik sie braucht (ohne AppKit).
public struct RunningAppInfo: Equatable, Sendable {
    public let bundleIdentifier: String?
    public let name: String
    public let processIdentifier: Int32
    public let bundlePath: String?
    /// Nur Apps aus /Applications kann macOS 27 sichtbar halten.
    public let runsFromApplicationsFolder: Bool
    /// Apples eigene Prozesse steuert macOS selbst; sie stehen nicht zur Wahl.
    public let isApple: Bool

    public init(bundleIdentifier: String?,
                name: String,
                processIdentifier: Int32,
                bundlePath: String?,
                runsFromApplicationsFolder: Bool,
                isApple: Bool) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.processIdentifier = processIdentifier
        self.bundlePath = bundlePath
        self.runsFromApplicationsFolder = runsFromApplicationsFolder
        self.isApple = isApple
    }
}

/// Was die Bedienungshilfen über die Menüleiste verraten haben.
public struct InventorySnapshot: Equatable, Sendable {
    /// Bundle-ID → Anzahl ihrer Menüleisten-Icons.
    public var itemCounts: [String: Int]
    /// Apps, die nicht (rechtzeitig) geantwortet haben. Verstecken klappt trotzdem.
    public var unreadable: Set<String>
    /// Prozesse ohne Bundle-ID, die Icons besitzen. Die kann niemand steuern.
    public var ownersWithoutBundleID: [String]

    public init(itemCounts: [String: Int] = [:],
                unreadable: Set<String> = [],
                ownersWithoutBundleID: [String] = []) {
        self.itemCounts = itemCounts
        self.unreadable = unreadable
        self.ownersWithoutBundleID = ownersWithoutBundleID
    }
}
