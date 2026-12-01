import CoreGraphics
import Foundation

/// Ein Klick auf Datum und Uhrzeit öffnet normalerweise die Mitteilungszentrale.
/// Solange der Prüfungsmodus etwas versteckt, ignoriert macOS 27 diesen Klick.
/// Icon Hider hebt die Einschränkung deshalb kurz auf, spielt den Klick nach und
/// setzt sie sofort wieder. Die Mitteilungszentrale bleibt dabei offen
/// (gemessen vom Hidden-Bar-Projekt auf macOS 27.2).
///
/// Koordinaten hier sind global mit Ursprung oben links, wie bei den
/// Bedienungshilfen und CGEvent.
public enum ClockGeometry {
    /// macOS nimmt Klicks etwas neben dem Rahmen der Uhr noch an: zum Nachbar-Icon
    /// hin bis 6 pt, zum Bildschirmrand hin bis zum Rand (gemessen auf 27.2.1).
    public static let paddingTowardNeighbour: CGFloat = 6
    public static let paddingTowardScreenEdge: CGFloat = 24
    /// Auf einem MacBook mit Notch beginnt die Uhr 8 pt unter dem Bildschirmrand.
    /// Wer die Maus ganz nach oben schiebt und klickt, meint trotzdem die Uhr.
    public static let paddingAbove: CGFloat = 10
    public static let paddingBelow: CGFloat = 2

    /// Hat der Nutzer auf die Uhr geklickt? Großzügig, auch knapp darüber.
    public static func isOnClock(_ point: CGPoint, frame: CGRect) -> Bool {
        isInClockColumn(point.x, frame: frame)
            && point.y >= frame.minY - paddingAbove
            && point.y < frame.maxY + paddingBelow
    }

    /// Wo der nachgespielte Klick landet: am Mauszeiger, wenn der genau auf der
    /// Uhr steht (dann springt nichts), sonst in der Mitte der Uhr.
    public static func replayPoint(pointer: CGPoint?, clockFrame: CGRect) -> CGPoint {
        if let pointer,
           isInClockColumn(pointer.x, frame: clockFrame),
           pointer.y >= clockFrame.minY, pointer.y < clockFrame.maxY {
            return pointer
        }
        return CGPoint(x: clockFrame.midX, y: clockFrame.midY)
    }

    private static func isInClockColumn(_ x: CGFloat, frame: CGRect) -> Bool {
        x >= frame.minX - paddingTowardNeighbour && x <= frame.maxX + paddingTowardScreenEdge
    }
}

public enum ClockPressOutcome: Equatable, Sendable {
    case panelShown
    case noPanel
    case noClock
}

public enum ClockAttempt: Equatable, Sendable {
    /// Einschränkung 40 ms nach dem Klick zurück: Die Icons blitzen nur kurz auf.
    case quick
    /// Ersatz, wenn das nicht reichte: Einschränkung erst zurück, wenn das Panel offen ist.
    case patient

    /// Wann die Einschränkung zurückkommt; nil heißt: sobald das Panel offen ist.
    public var restoreAfterPress: TimeInterval? {
        self == .quick ? 0.04 : nil
    }

    /// So lange wird nach dem Klick auf das Panel gewartet.
    public var panelTimeout: TimeInterval {
        self == .quick ? 0.3 : 0.6
    }

    public func next(after outcome: ClockPressOutcome) -> ClockAttempt? {
        self == .quick && outcome == .noPanel ? .patient : nil
    }
}
