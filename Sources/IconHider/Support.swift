import AppKit
import Carbon.HIToolbox
import IconHiderCore
import Observation
import os
import ServiceManagement

// MARK: - Protokoll

/// Merkt sich die letzten Ereignisse für die Diagnose und schreibt sie ins
/// Systemprotokoll (Konsole.app, Filter: io.github.dandemc.IconHider).
@MainActor
@Observable
final class EventLog {
    static let shared = EventLog()

    private(set) var lines: [String] = []

    @ObservationIgnored private let logger = Logger(subsystem: "io.github.dandemc.IconHider", category: "app")
    @ObservationIgnored private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    func add(_ message: String) {
        logger.notice("\(message, privacy: .public)")
        lines.append("\(formatter.string(from: Date())) \(message)")
        if lines.count > 300 {
            lines.removeFirst(lines.count - 300)
        }
    }
}

// MARK: - Globale Kurzbefehle

/// Systemweite Kurzbefehle über Carbon. Brauchen keine Berechtigung; der fürs
/// Umschalten ist auch der Notausgang, falls der Knopf einmal nicht zu sehen ist.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var handlerRef: EventHandlerRef?
    private var registered: [HotKeyAction: EventHotKeyRef] = [:]
    private var handlers: [HotKeyAction: @MainActor () -> Void] = [:]

    /// Meldet false, wenn macOS die Kombination nicht annimmt.
    @discardableResult
    func register(_ action: HotKeyAction, combo: KeyCombo?, handler: @escaping @MainActor () -> Void) -> Bool {
        installHandlerIfNeeded()
        unregister(action)
        handlers[action] = handler
        guard let combo else { return true }
        var reference: EventHotKeyRef?
        let identifier = EventHotKeyID(signature: OSType(0x4948_4B59), id: action.carbonID) // "IHKY"
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, identifier,
                                         GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else { return false }
        registered[action] = reference
        return true
    }

    func unregister(_ action: HotKeyAction) {
        if let reference = registered.removeValue(forKey: action) {
            UnregisterEventHotKey(reference)
        }
    }

    func isRegistered(_ action: HotKeyAction) -> Bool {
        registered[action] != nil
    }

    fileprivate func fire(_ carbonID: UInt32) {
        guard let action = HotKeyAction.action(forCarbonID: carbonID) else { return }
        handlers[action]?()
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr else { return status }
            // Carbon-Ereignisse kommen auf dem Main-Thread an.
            MainActor.assumeIsolated { HotKeyCenter.shared.fire(identifier.id) }
            return noErr
        }, 1, &eventType, nil, &handlerRef)
    }
}

/// Namen für Tasten, die beim Aufnehmen keinen druckbaren Buchstaben liefern.
enum KeyNames {
    static func name(keyCode: UInt16, characters: String?) -> String {
        let special: [UInt16: String] = [
            49: "Leertaste", 36: "↩", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        if let name = special[keyCode] { return name }
        let text = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return text.isEmpty ? "Taste \(keyCode)" : text
    }

    /// NSEvent-Modifikatoren in die Carbon-Form, die RegisterEventHotKey braucht.
    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= KeyCombo.command }
        if flags.contains(.shift) { result |= KeyCombo.shift }
        if flags.contains(.option) { result |= KeyCombo.option }
        if flags.contains(.control) { result |= KeyCombo.control }
        return result
    }
}

// MARK: - Autostart

@MainActor
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

// MARK: - Kurze Hinweise unter dem Knopf

@MainActor
final class NoticePresenter {
    private var popover: NSPopover?
    private var closeTask: Task<Void, Never>?

    func show(_ text: String, relativeTo view: NSView?) {
        guard let view, view.window != nil else { return }
        popover?.performClose(nil)

        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = 320
        label.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 320),
        ])
        container.layoutSubtreeIfNeeded()

        let controller = NSViewController()
        controller.view = container
        controller.preferredContentSize = container.fittingSize

        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = controller
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        self.popover = popover

        closeTask?.cancel()
        closeTask = Task { [weak popover] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            popover?.performClose(nil)
        }
    }
}
