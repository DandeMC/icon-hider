import Foundation

/// Eine Tastenkombination, wie Carbon sie für globale Kurzbefehle braucht.
public struct KeyCombo: Codable, Hashable, Sendable {
    // Carbon-Modifikatoren (Events.h), hier ohne Carbon-Import.
    public static let command: UInt32 = 1 << 8
    public static let shift: UInt32 = 1 << 9
    public static let option: UInt32 = 1 << 11
    public static let control: UInt32 = 1 << 12

    public let keyCode: UInt32
    public let modifiers: UInt32
    /// Wie die Taste heißt, z. B. „M“ oder „F5“ – nur für die Anzeige.
    public let keyName: String

    public init(keyCode: UInt32, modifiers: UInt32, keyName: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyName = keyName
    }

    /// Gleich ist, was dieselben Tasten drückt; der Anzeigename zählt nicht.
    public static func == (lhs: KeyCombo, rhs: KeyCombo) -> Bool {
        lhs.keyCode == rhs.keyCode && lhs.modifiers == rhs.modifiers
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(keyCode)
        hasher.combine(modifiers)
    }

    public var displayString: String {
        var symbols = ""
        if modifiers & Self.control != 0 { symbols += "⌃" }
        if modifiers & Self.option != 0 { symbols += "⌥" }
        if modifiers & Self.shift != 0 { symbols += "⇧" }
        if modifiers & Self.command != 0 { symbols += "⌘" }
        return symbols + keyName
    }

    /// Mindestens ⌘, ⌥ oder ⌃ – sonst würde der Kurzbefehl normales Tippen schlucken.
    public var isUsable: Bool {
        modifiers & (Self.command | Self.option | Self.control) != 0
    }
}

/// Wofür es einen globalen Kurzbefehl gibt.
public enum HotKeyAction: String, CaseIterable, Codable, Sendable {
    case toggle
    case search
    case presentation

    public var title: String {
        switch self {
        case .toggle: return "Icons zeigen / verstecken"
        case .search: return "Versteckte Apps suchen"
        case .presentation: return "Präsentationsmodus"
        }
    }

    /// Kennung für Carbon (1, 2, 3 …).
    public var carbonID: UInt32 {
        UInt32((Self.allCases.firstIndex(of: self) ?? 0) + 1)
    }

    public static func action(forCarbonID id: UInt32) -> HotKeyAction? {
        allCases.first { $0.carbonID == id }
    }

    private static let all = KeyCombo.control | KeyCombo.option | KeyCombo.command

    public var defaultCombo: KeyCombo {
        switch self {
        case .toggle: return KeyCombo(keyCode: 46, modifiers: Self.all, keyName: "M")
        case .search: return KeyCombo(keyCode: 3, modifiers: Self.all, keyName: "F")
        case .presentation: return KeyCombo(keyCode: 35, modifiers: Self.all, keyName: "P")
        }
    }
}

public enum ShortcutRules {
    public enum Problem: Equatable, Sendable {
        case needsModifier
        case alreadyUsed(by: HotKeyAction)

        public var message: String {
            switch self {
            case .needsModifier: return "Bitte mit ⌘, ⌥ oder ⌃ kombinieren."
            case .alreadyUsed(let action): return "Schon vergeben für „\(action.title)“."
            }
        }
    }

    public static func problem(with combo: KeyCombo,
                               for action: HotKeyAction,
                               current: [HotKeyAction: KeyCombo]) -> Problem? {
        guard combo.isUsable else { return .needsModifier }
        if let other = current.first(where: { $0.key != action && $0.value == combo })?.key {
            return .alreadyUsed(by: other)
        }
        return nil
    }
}
