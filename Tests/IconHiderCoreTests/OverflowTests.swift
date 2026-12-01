import CoreGraphics
import Testing
@testable import IconHiderCore

@Suite("Doppelpfeil")
struct OverflowTests {
    // Eingebauter Bildschirm 2056 pt breit (MacBook Pro 16"), daneben einer mit 2560 pt.
    private let screens: [ClosedRange<CGFloat>] = [0...2056, 2056...4616]
    private let builtIn = OverflowButtonInfo(isOpen: false, frame: CGRect(x: 1180, y: 0, width: 30, height: 30))
    private let external = OverflowButtonInfo(isOpen: false, frame: CGRect(x: 3900, y: 0, width: 30, height: 30))

    @Test("Ohne Doppelpfeil wird gewartet")
    func waitsWithoutButton() {
        #expect(OverflowChooser.decide([], pointerX: 100, screens: screens) == .wait)
    }

    @Test("Geöffnet wird der auf dem Bildschirm des Mauszeigers")
    func opensOnPointerScreen() {
        #expect(OverflowChooser.decide([builtIn, external], pointerX: 3000, screens: screens) == .open(1))
        #expect(OverflowChooser.decide([builtIn, external], pointerX: 500, screens: screens) == .open(0))
    }

    @Test("Gibt es auf dem Bildschirm des Mauszeigers keinen, dann den ersten")
    func fallsBackToFirst() {
        #expect(OverflowChooser.decide([builtIn], pointerX: 3000, screens: screens) == .open(0))
        #expect(OverflowChooser.decide([builtIn], pointerX: nil, screens: screens) == .open(0))
    }

    @Test("Ist er schon offen, passiert nichts")
    func alreadyOpen() {
        let open = OverflowButtonInfo(isOpen: true, frame: builtIn.frame)
        #expect(OverflowChooser.decide([open, external], pointerX: 500, screens: screens) == .alreadyOpen)
    }

    @Test("Standard ist: selbst öffnen")
    func standardIsManual() {
        #expect(OverflowOpening.standard == .manual)
    }
}
