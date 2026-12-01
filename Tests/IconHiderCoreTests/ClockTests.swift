import CoreGraphics
import Foundation
import Testing
@testable import IconHiderCore

@Suite("Uhr-Klick")
struct ClockTests {
    // Gemessen auf einem MacBook Pro mit Notch (macOS 27.2.1): x 1909, y 8, 126 × 22 pt.
    private let clock = CGRect(x: 1909, y: 8, width: 126, height: 22)

    @Test("Klicks auf und knapp neben der Uhr zählen")
    func clicksOnClock() {
        #expect(ClockGeometry.isOnClock(CGPoint(x: 1972, y: 19), frame: clock))
        #expect(ClockGeometry.isOnClock(CGPoint(x: 1903, y: 19), frame: clock))   // 6 pt zum Nachbarn
        #expect(ClockGeometry.isOnClock(CGPoint(x: 2056, y: 19), frame: clock))   // bis zum Rand
        #expect(ClockGeometry.isOnClock(CGPoint(x: 1972, y: 0), frame: clock))    // ganz oben am Rand
    }

    @Test("Klicks auf das Nachbar-Icon oder unter der Leiste zählen nicht")
    func clicksBesideClock() {
        #expect(!ClockGeometry.isOnClock(CGPoint(x: 1901, y: 19), frame: clock))
        #expect(!ClockGeometry.isOnClock(CGPoint(x: 1972, y: 33), frame: clock))
    }

    @Test("Der nachgespielte Klick landet am Mauszeiger, wenn der genau auf der Uhr steht")
    func replayPoint() {
        let pointer = CGPoint(x: 2000, y: 15)
        let center = CGPoint(x: clock.midX, y: clock.midY)
        #expect(ClockGeometry.replayPoint(pointer: pointer, clockFrame: clock) == pointer)
        #expect(ClockGeometry.replayPoint(pointer: CGPoint(x: 2000, y: 1), clockFrame: clock) == center)
        #expect(ClockGeometry.replayPoint(pointer: CGPoint(x: 400, y: 300), clockFrame: clock) == center)
        #expect(ClockGeometry.replayPoint(pointer: nil, clockFrame: clock) == center)
    }

    @Test("Nur nach einem schnellen Versuch ohne Panel gibt es einen zweiten")
    func attempts() {
        #expect(ClockAttempt.quick.next(after: .noPanel) == .patient)
        #expect(ClockAttempt.quick.next(after: .panelShown) == nil)
        #expect(ClockAttempt.quick.next(after: .noClock) == nil)
        #expect(ClockAttempt.patient.next(after: .noPanel) == nil)
        #expect(ClockAttempt.quick.restoreAfterPress == 0.04)
        #expect(ClockAttempt.patient.restoreAfterPress == nil)
    }

    @Test("Für die Uhr wird kurz nichts gehalten")
    func clockLiftHoldsNothing() {
        let plan = VisibilityPolicy.plan(mode: .collapsed,
                                         runningApps: [app("a")],
                                         knownBundleIdentifiers: [],
                                         placements: ["a": .hidden],
                                         peek: nil,
                                         liftEverything: true,
                                         ownBundleIdentifier: ownID)
        #expect(plan.restriction == .none)
        #expect(plan.appsToHide == ["a"])
    }
}
