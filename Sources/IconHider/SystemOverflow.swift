import AppKit
import ApplicationServices
import IconHiderCore

/// Der Doppelpfeil (») von macOS 27. MenuBarAgent zeichnet ihn, sobald nicht alle
/// Icons neben die Notch passen. Erkennbar ist er nur an seiner Kennung; der
/// sichtbare Name hängt von der Sprache ab. Geöffnet wird er wie ein Klick über
/// die Bedienungshilfen (AXPress) – nie über einen nachgespielten Mausklick.
enum SystemOverflow {
    private static let closedIdentifier = "menu-bar-overflow-indicator"
    private static let openIdentifier = "menu-bar-overflow-indicator-expanded"
    private static let maxDepth = 6
    private static let messagingTimeout: Float = 0.5
    /// Nach dem Zeigen der Icons ordnet macOS die Leiste neu; erst dann steht fest,
    /// ob und wo ein Doppelpfeil nötig ist.
    private static let settleDelay: TimeInterval = 0.5
    private static let pollInterval: TimeInterval = 0.2
    private static let giveUpAfter: TimeInterval = 3

    enum Outcome: Sendable, Equatable {
        case opened
        case alreadyOpen
        case notNeeded
        case cancelled
        case failed(String)

        var logText: String {
            switch self {
            case .opened: return "Doppelpfeil automatisch geöffnet"
            case .alreadyOpen: return "Doppelpfeil war schon offen"
            case .notNeeded: return "Kein Doppelpfeil nötig – alle Icons passen in die Leiste"
            case .cancelled: return "Doppelpfeil: abgebrochen, die Icons wurden wieder versteckt"
            case .failed(let reason): return "Doppelpfeil ließ sich nicht öffnen: \(reason)"
            }
        }
    }

    /// Thread-sicheres Abbruch-Signal für die Suche im Hintergrund.
    final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        var isCancelled: Bool { lock.withLock { cancelled } }

        func cancel() {
            lock.withLock { cancelled = true }
        }
    }

    @MainActor
    static func agentProcess() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first?.processIdentifier
    }

    /// Waagerechte Ausdehnung jedes Bildschirms (gleich in beiden Koordinatensystemen).
    @MainActor
    static func screenRanges() -> [ClosedRange<CGFloat>] {
        NSScreen.screens.map { $0.frame.minX...$0.frame.maxX }
    }

    /// Wartet, bis macOS die Leiste neu geordnet hat, und öffnet dann den Doppelpfeil.
    static func openAfterExpand(agent: pid_t?,
                                pointerX: CGFloat?,
                                screens: [ClosedRange<CGFloat>],
                                cancellation: Cancellation) async -> Outcome {
        await onBackground {
            guard let agent else { return .failed("MenuBarAgent nicht gefunden") }
            Thread.sleep(forTimeInterval: settleDelay)
            let deadline = ProcessInfo.processInfo.systemUptime + giveUpAfter
            while ProcessInfo.processInfo.systemUptime < deadline {
                if cancellation.isCancelled { return .cancelled }
                let buttons = readButtons(agent: agent)
                let decision = OverflowChooser.decide(buttons.map(\.info), pointerX: pointerX, screens: screens)
                switch decision {
                case .alreadyOpen:
                    return .alreadyOpen
                case .open(let index):
                    let error = AXUIElementPerformAction(buttons[index].element, "AXPress" as CFString)
                    return error == .success ? .opened : .failed("macOS meldet Fehler \(error.rawValue)")
                case .wait:
                    Thread.sleep(forTimeInterval: pollInterval)
                }
            }
            return .notNeeded
        }
    }

    /// Schließt einen offenen Doppelpfeil (beim Verstecken). Meldet, ob einer offen war.
    static func closeIfOpen(agent: pid_t?) async -> Bool {
        await onBackground {
            guard let agent else { return false }
            var closed = false
            for button in readButtons(agent: agent) where button.info.isOpen {
                if AXUIElementPerformAction(button.element, "AXPress" as CFString) == .success {
                    closed = true
                }
            }
            return closed
        }
    }

    // MARK: - Bedienungshilfen

    private struct Button {
        let element: AXUIElement
        let info: OverflowButtonInfo
    }

    /// Derselbe Doppelpfeil ist im Baum über zwei Wege erreichbar; er zählt nur einmal.
    private static func readButtons(agent: pid_t) -> [Button] {
        let application = AXUIElementCreateApplication(agent)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        var found: [Button] = []
        collect(application, depth: 0, into: &found)
        var unique: [Button] = []
        for button in found where !unique.contains(where: { $0.info == button.info && button.info.frame != nil }) {
            unique.append(button)
        }
        return unique
    }

    private static func collect(_ element: AXUIElement, depth: Int, into found: inout [Button]) {
        let identifier = value(of: element, "AXIdentifier") as? String
        if identifier == closedIdentifier || identifier == openIdentifier {
            found.append(Button(element: element,
                                info: OverflowButtonInfo(isOpen: identifier == openIdentifier, frame: frame(of: element))))
            return
        }
        guard depth < maxDepth else { return }
        for child in value(of: element, "AXChildren") as? [AXUIElement] ?? [] {
            AXUIElementSetMessagingTimeout(child, messagingTimeout)
            collect(child, depth: depth + 1, into: &found)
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

    private static func onBackground<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: work())
            }
        }
    }
}
