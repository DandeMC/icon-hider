import Foundation

/// Ein Problem, das der Nutzer sehen soll, statt sich über ein „kaputtes“ Icon zu wundern.
public enum AppIssue: Equatable, Hashable, Sendable {
    /// macOS 27 versteckt diese App beim Einklappen immer, egal was eingestellt ist.
    case outsideApplicationsFolder(path: String)
    /// Die App antwortet nicht auf Bedienungshilfen. Verstecken klappt trotzdem.
    case accessibilityUnreadable

    public var message: String {
        switch self {
        case .outsideApplicationsFolder(let path):
            return "Läuft außerhalb von /Applications (\(path)). macOS 27 versteckt diese App beim Einklappen immer, egal was hier steht."
        case .accessibilityUnreadable:
            return "Antwortet nicht auf Bedienungshilfen. Verstecken klappt trotzdem, nur die Icon-Erkennung nicht."
        }
    }
}

/// Eine Zeile in der Einstellungsliste.
public struct AppRow: Identifiable, Equatable, Sendable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let name: String
    public let placement: Placement
    /// Nur unterwegs (ohne externen Bildschirm) zusätzlich verstecken.
    public let hiddenOnTheGo: Bool
    public let isRunning: Bool
    /// nil heißt: unbekannt (keine Bedienungshilfen oder App läuft nicht).
    public let menuBarItemCount: Int?
    public let issues: [AppIssue]
}

public enum AppCatalog {
    /// Baut die Liste für die Einstellungen. Ohne `inventory` (keine
    /// Bedienungshilfen) stehen alle laufenden Apps darin, mit `inventory` nur
    /// die mit Icon – plus alle, für die schon eine Wahl getroffen wurde.
    public static func rows(runningApps: [RunningAppInfo],
                            inventory: InventorySnapshot?,
                            placements: [String: Placement],
                            hiddenOnTheGo: Set<String> = [],
                            names: [String: String],
                            appsWithMenuBarItems: Set<String>,
                            ownBundleIdentifier: String) -> [AppRow] {
        var rows: [String: AppRow] = [:]

        for app in runningApps {
            guard let identifier = app.bundleIdentifier,
                  identifier != ownBundleIdentifier,
                  !app.isApple,
                  rows[identifier] == nil else { continue }
            let count = inventory?.itemCounts[identifier]
            let unreadable = inventory?.unreadable.contains(identifier) ?? false
            if inventory != nil {
                let relevant = (count ?? 0) > 0
                    || unreadable
                    || appsWithMenuBarItems.contains(identifier)
                    || placements[identifier] != nil
                    || hiddenOnTheGo.contains(identifier)
                guard relevant else { continue }
            }
            var issues: [AppIssue] = []
            if !app.runsFromApplicationsFolder, let path = app.bundlePath {
                issues.append(.outsideApplicationsFolder(path: path))
            }
            if unreadable {
                issues.append(.accessibilityUnreadable)
            }
            rows[identifier] = AppRow(bundleIdentifier: identifier,
                                      name: app.name,
                                      placement: placements[identifier] ?? .visible,
                                      hiddenOnTheGo: hiddenOnTheGo.contains(identifier),
                                      isRunning: true,
                                      menuBarItemCount: count,
                                      issues: issues)
        }

        // Was du versteckt hast, bleibt in der Liste, auch wenn die App gerade nicht läuft.
        let chosen = Set(placements.compactMap { $0.value != .visible ? $0.key : nil }).union(hiddenOnTheGo)
        for identifier in chosen where rows[identifier] == nil && identifier != ownBundleIdentifier {
            rows[identifier] = AppRow(bundleIdentifier: identifier,
                                      name: names[identifier] ?? identifier,
                                      placement: placements[identifier] ?? .visible,
                                      hiddenOnTheGo: hiddenOnTheGo.contains(identifier),
                                      isRunning: false,
                                      menuBarItemCount: nil,
                                      issues: [])
        }

        return rows.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

/// Andere Menüleisten-Tools, die mit Icon Hider um dieselbe macOS-Funktion streiten.
public enum ConflictDetector {
    static let knownBundlePrefixes: [(prefix: String, name: String)] = [
        ("com.dwarvesv.minimalbar", "Hidden Bar"),
        ("com.surteesstudios.Bartender", "Bartender"),
        ("com.jordanbaird.Ice", "Ice"),
    ]
    static let knownNames: Set<String> = ["Hidden Bar", "Bartender", "Bartender 5", "Bartender 6", "Ice", "Thaw", "Barbee"]

    public static func conflicts(in apps: [RunningAppInfo]) -> [String] {
        var found = Set<String>()
        for app in apps {
            if let identifier = app.bundleIdentifier,
               let match = knownBundlePrefixes.first(where: { identifier.hasPrefix($0.prefix) }) {
                found.insert(match.name)
            } else if knownNames.contains(app.name) {
                found.insert(app.name)
            }
        }
        return found.sorted()
    }
}
