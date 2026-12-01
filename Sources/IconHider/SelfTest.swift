import AppKit
import IconHiderCore

/// `IconHider --selftest`: Prüft, ob macOS den Prüfungsmodus für diese App
/// annimmt. Erlaubt dabei alle laufenden Apps, versteckt also nichts absichtlich,
/// und hebt die Einschränkung nach knapp einer Sekunde wieder auf.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        print("Icon Hider – Selbsttest")
        guard AssessmentActivator.isAvailable else {
            print("Prüfungsmodus: NICHT verfügbar – \(AssessmentActivator.unavailableReason ?? "unbekannt")")
            return 2
        }
        print("Prüfungsmodus: verfügbar")

        _ = NSApplication.shared
        let own = Bundle.main.bundleIdentifier ?? "io.github.dandemc.IconHider"
        let running = RunningAppsMonitor().snapshot().compactMap(\.bundleIdentifier)
        let allowed = Set(running).union([own]).sorted()
        print("Aktiviere eine Einschränkung, die alle \(allowed.count) laufenden Apps erlaubt …")

        let outcome = Outcome()
        let started = Date()
        AssessmentActivator().activate(allowed: allowed) { result in
            outcome.result = result
        }
        while outcome.result == nil, Date().timeIntervalSince(started) < 10 {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        let milliseconds = Int(Date().timeIntervalSince(started) * 1000)

        switch outcome.result {
        case .success(let token):
            print("Aktivierung: ERFOLGREICH nach \(milliseconds) ms")
            spin(0.8)
            token.invalidate()
            spin(0.3)
            print("Wieder aufgehoben. macOS nimmt den Prüfungsmodus von dieser App an.")
            return 0
        case .failure(let error):
            print("Aktivierung: ABGELEHNT nach \(milliseconds) ms – \(error.localizedDescription)")
            return 1
        case nil:
            print("Aktivierung: keine Antwort innerhalb von 10 Sekunden")
            return 1
        }
    }

    private static func spin(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            RunLoop.main.run(mode: .default, before: end)
        }
    }
}

@MainActor
private final class Outcome {
    var result: Result<any RestrictionToken, any Error>?
}
