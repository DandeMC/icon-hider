import Foundation
@testable import IconHiderCore

let ownID = "io.github.dandemc.IconHider"

func app(_ identifier: String?,
         name: String? = nil,
         inApplications: Bool = true,
         apple: Bool = false,
         path: String? = nil) -> RunningAppInfo {
    RunningAppInfo(bundleIdentifier: identifier,
                   name: name ?? identifier ?? "Ohne ID",
                   processIdentifier: 100,
                   bundlePath: path ?? identifier.map { "/Applications/\($0).app" },
                   runsFromApplicationsFolder: inApplications,
                   isApple: apple)
}

@MainActor
final class FakeToken: RestrictionToken {
    let name: String
    private(set) var invalidated = false

    init(_ name: String) {
        self.name = name
    }

    func invalidate() {
        invalidated = true
    }
}

struct FakeError: LocalizedError {
    var errorDescription: String? { "abgelehnt" }
}

@MainActor
final class FakeActivator: RestrictionActivator {
    typealias Completion = @MainActor (Result<any RestrictionToken, any Error>) -> Void
    private(set) var requests: [(allowed: [String], complete: Completion)] = []

    func activate(allowed: [String], completion: @escaping Completion) {
        requests.append((allowed, completion))
    }
}

@MainActor
final class ManualScheduler {
    private var actions: [@MainActor @Sendable () -> Void] = []

    func schedule(_ delay: TimeInterval, _ action: @escaping @MainActor @Sendable () -> Void) {
        actions.append(action)
    }

    func fireAll() {
        let due = actions
        actions = []
        due.forEach { $0() }
    }
}
