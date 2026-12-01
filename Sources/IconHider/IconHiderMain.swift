import AppKit
import IconHiderCore

@main
enum IconHiderMain {
    @MainActor
    static func main() {
        // `IconHider --selftest` prüft nur, ob macOS den Prüfungsmodus für diese
        // App annimmt, und beendet sich dann wieder.
        if CommandLine.arguments.contains("--selftest") {
            exit(SelfTest.run())
        }
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: BarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Einstellungen der früheren Kennung einmalig übernehmen.
        let migrated = SettingsMigration.migrateIfNeeded()
        if migrated > 0 {
            EventLog.shared.add("Einstellungen von \(SettingsMigration.previousDomain) übernommen (\(migrated) Werte)")
        }
        if let identifier = Bundle.main.bundleIdentifier {
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
                .filter { $0.processIdentifier != ownPID && !$0.isTerminated }
            if !others.isEmpty {
                EventLog.shared.add("Icon Hider läuft bereits – diese zweite Kopie beendet sich.")
                NSApp.terminate(nil)
                return
            }
        }
        let controller = BarController()
        self.controller = controller
        controller.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.shutdown()
    }

    /// Wer die laufende App noch einmal öffnet (Finder, Spotlight, Launchpad),
    /// bekommt die Einstellungen – wie bei anderen Menüleisten-Apps üblich.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controller?.showSettings()
        return false
    }
}
