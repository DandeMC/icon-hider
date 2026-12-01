import ApplicationServices
import Foundation
import IconHiderCore

/// Liest über die Bedienungshilfen, welche Apps Menüleisten-Icons haben, und
/// kann ein Icon „anklicken“. Wird nur für die Anzeige und die Schublade
/// gebraucht – das Verstecken selbst hängt nicht davon ab.
enum MenuBarInventory {
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Zeigt einmalig die Systemabfrage für die Bedienungshilfen.
    static func requestTrust() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func read(_ apps: [RunningAppInfo]) async -> InventorySnapshot {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: readAll(apps))
            }
        }
    }

    /// Öffnet das (erste) Menüleisten-Icon einer App, als hätte man es angeklickt.
    static func pressFirstItem(pid: pid_t) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: press(pid: pid))
            }
        }
    }

    // MARK: - Lesen

    enum ReadResult: Equatable, Sendable {
        case items(Int)
        case timedOut
        case unreadable
        case notTrusted
    }

    private enum ExtrasRead {
        case children([AXUIElement])
        case error(AXError)
    }

    private static func readAll(_ apps: [RunningAppInfo]) -> InventorySnapshot {
        let results = ResultBox(count: apps.count)
        // Jede App ist ein eigener IPC-Aufruf; parallel dauert das Ganze so lange
        // wie die langsamste App statt so lange wie alle zusammen.
        DispatchQueue.concurrentPerform(iterations: apps.count) { index in
            results.set(index, readItems(pid: apps[index].processIdentifier, timeout: 0.15))
        }
        // Wer zu langsam war, bekommt einen zweiten Versuch allein und mit mehr Zeit.
        for index in apps.indices where results.get(index) == .timedOut {
            results.set(index, readItems(pid: apps[index].processIdentifier, timeout: 0.6))
        }

        var snapshot = InventorySnapshot()
        for (index, app) in apps.enumerated() {
            switch results.get(index) {
            case .items(let count):
                if let identifier = app.bundleIdentifier {
                    snapshot.itemCounts[identifier, default: 0] += count
                } else if count > 0 {
                    snapshot.ownersWithoutBundleID.append(app.name)
                }
            case .timedOut, .unreadable:
                if let identifier = app.bundleIdentifier {
                    snapshot.unreadable.insert(identifier)
                }
            case .notTrusted:
                break
            }
        }
        return snapshot
    }

    private static func readItems(pid: pid_t, timeout: Float) -> ReadResult {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, timeout)
        switch extrasChildren(of: application) {
        case .children(let children):
            return .items(children.count)
        case .error(let error):
            switch error {
            case .noValue, .attributeUnsupported:
                return .items(0)
            case .cannotComplete:
                return .timedOut
            case .apiDisabled:
                return .notTrusted
            default:
                return answersAccessibility(application) ?? .unreadable
            }
        }
    }

    private static func extrasChildren(of application: AXUIElement) -> ExtrasRead {
        var barValue: CFTypeRef?
        let barError = AXUIElementCopyAttributeValue(application, "AXExtrasMenuBar" as CFString, &barValue)
        guard barError == .success else { return .error(barError) }
        guard let barValue, CFGetTypeID(barValue) == AXUIElementGetTypeID() else { return .children([]) }
        let bar = barValue as! AXUIElement
        var childrenValue: CFTypeRef?
        let childrenError = AXUIElementCopyAttributeValue(bar, "AXChildren" as CFString, &childrenValue)
        guard childrenError == .success else { return .error(childrenError) }
        return .children(childrenValue as? [AXUIElement] ?? [])
    }

    /// Unterscheidet „hat keine Icons“ von „verweigert Bedienungshilfen“:
    /// Jede normale App nennt wenigstens ihre Rolle.
    private static func answersAccessibility(_ application: AXUIElement) -> ReadResult? {
        var names: CFArray?
        let error = AXUIElementCopyAttributeNames(application, &names)
        if error == .cannotComplete { return .timedOut }
        guard error == .success, let list = names as? [String] else { return nil }
        return list.contains("AXRole") ? .items(0) : .unreadable
    }

    private static func press(pid: pid_t) -> Bool {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 1.0)
        guard case .children(let children) = extrasChildren(of: application),
              let first = children.first else { return false }
        let error = AXUIElementPerformAction(first, "AXPress" as CFString)
        // Ein geöffnetes Menü blockiert die Antwort; dann meldet macOS „cannotComplete“.
        return error == .success || error == .cannotComplete
    }
}

/// Sammelt die Ergebnisse der parallelen Lesevorgänge.
private final class ResultBox: @unchecked Sendable {
    private var values: [MenuBarInventory.ReadResult]
    private let lock = NSLock()

    init(count: Int) {
        values = Array(repeating: .unreadable, count: count)
    }

    func set(_ index: Int, _ value: MenuBarInventory.ReadResult) {
        lock.withLock { values[index] = value }
    }

    func get(_ index: Int) -> MenuBarInventory.ReadResult {
        lock.withLock { values[index] }
    }
}
