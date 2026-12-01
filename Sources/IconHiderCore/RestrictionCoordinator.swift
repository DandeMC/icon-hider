import Foundation

/// Eine von macOS bestätigte Einschränkung. Gilt, bis `invalidate()` gerufen wird
/// oder der Prozess endet (dann hebt macOS sie selbst auf).
@MainActor
public protocol RestrictionToken: AnyObject, Sendable {
    func invalidate()
}

/// Spricht mit macOS. In der App: der Prüfungsmodus. In Tests: eine Attrappe.
@MainActor
public protocol RestrictionActivator: AnyObject {
    func activate(allowed: [String],
                  completion: @escaping @MainActor (Result<any RestrictionToken, any Error>) -> Void)
}

/// Die einzige Stelle, die Einschränkungen anlegt, tauscht und aufhebt.
///
/// Regeln:
/// - Neueste Anfrage gewinnt. Eine verspätete Antwort für eine überholte
///   Anfrage wird sofort wieder aufgehoben.
/// - Erst die neue Einschränkung aktivieren, dann die alte aufheben, damit die
///   Leiste beim Wechsel nicht kurz alles zeigt.
/// - Scheitert eine Aktualisierung, bleibt die alte Einschränkung stehen.
///   Scheitert das erste Verstecken, wird nichts gehalten: Im Zweifel ist alles
///   sichtbar, nie dauerhaft versteckt.
/// - Antwortet macOS nicht innerhalb von `timeout`, gilt die Anfrage als gescheitert.
@MainActor
public final class RestrictionCoordinator {
    public enum Event: Equatable, Sendable {
        /// macOS hält jetzt diese Einschränkung.
        case holding(Restriction)
        /// Nichts wird mehr gehalten, alles ist sichtbar.
        case released
        /// Die Anfrage ist gescheitert. `stillHolding` ist das, was weiter gilt.
        case failed(message: String, stillHolding: Restriction?)
    }

    public typealias Scheduler = @MainActor (TimeInterval, @escaping @MainActor @Sendable () -> Void) -> Void

    public private(set) var held: Restriction = .none
    /// Die Einschränkung, auf deren Bestätigung gerade gewartet wird.
    public private(set) var pending: Restriction?
    public var onEvent: ((Event) -> Void)?

    /// Was gelten wird, sobald nichts mehr unterwegs ist.
    public var target: Restriction { pending ?? held }
    public var isApplying: Bool { pending != nil }

    private let activator: RestrictionActivator
    private let timeout: TimeInterval
    private let schedule: Scheduler
    private var token: (any RestrictionToken)?
    private var generation = 0

    public init(activator: RestrictionActivator,
                timeout: TimeInterval = 10,
                schedule: @escaping Scheduler = RestrictionCoordinator.defaultSchedule) {
        self.activator = activator
        self.timeout = timeout
        self.schedule = schedule
    }

    nonisolated public static func defaultSchedule(_ delay: TimeInterval,
                                                   _ action: @escaping @MainActor @Sendable () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            action()
        }
    }

    /// Setzt `wanted` durch. `force` aktiviert auch eine unveränderte Liste neu
    /// (zum Beispiel nach dem Aufwachen aus dem Ruhezustand).
    public func apply(_ wanted: Restriction, force: Bool = false) {
        if !force && wanted == target { return }
        generation += 1
        let current = generation

        switch wanted {
        case .none:
            pending = nil
            releaseHeld()
            onEvent?(.released)
        case .allowOnly(let allowed):
            pending = wanted
            schedule(timeout) { [weak self] in
                self?.timedOut(current)
            }
            activator.activate(allowed: allowed) { [weak self] result in
                guard let self else {
                    if case .success(let orphan) = result { orphan.invalidate() }
                    return
                }
                self.finish(current, wanted, result)
            }
        }
    }

    /// Hebt alles auf, etwa beim Beenden der App.
    public func releaseAll() {
        generation += 1
        pending = nil
        releaseHeld()
    }

    private func finish(_ requestGeneration: Int,
                        _ wanted: Restriction,
                        _ result: Result<any RestrictionToken, any Error>) {
        guard requestGeneration == generation else {
            // Überholt: Eine neuere Anfrage läuft schon oder es wurde aufgehoben.
            if case .success(let stale) = result { stale.invalidate() }
            return
        }
        pending = nil
        switch result {
        case .success(let newToken):
            let old = token
            token = newToken
            held = wanted
            old?.invalidate()
            onEvent?(.holding(wanted))
        case .failure(let error):
            onEvent?(.failed(message: error.localizedDescription,
                             stillHolding: token == nil ? nil : held))
        }
    }

    private func timedOut(_ requestGeneration: Int) {
        guard requestGeneration == generation, pending != nil else { return }
        // Neue Generation: Kommt die Antwort doch noch, hebt sie sich selbst auf.
        generation += 1
        pending = nil
        onEvent?(.failed(message: "macOS hat nicht innerhalb von \(Int(timeout)) Sekunden geantwortet.",
                         stillHolding: token == nil ? nil : held))
    }

    private func releaseHeld() {
        token?.invalidate()
        token = nil
        held = .none
    }
}
