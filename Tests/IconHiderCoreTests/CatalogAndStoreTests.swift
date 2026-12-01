import Foundation
import Testing
@testable import IconHiderCore

@Suite("Ordner-Prüfung")
struct ApplicationsFolderTests {
    @Test func insideApplications() {
        #expect(ApplicationsFolder.contains("/Applications/Foo.app"))
        #expect(ApplicationsFolder.contains("/Applications/Setapp/Foo.app"))
    }

    @Test func outsideApplications() {
        #expect(!ApplicationsFolder.contains("/Applications2/Foo.app"))
        #expect(!ApplicationsFolder.contains("/Users/someone/Applications/Foo.app"))
        #expect(!ApplicationsFolder.contains("/Users/someone/Library/Application Support/SynologyDrive/SynologyDrive.app"))
    }

    @Test func appleSystem() {
        #expect(ApplicationsFolder.isAppleSystem(bundlePath: "/System/Library/CoreServices/ControlCenter.app", bundleIdentifier: nil))
        #expect(ApplicationsFolder.isAppleSystem(bundlePath: nil, bundleIdentifier: "com.apple.controlcenter"))
        #expect(!ApplicationsFolder.isAppleSystem(bundlePath: "/Applications/Foo.app", bundleIdentifier: "de.example.foo"))
    }
}

@Suite("Einstellungsliste")
struct AppCatalogTests {
    private func rows(running: [RunningAppInfo],
                      inventory: InventorySnapshot? = nil,
                      placements: [String: Placement] = [:],
                      names: [String: String] = [:],
                      seenWithItems: Set<String> = []) -> [AppRow] {
        AppCatalog.rows(runningApps: running,
                        inventory: inventory,
                        placements: placements,
                        names: names,
                        appsWithMenuBarItems: seenWithItems,
                        ownBundleIdentifier: ownID)
    }

    @Test("Ohne Bedienungshilfen stehen alle fremden Apps in der Liste")
    func withoutInventoryListsAllThirdPartyApps() {
        let result = rows(running: [app("b.app", name: "Beta"),
                                    app("a.app", name: "Alpha"),
                                    app("com.apple.controlcenter", apple: true),
                                    app(ownID),
                                    app(nil)])
        #expect(result.map(\.bundleIdentifier) == ["a.app", "b.app"])
        #expect(result.allSatisfy { $0.placement == .visible && $0.menuBarItemCount == nil })
    }

    @Test("Mit Bedienungshilfen nur Apps mit Icon, Wahl oder Vorgeschichte")
    func withInventoryFiltersToRelevantApps() {
        let inventory = InventorySnapshot(itemCounts: ["icon.app": 2, "noicon.app": 0], unreadable: ["silent.app"])
        let result = rows(running: [app("icon.app"), app("noicon.app"), app("silent.app"),
                                    app("chosen.app"), app("seen.app")],
                          inventory: inventory,
                          placements: ["chosen.app": .visible],
                          seenWithItems: ["seen.app"])
        #expect(Set(result.map(\.bundleIdentifier)) == ["icon.app", "silent.app", "chosen.app", "seen.app"])
        #expect(result.first { $0.bundleIdentifier == "icon.app" }?.menuBarItemCount == 2)
        #expect(result.first { $0.bundleIdentifier == "silent.app" }?.issues == [.accessibilityUnreadable])
    }

    @Test("Apps außerhalb von /Applications bekommen einen Hinweis")
    func outsideApplicationsGetsIssue() {
        let path = "/Users/someone/Library/Application Support/SynologyDrive/SynologyDrive.app"
        let result = rows(running: [app("com.synology.drive", inApplications: false, path: path)])
        #expect(result.first?.issues == [.outsideApplicationsFolder(path: path)])
    }

    @Test("Versteckte Apps bleiben in der Liste, auch wenn sie nicht laufen")
    func hiddenAppsStayListed() {
        let result = rows(running: [], placements: ["gone.app": .hidden, "other.app": .visible], names: ["gone.app": "Weg"])
        #expect(result.count == 1)
        #expect(result.first?.name == "Weg")
        #expect(result.first?.isRunning == false)
    }
}

@Suite("Konflikte")
struct ConflictDetectorTests {
    @Test func detectsHiddenBar() {
        let result = ConflictDetector.conflicts(in: [app("com.dwarvesv.minimalbar", name: "Hidden Bar"), app("x.app")])
        #expect(result == ["Hidden Bar"])
    }
}

@MainActor
@Suite("Speicher")
struct SectionStoreTests {
    @Test func roundTrip() throws {
        let suite = "IconHiderTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SectionStore(defaults: defaults)
        #expect(store.placement(for: "a") == .visible)

        store.setPlacement(.hidden, for: "a")
        store.remember([app("a", name: "Alpha"), app("b", name: "Beta"), app(nil)])
        store.rememberAppsWithMenuBarItems(["a"])
        store.collapseAtLaunch = true

        let reloaded = SectionStore(defaults: defaults)
        #expect(reloaded.placement(for: "a") == .hidden)
        #expect(reloaded.knownBundleIdentifiers == ["a", "b"])
        #expect(reloaded.names["b"] == "Beta")
        #expect(reloaded.appsWithMenuBarItems == ["a"])
        #expect(reloaded.collapseAtLaunch)
    }
}
