import Foundation
import IconHiderCore
import MenuBarPrivate

/// Setzt Einschränkungen über den Prüfungsmodus von macOS 27 durch.
@MainActor
final class AssessmentActivator: RestrictionActivator {
    /// macOS' eigene Elemente (Uhr, WLAN, Kontrollzentrum …) tragen Nummern statt
    /// Bundle-IDs. Welche Nummer was ist, ist nicht dokumentiert; unbekannte
    /// ignoriert macOS. 0–63 deckt alle ab (gemessen vom Hidden-Bar-Projekt).
    static let systemItemsToKeep: [NSNumber] = (0..<64).map { NSNumber(value: $0) }

    static var isAvailable: Bool { MBPAssessmentIsAvailable() }
    static var unavailableReason: String? { MBPAssessmentUnavailableReason() }

    func activate(allowed: [String],
                  completion: @escaping @MainActor (Result<any RestrictionToken, any Error>) -> Void) {
        MBPAssessmentActivate(Self.systemItemsToKeep, allowed) { assertion, error in
            // Die Objective-C-Brücke ruft immer auf der Main-Queue zurück.
            MainActor.assumeIsolated {
                if let assertion {
                    completion(.success(AssessmentToken(assertion)))
                } else {
                    completion(.failure(error ?? AssessmentError.noReason))
                }
            }
        }
    }
}

enum AssessmentError: LocalizedError {
    case noReason

    var errorDescription: String? {
        "macOS hat die Einschränkung ohne Begründung abgelehnt."
    }
}

@MainActor
final class AssessmentToken: RestrictionToken {
    private var assertion: Any?

    init(_ assertion: Any) {
        self.assertion = assertion
    }

    func invalidate() {
        guard let assertion else { return }
        self.assertion = nil
        MBPAssessmentInvalidate(assertion)
    }
}
