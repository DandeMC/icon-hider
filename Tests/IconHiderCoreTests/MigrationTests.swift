import Foundation
import Testing
@testable import IconHiderCore

@Suite("Einstellungen übernehmen")
struct MigrationTests {
    @Test("Übernimmt einmal und überschreibt nichts")
    func migratesOnceWithoutOverwriting() throws {
        let oldName = "IconHiderTests.old.\(UUID().uuidString)"
        let newName = "IconHiderTests.new.\(UUID().uuidString)"
        let old = try #require(UserDefaults(suiteName: oldName))
        let new = try #require(UserDefaults(suiteName: newName))
        defer {
            old.removePersistentDomain(forName: oldName)
            new.removePersistentDomain(forName: newName)
        }
        old.set(["a": "hidden"], forKey: "placements")
        old.set(true, forKey: "collapseAtLaunch")
        new.set(false, forKey: "collapseAtLaunch")

        #expect(SettingsMigration.migrateIfNeeded(into: new, from: oldName) == 1)
        #expect(new.dictionary(forKey: "placements") as? [String: String] == ["a": "hidden"])
        #expect(new.bool(forKey: "collapseAtLaunch") == false)
        #expect(SettingsMigration.migrateIfNeeded(into: new, from: oldName) == 0)
    }

    @Test("Ohne alte Einstellungen passiert nichts")
    func nothingToMigrate() throws {
        let newName = "IconHiderTests.new.\(UUID().uuidString)"
        let new = try #require(UserDefaults(suiteName: newName))
        defer { new.removePersistentDomain(forName: newName) }
        #expect(SettingsMigration.migrateIfNeeded(into: new, from: "IconHiderTests.missing.\(UUID().uuidString)") == 0)
    }
}
