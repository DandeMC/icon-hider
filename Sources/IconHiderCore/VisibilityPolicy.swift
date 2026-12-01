import Foundation

/// Ergebnis der Planung: was macOS halten soll und welche Apps dabei verschwinden.
public struct HidePlan: Equatable, Sendable {
    public let restriction: Restriction
    /// Laufende Apps, die gerade versteckt werden (die kurz gezeigte nicht mitgezählt).
    public let appsToHide: [String]

    public init(restriction: Restriction, appsToHide: [String]) {
        self.restriction = restriction
        self.appsToHide = appsToHide
    }
}

/// Alles, wovon die Entscheidung abhängt.
public struct VisibilityInput: Sendable {
    public var mode: BarMode
    /// Präsentationsmodus: Alle Icons fremder Apps sind versteckt, egal wie eingestellt.
    public var presenting: Bool
    /// Unterwegs (nur der eingebaute Bildschirm): zusätzlich die dafür markierten Apps verstecken.
    public var onTheGo: Bool
    public var runningApps: [RunningAppInfo]
    public var knownBundleIdentifiers: Set<String>
    public var placements: [String: Placement]
    public var hiddenOnTheGo: Set<String>
    public var peek: PeekSession?
    /// Kurz alles zeigen (Klick auf die Uhr).
    public var liftEverything: Bool
    public var ownBundleIdentifier: String

    public init(mode: BarMode,
                presenting: Bool = false,
                onTheGo: Bool = false,
                runningApps: [RunningAppInfo],
                knownBundleIdentifiers: Set<String> = [],
                placements: [String: Placement] = [:],
                hiddenOnTheGo: Set<String> = [],
                peek: PeekSession? = nil,
                liftEverything: Bool = false,
                ownBundleIdentifier: String) {
        self.mode = mode
        self.presenting = presenting
        self.onTheGo = onTheGo
        self.runningApps = runningApps
        self.knownBundleIdentifiers = knownBundleIdentifiers
        self.placements = placements
        self.hiddenOnTheGo = hiddenOnTheGo
        self.peek = peek
        self.liftEverything = liftEverything
        self.ownBundleIdentifier = ownBundleIdentifier
    }
}

/// Die ganze Entscheidung in einer reinen Funktion: keine Positionen, keine
/// Bedienungshilfen, kein Timing. Darum ist sie vollständig testbar.
public enum VisibilityPolicy {
    public static func plan(_ input: VisibilityInput) -> HidePlan {
        let running = Set(input.runningApps.compactMap(\.bundleIdentifier))
        let appleRunning = Set(input.runningApps.filter(\.isApple).compactMap(\.bundleIdentifier))
        let shown: Set<String> = input.peek.map { [$0.bundleIdentifier] } ?? []

        var wantHidden: Set<String>
        if input.presenting {
            wantHidden = running.union(input.knownBundleIdentifiers).filter { identifier in
                !appleRunning.contains(identifier) && !identifier.hasPrefix("com.apple.")
            }
        } else {
            let always = ids(in: input.placements, with: .alwaysHidden)
            var hidden = ids(in: input.placements, with: .hidden)
            if input.onTheGo {
                hidden.formUnion(input.hiddenOnTheGo.filter { (input.placements[$0] ?? .visible) == .visible })
            }
            wantHidden = input.mode == .collapsed ? hidden.union(always) : always
        }
        wantHidden.remove(input.ownBundleIdentifier)
        wantHidden.subtract(shown)
        let appsToHide = wantHidden.intersection(running).sorted()

        // Nichts halten, wenn kurz alles gezeigt werden muss (Schublade, Uhr) oder
        // keine zu versteckende App läuft. So gibt es auch keine Nebenwirkungen des
        // Prüfungsmodus.
        let liftsEverything = input.liftEverything || input.peek?.liftsEverything == true
        guard !liftsEverything, !appsToHide.isEmpty else {
            return HidePlan(restriction: .none, appsToHide: appsToHide)
        }

        // Erlaubt ist alles, was läuft oder schon einmal lief, außer den
        // versteckten Apps. Bekannte Apps stehen schon auf der Liste, bevor sie
        // starten; ihr Start ändert die Liste also nicht und löst kein
        // erneutes Umsortieren der Leiste aus.
        let allowed = running
            .union(input.knownBundleIdentifiers)
            .union(shown)
            .subtracting(wantHidden)
            .union([input.ownBundleIdentifier])
        return HidePlan(restriction: .allowOnly(allowed.sorted()), appsToHide: appsToHide)
    }

    /// Kurzform für die häufigsten Fälle.
    public static func plan(mode: BarMode,
                            runningApps: [RunningAppInfo],
                            knownBundleIdentifiers: Set<String>,
                            placements: [String: Placement],
                            peek: PeekSession?,
                            liftEverything: Bool = false,
                            ownBundleIdentifier: String) -> HidePlan {
        plan(VisibilityInput(mode: mode,
                             runningApps: runningApps,
                             knownBundleIdentifiers: knownBundleIdentifiers,
                             placements: placements,
                             peek: peek,
                             liftEverything: liftEverything,
                             ownBundleIdentifier: ownBundleIdentifier))
    }

    private static func ids(in placements: [String: Placement], with placement: Placement) -> Set<String> {
        Set(placements.compactMap { $0.value == placement ? $0.key : nil })
    }
}
