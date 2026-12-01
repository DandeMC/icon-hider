import Testing
@testable import IconHiderCore

@Suite("Schublade")
struct DrawerTests {
    private let drivePath = "/Users/someone/Library/Application Support/SynologyDrive/SynologyDrive.app"

    @Test("Versteckte Apps zuerst, dann die von macOS versteckten")
    func listsChosenThenMacOSHidden() {
        let entries = Drawer.entries(DrawerInput(
            runningApps: [app("drive", name: "Synology Drive", inApplications: false, path: drivePath),
                          app("b", name: "Beta"),
                          app("a", name: "Alpha"),
                          app("v", name: "Sichtbar")],
            appsHiddenNow: ["a", "b"],
            placements: ["a": .hidden, "b": .hidden],
            appsWithMenuBarItems: ["drive", "v"],
            restrictionActive: true,
            ownBundleIdentifier: ownID))
        #expect(entries.map(\.bundleIdentifier) == ["a", "b", "drive"])
        #expect(entries.last?.reason == .hiddenByMacOS)
        #expect(entries.last?.liftsEverything == true)
        #expect(entries.first?.liftsEverything == false)
        #expect(entries.allSatisfy { $0.isHiddenNow })
    }

    @Test("Ohne aktive Einschränkung versteckt macOS nichts zusätzlich")
    func macOSHiddenOnlyWhileRestricted() {
        let entries = Drawer.entries(DrawerInput(
            runningApps: [app("drive", inApplications: false, path: drivePath)],
            appsHiddenNow: [],
            appsWithMenuBarItems: ["drive"],
            restrictionActive: false,
            ownBundleIdentifier: ownID))
        #expect(entries.isEmpty)
    }

    @Test("Eine versteckte App außerhalb von /Applications zeigt kurz alles")
    func chosenAppOutsideApplicationsLiftsEverything() {
        let entries = Drawer.entries(DrawerInput(
            runningApps: [app("drive", inApplications: false, path: drivePath)],
            appsHiddenNow: ["drive"],
            placements: ["drive": .hidden],
            restrictionActive: true,
            ownBundleIdentifier: ownID))
        #expect(entries.first?.reason == .hiddenByChoice)
        #expect(entries.first?.liftsEverything == true)
    }

    @Test("Ausgeklappt stehen versteckte Apps in der Liste, sind aber nicht weg")
    func expandedHiddenAppIsListedButVisible() {
        let entries = Drawer.entries(DrawerInput(runningApps: [app("a")], appsHiddenNow: [],
                                                 placements: ["a": .hidden], restrictionActive: false,
                                                 ownBundleIdentifier: ownID))
        #expect(entries.first?.isHiddenNow == false)
    }
}

@Suite("Automatisch wieder verstecken")
struct PeekSessionTests {
    private let peek = PeekSession(bundleIdentifier: "a", liftsEverything: false, baselineWindows: [7])

    @Test("Fertig, sobald kein neues Menü mehr offen ist")
    func finishedWhenMenuClosed() {
        #expect(peek.isFinished(openWindows: [], pointerInMenuBar: false))
        #expect(peek.isFinished(openWindows: [7], pointerInMenuBar: false))
    }

    @Test("Nicht fertig, solange ein Menü oder Popover offen ist")
    func notFinishedWhileMenuOpen() {
        #expect(!peek.isFinished(openWindows: [7, 42], pointerInMenuBar: false))
    }

    @Test("Nicht fertig, solange der Mauszeiger in der Menüleiste steht")
    func notFinishedWhilePointerInMenuBar() {
        #expect(!peek.isFinished(openWindows: [], pointerInMenuBar: true))
    }
}
