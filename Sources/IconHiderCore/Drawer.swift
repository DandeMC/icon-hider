import Foundation

/// Eine App, die die Schublade gerade kurz zeigt. Sie verschwindet von selbst
/// wieder, sobald du mit ihr fertig bist – kein zweiter Klick nötig.
public struct PeekSession: Equatable, Sendable {
    public let bundleIdentifier: String
    /// macOS hält Apps außerhalb von /Applications nie sichtbar, solange etwas
    /// versteckt ist. Für sie wird deshalb kurz die ganze Leiste gezeigt.
    public let liftsEverything: Bool
    /// Menüs und Popover (Fenster über Ebene 0), die die App schon vorher zeigte.
    public let baselineWindows: Set<Int>

    public init(bundleIdentifier: String, liftsEverything: Bool, baselineWindows: Set<Int> = []) {
        self.bundleIdentifier = bundleIdentifier
        self.liftsEverything = liftsEverything
        self.baselineWindows = baselineWindows
    }

    /// Nach einem Klick irgendwo: Bist du mit der App fertig?
    /// Ja, sobald sie kein neues Menü und kein Popover mehr zeigt. Steht der
    /// Mauszeiger gerade in der Menüleiste, wird gewartet: Vielleicht klickst
    /// du gerade das Icon selbst an.
    public func isFinished(openWindows: Set<Int>, pointerInMenuBar: Bool) -> Bool {
        guard !pointerInMenuBar else { return false }
        return openWindows.subtracting(baselineWindows).isEmpty
    }
}

/// Ein Eintrag in der Schublade und im Suchfeld.
public struct DrawerEntry: Equatable, Sendable, Identifiable {
    public enum Reason: Int, Comparable, Sendable {
        case hiddenByChoice
        case alwaysHidden
        case onTheGo
        case presentation
        case hiddenByMacOS
        case visible

        public static func < (lhs: Reason, rhs: Reason) -> Bool { lhs.rawValue < rhs.rawValue }

        public var title: String {
            switch self {
            case .hiddenByChoice: return "Versteckt"
            case .alwaysHidden: return "Immer versteckt"
            case .onTheGo: return "Unterwegs versteckt"
            case .presentation: return "Für die Präsentation versteckt"
            case .hiddenByMacOS: return "Von macOS versteckt"
            case .visible: return "Sichtbar"
            }
        }
    }

    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public let name: String
    public let reason: Reason
    /// Ist das Icon gerade wirklich weg? Sonst genügt es, das Menü zu öffnen.
    public let isHiddenNow: Bool
    /// Einblenden geht nur, indem kurz die ganze Leiste gezeigt wird.
    public let liftsEverything: Bool

    public init(bundleIdentifier: String, name: String, reason: Reason, isHiddenNow: Bool, liftsEverything: Bool) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.reason = reason
        self.isHiddenNow = isHiddenNow
        self.liftsEverything = liftsEverything
    }
}

public struct DrawerInput: Sendable {
    public var runningApps: [RunningAppInfo]
    /// Was der Plan gerade versteckt (`HidePlan.appsToHide`).
    public var appsHiddenNow: Set<String>
    public var placements: [String: Placement]
    public var hiddenOnTheGo: Set<String>
    public var onTheGo: Bool
    public var presenting: Bool
    public var appsWithMenuBarItems: Set<String>
    public var restrictionActive: Bool
    /// Die App, die die Schublade gerade zeigt; sie bleibt in der Liste.
    public var peeked: String?
    public var ownBundleIdentifier: String

    public init(runningApps: [RunningAppInfo],
                appsHiddenNow: Set<String>,
                placements: [String: Placement] = [:],
                hiddenOnTheGo: Set<String> = [],
                onTheGo: Bool = false,
                presenting: Bool = false,
                appsWithMenuBarItems: Set<String> = [],
                restrictionActive: Bool,
                peeked: String? = nil,
                ownBundleIdentifier: String) {
        self.runningApps = runningApps
        self.appsHiddenNow = appsHiddenNow
        self.placements = placements
        self.hiddenOnTheGo = hiddenOnTheGo
        self.onTheGo = onTheGo
        self.presenting = presenting
        self.appsWithMenuBarItems = appsWithMenuBarItems
        self.restrictionActive = restrictionActive
        self.peeked = peeked
        self.ownBundleIdentifier = ownBundleIdentifier
    }
}

public enum Drawer {
    /// Alles, was versteckt ist (oder auf „Versteckt“ steht) und sich über die
    /// Schublade öffnen lässt. Mit `includeVisible` auch die sichtbaren Apps mit
    /// Icon – für das Suchfeld.
    public static func entries(_ input: DrawerInput, includeVisible: Bool = false) -> [DrawerEntry] {
        var seen = Set<String>()
        var entries: [DrawerEntry] = []
        for app in input.runningApps {
            guard let identifier = app.bundleIdentifier,
                  identifier != input.ownBundleIdentifier,
                  !app.isApple,
                  seen.insert(identifier).inserted else { continue }
            let placement = input.placements[identifier] ?? .visible
            let hiddenNow = input.appsHiddenNow.contains(identifier) || input.peeked == identifier
            let outside = !app.runsFromApplicationsFolder

            if hiddenNow {
                let reason: DrawerEntry.Reason
                if input.presenting {
                    reason = .presentation
                } else if placement == .alwaysHidden {
                    reason = .alwaysHidden
                } else if placement == .hidden {
                    reason = .hiddenByChoice
                } else if input.onTheGo, input.hiddenOnTheGo.contains(identifier) {
                    reason = .onTheGo
                } else {
                    reason = .hiddenByChoice
                }
                entries.append(DrawerEntry(bundleIdentifier: identifier, name: app.name, reason: reason,
                                           isHiddenNow: true, liftsEverything: outside))
            } else if placement != .visible {
                // Auf „Versteckt“ gestellt, aber gerade ausgeklappt: Menü direkt öffnen.
                entries.append(DrawerEntry(bundleIdentifier: identifier, name: app.name,
                                           reason: placement == .alwaysHidden ? .alwaysHidden : .hiddenByChoice,
                                           isHiddenNow: false, liftsEverything: false))
            } else if input.restrictionActive, outside, input.appsWithMenuBarItems.contains(identifier) {
                entries.append(DrawerEntry(bundleIdentifier: identifier, name: app.name, reason: .hiddenByMacOS,
                                           isHiddenNow: true, liftsEverything: true))
            } else if includeVisible, input.appsWithMenuBarItems.contains(identifier) {
                entries.append(DrawerEntry(bundleIdentifier: identifier, name: app.name, reason: .visible,
                                           isHiddenNow: false, liftsEverything: false))
            }
        }
        return entries.sorted { lhs, rhs in
            if lhs.reason != rhs.reason { return lhs.reason < rhs.reason }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}
