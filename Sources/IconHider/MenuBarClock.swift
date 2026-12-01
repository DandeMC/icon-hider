import AppKit
import ApplicationServices
import IconHiderCore

/// Die Uhr in der Menüleiste und die Mitteilungszentrale auf macOS 27.
///
/// Solange eine Einschränkung gilt, ignoriert MenuBarAgent Klicks auf die Uhr
/// (echte wie über die Bedienungshilfen). Darum: Einschränkung aufheben, kurz
/// warten, bis MenuBarAgent das übernommen hat, den Klick nachspielen, die
/// Einschränkung zurücksetzen. Ein „virtueller“ Klick über die Bedienungshilfen
/// (AXPress) öffnet das Panel auf 27.2 nur für einen Moment; deshalb wird ein
/// echter Mausklick nachgespielt. Die Werte stammen aus Messungen des
/// Hidden-Bar-Projekts auf macOS 27.0.1 bis 27.2.1.
enum MenuBarClock {
    /// Markiert die nachgespielten Klicks, damit Icon Hider sie nicht selbst für Nutzerklicks hält.
    static let syntheticMarker: Int64 = 0x4948_4B43 // "IHKC"

    private static let menuBarAgent = "com.apple.MenuBarAgent"
    private static let clockIdentifier = "com.apple.menuextra.clock"
    private static let notificationCenter = "com.apple.notificationcenterui"
    /// Nur das Panel der Mitteilungszentrale hat „Widgets bearbeiten“, ein einzelnes Banner nicht.
    private static let panelControlIdentifier = "widget-editor-button"
    private static let messagingTimeout: Float = 0.5
    /// MenuBarAgent übernimmt eine aufgehobene Einschränkung nach 40–90 ms und
    /// antwortet erst dann wieder auf Bedienungshilfen. Die Suche nach der Uhr nach
    /// dieser Pause hält den Klick also genau so lange zurück wie nötig.
    private static let liftDelay: TimeInterval = 0.03

    struct Processes: Sendable {
        let menuBarAgent: pid_t?
        let notificationCenter: [pid_t]
    }

    struct Check: Sendable {
        let clockFrames: [CGRect]
        let panelOpen: Bool
    }

    @MainActor
    static func processes() -> Processes {
        Processes(
            menuBarAgent: NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgent).first?.processIdentifier,
            notificationCenter: NSRunningApplication.runningApplications(withBundleIdentifier: notificationCenter).map(\.processIdentifier))
    }

    /// Das Panel ist so hoch wie der Bildschirm; Banner und Widgets sind kleiner.
    @MainActor
    static func minimumPanelHeight() -> CGFloat {
        (NSScreen.screens.map(\.frame.height).min() ?? 0) / 2
    }

    /// Nur Klicks in einer Menüleiste lösen überhaupt eine Suche nach der Uhr aus.
    /// `location` in globalen Koordinaten mit Ursprung oben links.
    @MainActor
    static func isInMenuBar(_ location: CGPoint) -> Bool {
        guard let primaryHeight = NSScreen.screens.first?.frame.maxY else { return false }
        return NSScreen.screens.contains { screen in
            let top = primaryHeight - screen.frame.maxY
            let height = max(screen.frame.maxY - screen.visibleFrame.maxY,
                             screen.safeAreaInsets.top,
                             NSStatusBar.system.thickness)
            return location.x >= screen.frame.minX && location.x <= screen.frame.maxX
                && location.y >= top && location.y <= top + height
        }
    }

    /// Wo die Uhren gerade sind (eine pro Bildschirm) und ob das Panel offen ist.
    static func check(_ processes: Processes, minimumPanelHeight: CGFloat) async -> Check {
        await onBackground {
            Check(clockFrames: clockFrames(agent: processes.menuBarAgent),
                  panelOpen: notificationCenterIsOpen(processes.notificationCenter, minimumHeight: minimumPanelHeight))
        }
    }

    /// Spielt den Klick auf die Uhr nach. `restore` wird genau einmal aufgerufen,
    /// sobald die Einschränkung zurückkommen darf (auf einem Hintergrund-Thread).
    static func press(at location: CGPoint,
                      attempt: ClockAttempt,
                      processes: Processes,
                      minimumPanelHeight: CGFloat,
                      restore: @escaping @Sendable () -> Void) async -> ClockPressOutcome {
        await onBackground {
            Thread.sleep(forTimeInterval: liftDelay)
            guard let frame = clockFrames(agent: processes.menuBarAgent)
                .first(where: { ClockGeometry.isOnClock(location, frame: $0) }) else {
                restore()
                return .noClock
            }
            // Ein Panel, das doch schon aufging, nicht durch einen zweiten Klick wieder schließen.
            if notificationCenterIsOpen(processes.notificationCenter, minimumHeight: minimumPanelHeight) {
                restore()
                return .panelShown
            }
            let point = ClockGeometry.replayPoint(pointer: CGEvent(source: nil)?.location, clockFrame: frame)
            guard postClick(at: point) else {
                restore()
                return .noClock
            }
            let pressedAt = ProcessInfo.processInfo.systemUptime
            var restored = false
            while true {
                let elapsed = ProcessInfo.processInfo.systemUptime - pressedAt
                if let delay = attempt.restoreAfterPress, !restored, elapsed >= delay {
                    restore()
                    restored = true
                }
                if notificationCenterIsOpen(processes.notificationCenter, minimumHeight: minimumPanelHeight) {
                    if !restored { restore() }
                    return .panelShown
                }
                if elapsed >= attempt.panelTimeout {
                    if !restored { restore() }
                    return .noPanel
                }
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
    }

    // MARK: - Bedienungshilfen und Fensterliste

    /// Jedes Element sitzt in einer Gruppe: Leiste › Gruppe › Menüleisten-Element.
    private static func clockFrames(agent: pid_t?) -> [CGRect] {
        guard let agent else { return [] }
        let application = AXUIElementCreateApplication(agent)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        guard let barValue = value(of: application, "AXExtrasMenuBar"),
              CFGetTypeID(barValue) == AXUIElementGetTypeID() else { return [] }
        let bar = barValue as! AXUIElement
        var frames: [CGRect] = []
        for group in children(of: bar) {
            for item in [group] + children(of: group)
            where value(of: item, "AXIdentifier") as? String == clockIdentifier {
                if let frame = frame(of: item) {
                    frames.append(frame)
                }
            }
        }
        return frames
    }

    /// Fenster, Ebene und Größe sind ohne Bildschirmaufnahme-Recht lesbar.
    /// Ein Banner kann so hoch sein wie das Panel; darum entscheidet im Zweifel,
    /// ob „Widgets bearbeiten“ zu sehen ist.
    private static func notificationCenterIsOpen(_ owners: [pid_t], minimumHeight: CGFloat) -> Bool {
        guard !owners.isEmpty,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let windowUp = windows.contains { window in
            guard let pid = window[kCGWindowOwnerPID as String] as? Int, owners.contains(pid_t(pid)),
                  let layer = window[kCGWindowLayer as String] as? Int, layer >= 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
            return frame.height >= minimumHeight
        }
        guard windowUp else { return false }
        guard let identifiers = identifiers(in: owners) else { return true }
        return identifiers.contains(panelControlIdentifier)
    }

    private static func identifiers(in owners: [pid_t]) -> [String]? {
        var found: [String] = []
        for pid in owners {
            let application = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(application, messagingTimeout)
            guard let windows = value(of: application, "AXWindows") as? [AXUIElement] else { return nil }
            for window in windows {
                collectIdentifiers(of: window, depth: 0, into: &found)
            }
        }
        return found
    }

    /// Die Bedienelemente des Panels liegen vier Ebenen unter dem Fenster.
    private static func collectIdentifiers(of element: AXUIElement, depth: Int, into found: inout [String]) {
        if let identifier = value(of: element, "AXIdentifier") as? String {
            found.append(identifier)
        }
        guard depth < 5 else { return }
        for child in children(of: element) {
            collectIdentifiers(of: child, depth: depth + 1, into: &found)
        }
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let positionValue = value(of: element, "AXPosition"),
              let sizeValue = value(of: element, "AXSize"),
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    private static func value(of element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        value(of: element, "AXChildren") as? [AXUIElement] ?? []
    }

    // MARK: - Klick nachspielen

    /// Beide Ereignisse werden vorher gebaut, damit nie ein Drücken ohne Loslassen
    /// gesendet wird. Keine Modifikatortasten übernehmen.
    private static func postClick(at point: CGPoint) -> Bool {
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown,
                                 mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp,
                               mouseCursorPosition: point, mouseButton: .left) else { return false }
        for event in [down, up] {
            event.flags = []
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    private static func onBackground<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInteractive).async {
                continuation.resume(returning: work())
            }
        }
    }
}
