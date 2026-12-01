import CoreGraphics
import Foundation

/// Passen nicht alle Icons neben die Notch, zeigt macOS 27 einen Doppelpfeil (»).
/// Ein Klick darauf zeigt die übrigen Icons. Icon Hider kann ihn beim Zeigen der
/// Icons gleich mit öffnen – oder ihn dir überlassen.
public enum OverflowOpening: String, CaseIterable, Sendable {
    /// macOS-Standard: Den Doppelpfeil öffnest du selbst.
    case manual
    /// Beim Zeigen der Icons öffnet Icon Hider ihn mit und schließt ihn beim Verstecken wieder.
    case automatic

    public static let standard: OverflowOpening = .manual

    public var title: String {
        switch self {
        case .manual: return "Selbst öffnen"
        case .automatic: return "Automatisch mit öffnen"
        }
    }
}

/// Ein Doppelpfeil, wie die Bedienungshilfen ihn melden (Rahmen global, Ursprung oben links).
public struct OverflowButtonInfo: Equatable, Sendable {
    public let isOpen: Bool
    public let frame: CGRect?

    public init(isOpen: Bool, frame: CGRect?) {
        self.isOpen = isOpen
        self.frame = frame
    }
}

public enum OverflowDecision: Equatable, Sendable {
    /// Noch kein Doppelpfeil da – vielleicht ordnet macOS die Leiste gerade noch.
    case wait
    /// Er ist schon offen; nichts tun.
    case alreadyOpen
    /// Diesen öffnen (Index in der Liste).
    case open(Int)
}

public enum OverflowChooser {
    /// macOS zeigt einen Doppelpfeil pro Bildschirm. Geöffnet wird der auf dem
    /// Bildschirm, auf dem der Mauszeiger steht (dort hast du gerade geklickt);
    /// gibt es dort keinen, der erste.
    /// `screens`: waagerechte Ausdehnung jedes Bildschirms.
    public static func decide(_ buttons: [OverflowButtonInfo],
                              pointerX: CGFloat?,
                              screens: [ClosedRange<CGFloat>]) -> OverflowDecision {
        guard !buttons.isEmpty else { return .wait }
        let pointerScreen = pointerX.flatMap { x in screens.first { $0.contains(x) } }
        let onPointerScreen = buttons.indices.filter { index in
            guard let pointerScreen, let frame = buttons[index].frame else { return true }
            return pointerScreen.contains(frame.midX)
        }
        let candidates = onPointerScreen.isEmpty ? Array(buttons.indices) : onPointerScreen
        if candidates.contains(where: { buttons[$0].isOpen }) {
            return .alreadyOpen
        }
        if let closed = candidates.first(where: { !buttons[$0].isOpen }) {
            return .open(closed)
        }
        return .wait
    }
}
