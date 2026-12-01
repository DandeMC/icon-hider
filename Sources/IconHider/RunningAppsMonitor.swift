import AppKit
import IconHiderCore

/// Liefert die laufenden Apps und meldet Starts und Beenden. Die KVO auf
/// `runningApplications` erfasst auch Hintergrund-Apps ohne Dock-Icon – also
/// genau die typischen Menüleisten-Apps, für die NSWorkspace keine
/// Start-Benachrichtigung schickt.
@MainActor
final class RunningAppsMonitor {
    var onChange: (() -> Void)?

    private var observation: NSKeyValueObservation?
    private let applicationFolders: [String]

    init() {
        applicationFolders = FileManager.default
            .urls(for: .applicationDirectory, in: .localDomainMask)
            .map(\.path)
        observation = NSWorkspace.shared.observe(\.runningApplications, options: []) { @Sendable [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.onChange?()
            }
        }
    }

    func snapshot() -> [RunningAppInfo] {
        NSWorkspace.shared.runningApplications.compactMap { running -> RunningAppInfo? in
            guard !running.isTerminated else { return nil }
            let path = running.bundleURL?.path
            if let path, path.hasSuffix(".xpc") || path.hasSuffix(".appex") { return nil }
            let fallbackName = path.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
            let name = running.localizedName ?? running.bundleIdentifier ?? fallbackName ?? "PID \(running.processIdentifier)"
            return RunningAppInfo(
                bundleIdentifier: running.bundleIdentifier,
                name: name,
                processIdentifier: running.processIdentifier,
                bundlePath: path,
                runsFromApplicationsFolder: path.map { ApplicationsFolder.contains($0, folders: applicationFolders) } ?? false,
                isApple: ApplicationsFolder.isAppleSystem(bundlePath: path, bundleIdentifier: running.bundleIdentifier))
        }
    }

    func processIdentifier(for bundleIdentifier: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .first { !$0.isTerminated }?
            .processIdentifier
    }

    func icon(for bundleIdentifier: String) -> NSImage? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first?.icon
    }
}
