import AppKit
import IconHiderCore
import SwiftUI

// MARK: - Bildschirme: unterwegs oder am Schreibtisch, gespiegelt oder nicht

@MainActor
final class DisplayMonitor {
    var onChange: (() -> Void)?
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onChange?()
                }
            }
    }

    /// Alle angeschlossenen Bildschirme, auch gespiegelte (NSScreen zeigt die nicht einzeln).
    private static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return [] }
        return Array(displays.prefix(Int(count)))
    }

    var situation: DisplaySituation {
        DisplaySituation.current(builtInFlags: Self.onlineDisplays().map { CGDisplayIsBuiltin($0) != 0 })
    }

    var isMirroring: Bool {
        Self.onlineDisplays().contains { CGDisplayIsInMirrorSet($0) != 0 }
    }
}

// MARK: - Offene Menüs und Popover (für „Automatisch wieder verstecken“)

enum OpenMenus {
    /// Ein Menü liegt auf Ebene 101, das Popover einer Menüleisten-App auf Ebene 25.
    /// Normalerweise ist auf beiden Ebenen nichts zu sehen (gemessen auf 27.2.1).
    static func anyOpen() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return false }
        return windows.contains { window in
            guard let layer = window[kCGWindowLayer as String] as? Int else { return false }
            return layer == 101 || layer == 25
        }
    }
}

// MARK: - Icon-Abstand

/// Schreibt die zwei versteckten Systemeinstellungen für den Abstand der
/// Menüleisten-Icons. Gemessen auf macOS 27.2.1: Jede App übernimmt sie bei ihrem
/// nächsten Start (Icon Hiders eigenes Icon: 32 → 24 pt mit „Eng“). Ein Neustart
/// der Menüleiste (MenuBarAgent) allein ändert nichts. Für alle Apps auf einmal:
/// ab- und wieder anmelden.
enum IconSpacingApplier {
    private static let spacingKey = "NSStatusItemSpacing"
    private static let paddingKey = "NSStatusItemSelectionPadding"

    static func systemValue() -> IconSpacing? {
        IconSpacing.matching(spacing: read(spacingKey), padding: read(paddingKey))
    }

    @MainActor
    static func apply(_ spacing: IconSpacing) {
        let values = spacing.values
        write(spacingKey, values?.spacing)
        write(paddingKey, values?.padding)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }

    private static func read(_ key: String) -> Int? {
        CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication,
                               kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) as? Int
    }

    private static func write(_ key: String, _ value: Int?) {
        CFPreferencesSetValue(key as CFString, value.map { NSNumber(value: $0) }, kCFPreferencesAnyApplication,
                              kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
}

// MARK: - Neue App in der Menüleiste: einmal nachfragen

@MainActor
final class NewAppPrompter {
    struct Pending: Equatable {
        let bundleIdentifier: String
        let name: String
    }

    var onAnswer: ((String, Placement) -> Void)?
    var canShow: () -> Bool = { true }
    var icon: (String) -> NSImage? = { _ in nil }
    weak var anchor: NSView?

    private var queue: [Pending] = []
    private var popover: NSPopover?
    private var closeObserver: NSObjectProtocol?

    func enqueue(_ item: Pending) {
        guard !queue.contains(item) else { return }
        queue.append(item)
        showNextIfIdle()
    }

    func showNextIfIdle() {
        guard popover == nil, canShow(), let anchor, anchor.window != nil, !queue.isEmpty else { return }
        let item = queue.removeFirst()
        let view = NewAppPromptView(name: item.name,
                                    icon: icon(item.bundleIdentifier) ?? NSImage()) { [weak self] placement in
            self?.answer(item, placement)
        }
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.preferredContentSize]
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = hosting
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSPopover.didCloseNotification, object: popover, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.popoverClosed()
                }
            }
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        self.popover = popover
    }

    private func answer(_ item: Pending, _ placement: Placement) {
        onAnswer?(item.bundleIdentifier, placement)
        popover?.performClose(nil)
    }

    private func popoverClosed() {
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
        }
        closeObserver = nil
        popover = nil
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.showNextIfIdle()
        }
    }
}

private struct NewAppPromptView: View {
    let name: String
    let icon: NSImage
    let answer: @MainActor (Placement) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(nsImage: icon).resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Neu in der Menüleiste").font(.caption).foregroundStyle(.secondary)
                    Text(name).font(.headline)
                }
            }
            Text("Wie soll Icon Hider das Icon behandeln? Ändern kannst du das jederzeit in den Einstellungen.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Sichtbar lassen") { answer(.visible) }
                Button("Verstecken") { answer(.hidden) }
                    .keyboardShortcut(.defaultAction)
                Button("Immer verstecken") { answer(.alwaysHidden) }
            }
        }
        .padding(14)
        .frame(width: 380)
    }
}

// MARK: - Suchfeld (Schublade per Tastatur)

/// Ein Fenster, das Tastatureingaben annimmt, ohne die App nach vorn zu holen.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
@Observable
final class SearchModel {
    var all: [DrawerEntry] = []
    var query = ""
    var selection = 0
    var focusRequest = 0
    @ObservationIgnored var icon: (String) -> NSImage? = { _ in nil }

    var results: [DrawerEntry] {
        Array(SearchRanking.rank(all, query: query, name: \.name).prefix(12))
    }

    func move(_ delta: Int) {
        let count = results.count
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }

    var selected: DrawerEntry? {
        let list = results
        return list.indices.contains(selection) ? list[selection] : nil
    }
}

@MainActor
final class SearchPanelController: NSObject, NSWindowDelegate {
    var entries: () -> [DrawerEntry] = { [] }
    var onOpen: ((DrawerEntry) -> Void)?

    let model = SearchModel()
    private var panel: KeyablePanel?
    private var keyMonitor: Any?

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() {
        isVisible ? close() : show()
    }

    func show() {
        model.all = entries()
        model.query = ""
        model.selection = 0
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: visible.midX - panel.frame.width / 2, y: visible.maxY - 120))
        }
        panel.makeKeyAndOrderFront(nil)
        model.focusRequest += 1
        installKeyMonitor()
    }

    func close() {
        removeKeyMonitor()
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func openSelected() {
        guard let entry = model.selected else { return }
        close()
        onOpen?(entry)
    }

    private func makePanel() -> KeyablePanel {
        let panel = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 300),
                                 styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                                 backing: .buffered, defer: true)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        let view = SearchView(model: model) { [weak self] entry in
            self?.close()
            self?.onOpen?(entry)
        }
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentViewController = hosting
        return panel
    }

    /// Pfeiltasten, Return und Esc fängt das Fenster ab; alles andere landet im Suchfeld.
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let handled: Bool = MainActor.assumeIsolated {
                guard let self, self.panel?.isKeyWindow == true else { return false }
                switch keyCode {
                case 125: self.model.move(1); return true
                case 126: self.model.move(-1); return true
                case 53: self.close(); return true
                case 36, 76: self.openSelected(); return true
                default: return false
                }
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }
}

private struct SearchView: View {
    @Bindable var model: SearchModel
    let open: @MainActor (DrawerEntry) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(.secondary)
                TextField("App in der Menüleiste suchen …", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
            }
            .padding(14)
            Divider()
            let results = model.results
            if results.isEmpty {
                Text(model.all.isEmpty ? "Nichts versteckt – und ohne Bedienungshilfen kennt Icon Hider keine Icons." : "Nichts gefunden.")
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, entry in
                        SearchRow(entry: entry, icon: model.icon(entry.bundleIdentifier), selected: index == model.selection)
                            .contentShape(Rectangle())
                            .onTapGesture { open(entry) }
                    }
                }
                .padding(6)
            }
            Text("↑↓ auswählen · ↩ öffnen · esc schließen")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 8)
        }
        .frame(width: 520)
        .onChange(of: model.query) { model.selection = 0 }
        .onChange(of: model.focusRequest) { focused = true }
        .onAppear { focused = true }
    }
}

private struct SearchRow: View {
    let entry: DrawerEntry
    let icon: NSImage?
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: icon ?? NSImage()).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).fontWeight(.medium)
                Text(entry.liftsEverything && entry.isHiddenNow
                     ? "\(entry.reason.title) · zeigt kurz alle Icons"
                     : entry.reason.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.22) : Color.clear))
    }
}
