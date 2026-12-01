import Foundation

/// Bis Version 0.1.0 hieß die App intern „local.iconhider.IconHider“. Beim ersten
/// Start unter der neuen Kennung werden die Einstellungen von dort übernommen –
/// einmal, und ohne etwas zu überschreiben, das unter der neuen Kennung schon steht.
public enum SettingsMigration {
    public static let previousDomain = "local.iconhider.IconHider"
    static let marker = "migratedFromDomain"

    /// Gibt zurück, wie viele Einstellungen übernommen wurden.
    @discardableResult
    public static func migrateIfNeeded(into defaults: UserDefaults = .standard,
                                       from domain: String = previousDomain) -> Int {
        guard defaults.string(forKey: marker) == nil,
              let old = defaults.persistentDomain(forName: domain), !old.isEmpty else { return 0 }
        var copied = 0
        for (key, value) in old where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
            copied += 1
        }
        defaults.set(domain, forKey: marker)
        return copied
    }
}
