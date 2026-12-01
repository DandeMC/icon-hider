import Foundation

/// Speichert die Zuordnung App → sichtbar/versteckt und was die App schon gesehen hat.
@MainActor
public final class SectionStore {
    private enum Key {
        static let placements = "placements"
        static let known = "knownBundleIdentifiers"
        static let names = "appNames"
        static let withItems = "appsWithMenuBarItems"
        static let collapseAtLaunch = "collapseAtLaunch"
        static let hiddenOnTheGo = "hiddenOnTheGo"
        static let autoHideDelay = "autoHideDelay"
        static let askForNewApps = "askForNewApps"
        static let presentWhenMirroring = "presentWhenMirroring"
        static let iconSpacing = "iconSpacing"
        static func hotKey(_ action: HotKeyAction) -> String { "hotKey.\(action.rawValue)" }
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var placements: [String: Placement] {
        rawPlacements.compactMapValues(Placement.init(rawValue:))
    }

    public func placement(for bundleIdentifier: String) -> Placement {
        placements[bundleIdentifier] ?? .visible
    }

    public func setPlacement(_ placement: Placement, for bundleIdentifier: String) {
        var raw = rawPlacements
        raw[bundleIdentifier] = placement.rawValue
        defaults.set(raw, forKey: Key.placements)
    }

    /// Jede Bundle-ID, die je lief. Diese Apps stehen beim Einklappen schon auf
    /// der Erlaubt-Liste, auch wenn sie erst später starten.
    public var knownBundleIdentifiers: Set<String> {
        Set(defaults.stringArray(forKey: Key.known) ?? [])
    }

    /// Anzeigenamen, damit auch Apps, die gerade nicht laufen, lesbar bleiben.
    public var names: [String: String] {
        defaults.dictionary(forKey: Key.names) as? [String: String] ?? [:]
    }

    /// Apps, bei denen die Bedienungshilfen schon einmal ein Icon gefunden haben.
    /// Wichtig, weil versteckte Icons beim nächsten Lesen nicht mehr auftauchen.
    public var appsWithMenuBarItems: Set<String> {
        Set(defaults.stringArray(forKey: Key.withItems) ?? [])
    }

    public var collapseAtLaunch: Bool {
        get { defaults.bool(forKey: Key.collapseAtLaunch) }
        set { defaults.set(newValue, forKey: Key.collapseAtLaunch) }
    }

    /// Apps, die nur unterwegs (ohne externen Bildschirm) zusätzlich versteckt werden.
    public var hiddenOnTheGo: Set<String> {
        Set(defaults.stringArray(forKey: Key.hiddenOnTheGo) ?? [])
    }

    public func setHiddenOnTheGo(_ hidden: Bool, for bundleIdentifier: String) {
        var set = hiddenOnTheGo
        if hidden { set.insert(bundleIdentifier) } else { set.remove(bundleIdentifier) }
        defaults.set(set.sorted(), forKey: Key.hiddenOnTheGo)
    }

    public var autoHideDelay: AutoHideDelay {
        get { AutoHideDelay(rawValue: defaults.integer(forKey: Key.autoHideDelay)) ?? .off }
        set { defaults.set(newValue.rawValue, forKey: Key.autoHideDelay) }
    }

    /// Bei neuen Apps in der Menüleiste nachfragen (Standard: ja).
    public var askForNewApps: Bool {
        get { defaults.object(forKey: Key.askForNewApps) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.askForNewApps) }
    }

    /// Präsentationsmodus automatisch, sobald der Bildschirm gespiegelt wird (Standard: ja).
    public var presentWhenMirroring: Bool {
        get { defaults.object(forKey: Key.presentWhenMirroring) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.presentWhenMirroring) }
    }

    public var iconSpacing: IconSpacing {
        get { IconSpacing(rawValue: defaults.string(forKey: Key.iconSpacing) ?? "") ?? .standard }
        set { defaults.set(newValue.rawValue, forKey: Key.iconSpacing) }
    }

    /// nil heißt: Kurzbefehl ausgeschaltet. Nie gesetzt: der Standard.
    public func hotKey(for action: HotKeyAction) -> KeyCombo? {
        guard let data = defaults.data(forKey: Key.hotKey(action)) else { return action.defaultCombo }
        guard !data.isEmpty else { return nil }
        return (try? JSONDecoder().decode(KeyCombo.self, from: data)) ?? action.defaultCombo
    }

    public func setHotKey(_ combo: KeyCombo?, for action: HotKeyAction) {
        let data = combo.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        defaults.set(data, forKey: Key.hotKey(action))
    }

    public func resetHotKey(for action: HotKeyAction) {
        defaults.removeObject(forKey: Key.hotKey(action))
    }

    public var hotKeys: [HotKeyAction: KeyCombo] {
        var result: [HotKeyAction: KeyCombo] = [:]
        for action in HotKeyAction.allCases {
            if let combo = hotKey(for: action) { result[action] = combo }
        }
        return result
    }

    public func remember(_ apps: [RunningAppInfo]) {
        var known = knownBundleIdentifiers
        var names = self.names
        var changed = false
        for app in apps {
            guard let identifier = app.bundleIdentifier else { continue }
            if known.insert(identifier).inserted { changed = true }
            if names[identifier] != app.name {
                names[identifier] = app.name
                changed = true
            }
        }
        guard changed else { return }
        defaults.set(known.sorted(), forKey: Key.known)
        defaults.set(names, forKey: Key.names)
    }

    public func rememberAppsWithMenuBarItems(_ identifiers: Set<String>) {
        let merged = appsWithMenuBarItems.union(identifiers)
        guard merged.count != appsWithMenuBarItems.count else { return }
        defaults.set(merged.sorted(), forKey: Key.withItems)
    }

    private var rawPlacements: [String: String] {
        defaults.dictionary(forKey: Key.placements) as? [String: String] ?? [:]
    }
}
