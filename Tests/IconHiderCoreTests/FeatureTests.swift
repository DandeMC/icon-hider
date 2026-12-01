import Foundation
import Testing
@testable import IconHiderCore

@Suite("Drei Stufen, Präsentation, unterwegs")
struct ExtendedPolicyTests {
    private func plan(_ mode: BarMode,
                      running: [RunningAppInfo],
                      placements: [String: Placement] = [:],
                      presenting: Bool = false,
                      onTheGo: Bool = false,
                      hiddenOnTheGo: Set<String> = [],
                      peek: PeekSession? = nil) -> HidePlan {
        VisibilityPolicy.plan(VisibilityInput(mode: mode,
                                              presenting: presenting,
                                              onTheGo: onTheGo,
                                              runningApps: running,
                                              placements: placements,
                                              hiddenOnTheGo: hiddenOnTheGo,
                                              peek: peek,
                                              ownBundleIdentifier: ownID))
    }

    @Test("„Immer versteckt“ bleibt auch ausgeklappt versteckt")
    func alwaysHiddenStaysHiddenWhenExpanded() {
        let running = [app("a"), app("b"), app("c")]
        let placements: [String: Placement] = ["a": .hidden, "b": .alwaysHidden]
        #expect(plan(.expanded, running: running, placements: placements).appsToHide == ["b"])
        #expect(plan(.collapsed, running: running, placements: placements).appsToHide == ["a", "b"])
    }

    @Test("Die Schublade zeigt eine „immer versteckte“ App auch ausgeklappt")
    func peekAlwaysHiddenWhenExpanded() {
        let result = plan(.expanded, running: [app("b")], placements: ["b": .alwaysHidden],
                          peek: PeekSession(bundleIdentifier: "b", liftsEverything: false))
        #expect(result.restriction == .none)
    }

    @Test("Präsentation versteckt alle fremden Apps, Apples eigene nicht")
    func presentationHidesThirdParty() {
        let running = [app("a"), app("b"), app("com.apple.controlcenter", apple: true), app(ownID)]
        let result = plan(.expanded, running: running, placements: ["a": .visible], presenting: true)
        #expect(result.appsToHide == ["a", "b"])
        #expect(result.restriction == .allowOnly(["com.apple.controlcenter", ownID].sorted()))
    }

    @Test("Unterwegs werden die markierten sichtbaren Apps zusätzlich versteckt")
    func onTheGoHidesMarkedApps() {
        let running = [app("a"), app("b"), app("c")]
        let marked: Set<String> = ["b"]
        #expect(plan(.collapsed, running: running, placements: ["a": .hidden],
                     onTheGo: false, hiddenOnTheGo: marked).appsToHide == ["a"])
        #expect(plan(.collapsed, running: running, placements: ["a": .hidden],
                     onTheGo: true, hiddenOnTheGo: marked).appsToHide == ["a", "b"])
        // Ausgeklappt zeigt auch unterwegs alles.
        #expect(plan(.expanded, running: running, onTheGo: true, hiddenOnTheGo: marked).appsToHide.isEmpty)
    }
}

@Suite("Schublade mit Gründen")
struct DrawerReasonTests {
    @Test("Jede versteckte App bekommt ihren Grund")
    func reasons() {
        let running = [app("h", name: "H"), app("a", name: "A"), app("g", name: "G"),
                       app("v", name: "V"), app("x", name: "X", inApplications: false, path: "/tmp/X.app")]
        let entries = Drawer.entries(DrawerInput(runningApps: running,
                                                 appsHiddenNow: ["h", "a", "g"],
                                                 placements: ["h": .hidden, "a": .alwaysHidden],
                                                 hiddenOnTheGo: ["g"],
                                                 onTheGo: true,
                                                 appsWithMenuBarItems: ["x", "v"],
                                                 restrictionActive: true,
                                                 ownBundleIdentifier: ownID))
        #expect(entries.map(\.bundleIdentifier) == ["h", "a", "g", "x"])
        #expect(entries.map(\.reason) == [.hiddenByChoice, .alwaysHidden, .onTheGo, .hiddenByMacOS])
    }

    @Test("Für das Suchfeld kommen sichtbare Apps mit Icon dazu")
    func searchIncludesVisible() {
        let entries = Drawer.entries(DrawerInput(runningApps: [app("v", name: "V"), app("n", name: "N")],
                                                 appsHiddenNow: [],
                                                 appsWithMenuBarItems: ["v"],
                                                 restrictionActive: false,
                                                 ownBundleIdentifier: ownID),
                                     includeVisible: true)
        #expect(entries.map(\.bundleIdentifier) == ["v"])
        #expect(entries.first?.isHiddenNow == false)
    }

    @Test("In der Präsentation heißt der Grund Präsentation")
    func presentationReason() {
        let entries = Drawer.entries(DrawerInput(runningApps: [app("a")], appsHiddenNow: ["a"],
                                                 presenting: true, restrictionActive: true,
                                                 ownBundleIdentifier: ownID))
        #expect(entries.first?.reason == .presentation)
    }
}

@Suite("Neue Apps, Bildschirm, Auto-Hide, Abstand")
struct SmallFeatureTests {
    @Test("Neu ist nur, was Icon Hider nie gesehen hat")
    func newApps() {
        let running = [app("old"), app("new"), app("new"), app("com.apple.x", apple: true), app(ownID), app(nil)]
        let found = NewAppDetector.newApps(running: running, known: ["old"], ownBundleIdentifier: ownID)
        #expect(found.compactMap(\.bundleIdentifier) == ["new"])
    }

    @Test("Unterwegs heißt: nur eingebaute Bildschirme")
    func displaySituation() {
        #expect(DisplaySituation.current(builtInFlags: [true]) == .onTheGo)
        #expect(DisplaySituation.current(builtInFlags: [true, false]) == .desk)
        #expect(DisplaySituation.current(builtInFlags: [false]) == .desk)   // zugeklappt am Monitor
        #expect(DisplaySituation.current(builtInFlags: []) == .desk)
    }

    @Test("Auto-Hide wartet, solange du in der Leiste oder in einem Menü bist")
    func autoHide() {
        #expect(AutoHide.mayHide(pointerInMenuBar: false, menuOrPopoverOpen: false))
        #expect(!AutoHide.mayHide(pointerInMenuBar: true, menuOrPopoverOpen: false))
        #expect(!AutoHide.mayHide(pointerInMenuBar: false, menuOrPopoverOpen: true))
        #expect(AutoHideDelay.off.interval == nil)
        #expect(AutoHideDelay.seconds10.interval == 10)
    }

    @Test("Der Icon-Abstand wird aus den gespeicherten Werten erkannt")
    func spacing() {
        #expect(IconSpacing.matching(spacing: nil, padding: nil) == .standard)
        #expect(IconSpacing.matching(spacing: 8, padding: 8) == .tight)
        #expect(IconSpacing.matching(spacing: 4, padding: 5) == .tighter)
        #expect(IconSpacing.matching(spacing: 12, padding: 3) == nil)
    }
}

@Suite("Kurzbefehle und Suche")
struct ShortcutAndSearchTests {
    private let all = KeyCombo.control | KeyCombo.option | KeyCombo.command

    @Test("Ohne ⌘, ⌥ oder ⌃ geht es nicht")
    func needsModifier() {
        let plain = KeyCombo(keyCode: 46, modifiers: KeyCombo.shift, keyName: "M")
        #expect(ShortcutRules.problem(with: plain, for: .toggle, current: [:]) == .needsModifier)
    }

    @Test("Doppelt vergeben wird erkannt")
    func conflict() {
        let combo = KeyCombo(keyCode: 3, modifiers: all, keyName: "F")
        let current: [HotKeyAction: KeyCombo] = [.search: HotKeyAction.search.defaultCombo]
        #expect(ShortcutRules.problem(with: combo, for: .toggle, current: current) == .alreadyUsed(by: .search))
        #expect(ShortcutRules.problem(with: combo, for: .search, current: current) == nil)
    }

    @Test("Anzeige in der üblichen Reihenfolge ⌃⌥⇧⌘")
    func display() {
        #expect(HotKeyAction.toggle.defaultCombo.displayString == "⌃⌥⌘M")
        let combo = KeyCombo(keyCode: 1, modifiers: KeyCombo.command | KeyCombo.shift, keyName: "S")
        #expect(combo.displayString == "⇧⌘S")
    }

    @Test("Kennungen für Carbon sind eindeutig und umkehrbar")
    func carbonIDs() {
        for action in HotKeyAction.allCases {
            #expect(HotKeyAction.action(forCarbonID: action.carbonID) == action)
        }
    }

    @Test("Suche: Anfang vor Wortanfang vor enthält vor Buchstabenfolge")
    func ranking() {
        let names = ["Synology Drive Client", "Jabra Direct", "OneDrive", "Drive Sync"]
        #expect(SearchRanking.rank(names, query: "dri", name: { $0 }) == ["Drive Sync", "Synology Drive Client", "OneDrive"])
        #expect(SearchRanking.rank(names, query: "sdc", name: { $0 }) == ["Synology Drive Client"])
        #expect(SearchRanking.rank(names, query: "", name: { $0 }) == names)
        #expect(SearchRanking.rank(["Ölwechsel"], query: "ol", name: { $0 }) == ["Ölwechsel"])
    }

    @MainActor
    @Test("Kurzbefehle werden gespeichert, ausgeschaltet und zurückgesetzt")
    func storage() throws {
        let suite = "IconHiderTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SectionStore(defaults: defaults)

        #expect(store.hotKey(for: .toggle) == HotKeyAction.toggle.defaultCombo)
        let custom = KeyCombo(keyCode: 4, modifiers: all, keyName: "H")
        store.setHotKey(custom, for: .toggle)
        #expect(store.hotKey(for: .toggle) == custom)
        store.setHotKey(nil, for: .presentation)
        #expect(store.hotKey(for: .presentation) == nil)
        #expect(store.hotKeys.keys.contains(.presentation) == false)
        store.resetHotKey(for: .toggle)
        #expect(store.hotKey(for: .toggle) == HotKeyAction.toggle.defaultCombo)

        store.setHiddenOnTheGo(true, for: "a")
        #expect(store.hiddenOnTheGo == ["a"])
        #expect(store.askForNewApps)
        #expect(store.presentWhenMirroring)
        #expect(store.autoHideDelay == .off)
    }
}
