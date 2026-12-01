import Testing
@testable import IconHiderCore

@Suite("Erlaubt-Liste")
struct VisibilityPolicyTests {
    private func plan(_ mode: BarMode,
                      running: [RunningAppInfo],
                      known: Set<String> = [],
                      placements: [String: Placement],
                      peek: PeekSession? = nil) -> HidePlan {
        VisibilityPolicy.plan(mode: mode,
                              runningApps: running,
                              knownBundleIdentifiers: known,
                              placements: placements,
                              peek: peek,
                              ownBundleIdentifier: ownID)
    }

    @Test("Ausgeklappt wird nichts eingeschränkt (ohne „Immer versteckt“)")
    func expandedNeverRestricts() {
        let result = plan(.expanded, running: [app("a"), app("b")], placements: ["a": .hidden])
        #expect(result.restriction == .none)
        #expect(result.appsToHide.isEmpty)
    }

    @Test("Eingeklappt ist alles erlaubt außer den versteckten Apps")
    func collapsedAllowsEverythingButHidden() {
        let result = plan(.collapsed,
                          running: [app("a"), app("b"), app(nil)],
                          known: ["c"],
                          placements: ["a": .hidden, "b": .visible])
        #expect(result.restriction == .allowOnly(["b", "c", ownID].sorted()))
        #expect(result.appsToHide == ["a"])
    }

    @Test("Läuft keine versteckte App, wird nichts gehalten")
    func nothingToHideMeansNoRestriction() {
        let result = plan(.collapsed, running: [app("b")], known: ["a"], placements: ["a": .hidden])
        #expect(result.restriction == .none)
        #expect(result.appsToHide.isEmpty)
    }

    @Test("Die Schublade erlaubt genau die gezeigte App")
    func peekedAppIsAllowed() {
        let result = plan(.collapsed,
                          running: [app("a"), app("b")],
                          placements: ["a": .hidden, "b": .hidden],
                          peek: PeekSession(bundleIdentifier: "a", liftsEverything: false))
        #expect(result.restriction == .allowOnly(["a", ownID].sorted()))
        #expect(result.appsToHide == ["b"])
    }

    @Test("Zeigt die Schublade die einzige versteckte App, wird nichts gehalten")
    func peekingOnlyHiddenAppMeansNoRestriction() {
        let result = plan(.collapsed,
                          running: [app("a")],
                          placements: ["a": .hidden],
                          peek: PeekSession(bundleIdentifier: "a", liftsEverything: false))
        #expect(result.restriction == .none)
    }

    @Test("Muss die Schublade alles zeigen, wird nichts gehalten")
    func peekLiftingEverythingMeansNoRestriction() {
        let result = plan(.collapsed,
                          running: [app("a"), app("drive")],
                          placements: ["a": .hidden],
                          peek: PeekSession(bundleIdentifier: "drive", liftsEverything: true))
        #expect(result.restriction == .none)
        #expect(result.appsToHide == ["a"])
    }

    @Test("Der eigene Knopf wird nie versteckt")
    func ownAppIsNeverHidden() {
        let result = plan(.collapsed,
                          running: [app(ownID), app("a")],
                          placements: [ownID: .hidden, "a": .hidden])
        #expect(result.restriction.allowed?.contains(ownID) == true)
        #expect(result.appsToHide == ["a"])
    }

    @Test("Start einer bekannten App ändert die Liste nicht")
    func knownAppLaunchKeepsListStable() {
        let known: Set<String> = ["a", "x", "y"]
        let before = plan(.collapsed, running: [app("a"), app("x")], known: known, placements: ["a": .hidden])
        let after = plan(.collapsed, running: [app("a"), app("x"), app("y")], known: known, placements: ["a": .hidden])
        #expect(before.restriction == after.restriction)
    }
}
