import Testing
@testable import IconHiderCore

@MainActor
@Suite("Steuerung der Einschränkung")
struct RestrictionCoordinatorTests {
    let activator = FakeActivator()
    let scheduler = ManualScheduler()

    private func makeCoordinator() -> RestrictionCoordinator {
        RestrictionCoordinator(activator: activator, schedule: scheduler.schedule)
    }

    @Test("Die alte Einschränkung fällt erst, wenn die neue bestätigt ist")
    func swapsWithoutFlash() {
        let coordinator = makeCoordinator()
        var events: [RestrictionCoordinator.Event] = []
        coordinator.onEvent = { events.append($0) }

        coordinator.apply(.allowOnly(["a"]))
        let first = FakeToken("erste")
        activator.requests[0].complete(.success(first))

        coordinator.apply(.allowOnly(["a", "b"]))
        #expect(first.invalidated == false)

        let second = FakeToken("zweite")
        activator.requests[1].complete(.success(second))
        #expect(first.invalidated)
        #expect(second.invalidated == false)
        #expect(coordinator.held == .allowOnly(["a", "b"]))
        #expect(events == [.holding(.allowOnly(["a"])), .holding(.allowOnly(["a", "b"]))])
    }

    @Test("Eine überholte Antwort wird sofort aufgehoben")
    func staleAnswerIsInvalidated() {
        let coordinator = makeCoordinator()
        coordinator.apply(.allowOnly(["a"]))
        coordinator.apply(.allowOnly(["b"]))

        let stale = FakeToken("alt")
        activator.requests[0].complete(.success(stale))
        #expect(stale.invalidated)
        #expect(coordinator.held == .none)

        let fresh = FakeToken("neu")
        activator.requests[1].complete(.success(fresh))
        #expect(fresh.invalidated == false)
        #expect(coordinator.held == .allowOnly(["b"]))
    }

    @Test("Scheitert das erste Verstecken, bleibt alles sichtbar")
    func firstFailureFailsOpen() {
        let coordinator = makeCoordinator()
        var events: [RestrictionCoordinator.Event] = []
        coordinator.onEvent = { events.append($0) }

        coordinator.apply(.allowOnly(["a"]))
        activator.requests[0].complete(.failure(FakeError()))

        #expect(coordinator.held == .none)
        #expect(coordinator.isApplying == false)
        #expect(events == [.failed(message: "abgelehnt", stillHolding: nil)])
    }

    @Test("Scheitert eine Aktualisierung, gilt die alte Einschränkung weiter")
    func updateFailureKeepsPrevious() {
        let coordinator = makeCoordinator()
        coordinator.apply(.allowOnly(["a"]))
        let first = FakeToken("erste")
        activator.requests[0].complete(.success(first))

        var events: [RestrictionCoordinator.Event] = []
        coordinator.onEvent = { events.append($0) }
        coordinator.apply(.allowOnly(["a", "b"]))
        activator.requests[1].complete(.failure(FakeError()))

        #expect(first.invalidated == false)
        #expect(coordinator.held == .allowOnly(["a"]))
        #expect(events == [.failed(message: "abgelehnt", stillHolding: .allowOnly(["a"]))])
    }

    @Test("Aufheben wirkt sofort")
    func releaseIsImmediate() {
        let coordinator = makeCoordinator()
        coordinator.apply(.allowOnly(["a"]))
        let token = FakeToken("t")
        activator.requests[0].complete(.success(token))

        coordinator.apply(.none)
        #expect(token.invalidated)
        #expect(coordinator.held == .none)
    }

    @Test("Ausklappen während einer laufenden Anfrage verwirft deren Antwort")
    func expandWhileApplyingDropsLateAnswer() {
        let coordinator = makeCoordinator()
        coordinator.apply(.allowOnly(["a"]))
        coordinator.apply(.none)

        let late = FakeToken("spät")
        activator.requests[0].complete(.success(late))
        #expect(late.invalidated)
        #expect(coordinator.held == .none)
    }

    @Test("Antwortet macOS nicht, wird aufgegeben und eine späte Antwort verworfen")
    func timeoutFailsOpen() {
        let coordinator = makeCoordinator()
        var events: [RestrictionCoordinator.Event] = []
        coordinator.onEvent = { events.append($0) }

        coordinator.apply(.allowOnly(["a"]))
        scheduler.fireAll()

        #expect(coordinator.isApplying == false)
        #expect(coordinator.held == .none)
        if case .failed(_, let stillHolding) = events.last {
            #expect(stillHolding == nil)
        } else {
            Issue.record("Kein Fehler gemeldet")
        }

        let late = FakeToken("spät")
        activator.requests[0].complete(.success(late))
        #expect(late.invalidated)
        #expect(coordinator.held == .none)
    }

    @Test("Ein Timeout nach Erfolg ändert nichts")
    func timeoutAfterSuccessIsIgnored() {
        let coordinator = makeCoordinator()
        coordinator.apply(.allowOnly(["a"]))
        let token = FakeToken("t")
        activator.requests[0].complete(.success(token))
        scheduler.fireAll()

        #expect(token.invalidated == false)
        #expect(coordinator.held == .allowOnly(["a"]))
    }

    @Test("Dieselbe Liste wird nicht erneut angefragt, außer erzwungen")
    func sameTargetIsNoOp() {
        let coordinator = makeCoordinator()
        coordinator.apply(.allowOnly(["a"]))
        activator.requests[0].complete(.success(FakeToken("t")))

        coordinator.apply(.allowOnly(["a"]))
        #expect(activator.requests.count == 1)

        coordinator.apply(.allowOnly(["a"]), force: true)
        #expect(activator.requests.count == 2)
    }
}
