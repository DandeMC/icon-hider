import AppKit
import IconHiderCore
import SwiftUI

// MARK: - Maße

enum SettingsLayout {
    static let width: CGFloat = 700
    static let minimumWidth: CGFloat = 640
    static let padding: CGFloat = 18
    static let spacing: CGFloat = 14
    /// So viel Platz bekommt die App-Liste beim Öffnen höchstens; der Rest scrollt.
    static let appsArea: CGFloat = 420
    /// Mindestens so viel App-Liste bleibt sichtbar, wenn das Fenster wächst.
    static let minimumAppsArea: CGFloat = 140
    /// Abstand zum oberen und unteren Bildschirmrand.
    static let screenMargin: CGFloat = 40
}

// MARK: - Modell

@MainActor
@Observable
final class SettingsModel {
    var rows: [AppRow] = []
    var ownersWithoutBundleID: [String] = []
    var accessibilityTrusted = false
    var engineAvailable = false
    var engineDetail = ""
    var runsFromApplications = false
    var bundlePath = Bundle.main.bundlePath
    var conflicts: [String] = []
    var launchAtLogin = false
    var collapseAtLaunch = false
    var modeText = ""
    var isReadingInventory = false
    var message: String?
    var copied = false
    var arrowStyle: ArrowStyle = .standard
    var clockOpensNotificationCenter = true
    var overflowOpening: OverflowOpening = .standard
    var autoHideDelay: AutoHideDelay = .off
    var askForNewApps = true
    var presenting = false
    var presentWhenMirroring = true
    var situation: DisplaySituation = .desk
    var hiddenOnTheGoCount = 0
    var iconSpacing: IconSpacing = .standard
    var hotKeys: [HotKeyAction: KeyCombo] = [:]
    var hotKeyErrors: [HotKeyAction: String] = [:]
    var recording: HotKeyAction?

    @ObservationIgnored weak var controller: BarController?
    @ObservationIgnored private var iconCache: [String: NSImage] = [:]
    @ObservationIgnored private var recordMonitor: Any?

    // Gemessene Höhen, damit das Fenster sich dem Inhalt anpassen kann.
    @ObservationIgnored private(set) var generalHeight: CGFloat = 0
    @ObservationIgnored private(set) var contentHeight: CGFloat = 0
    @ObservationIgnored private(set) var footerHeight: CGFloat = 0
    @ObservationIgnored var onLayoutChange: (() -> Void)?

    init(controller: BarController) {
        self.controller = controller
    }

    var recentEvents: [String] {
        Array(EventLog.shared.lines.suffix(12))
    }

    var toggleShortcutText: String {
        hotKeys[.toggle]?.displayString ?? "kein Kurzbefehl"
    }

    func layoutChanged(general: CGFloat? = nil, content: CGFloat? = nil, footer: CGFloat? = nil) {
        if let general { generalHeight = general }
        if let content { contentHeight = content }
        if let footer { footerHeight = footer }
        onLayoutChange?()
    }

    func refresh(readInventory: Bool = true) {
        refreshState()
        guard let controller else { return }
        // Wurden die Bedienungshilfen gerade freigegeben, beginnt der Uhr-Klick sofort.
        controller.updateClockMonitor()
        rows = controller.currentRows()
        ownersWithoutBundleID = controller.lastInventory?.ownersWithoutBundleID ?? []
        guard readInventory, accessibilityTrusted, !isReadingInventory else { return }
        isReadingInventory = true
        Task {
            await controller.refreshInventory()
            self.isReadingInventory = false
            self.rows = controller.currentRows()
            self.ownersWithoutBundleID = controller.lastInventory?.ownersWithoutBundleID ?? []
        }
    }

    func refreshState() {
        guard let controller else { return }
        accessibilityTrusted = MenuBarInventory.isTrusted
        engineAvailable = AssessmentActivator.isAvailable
        engineDetail = engineAvailable
            ? "Bereit (Prüfungsmodus von macOS 27, private Schnittstelle)."
            : (AssessmentActivator.unavailableReason ?? "Nicht verfügbar.")
        runsFromApplications = controller.runsFromApplicationsFolder
        conflicts = ConflictDetector.conflicts(in: controller.apps.snapshot())
        launchAtLogin = LaunchAtLogin.isEnabled
        collapseAtLaunch = controller.store.collapseAtLaunch
        arrowStyle = controller.arrowStyle
        clockOpensNotificationCenter = controller.clockOpensNotificationCenter
        overflowOpening = controller.overflowOpening
        autoHideDelay = controller.store.autoHideDelay
        askForNewApps = controller.store.askForNewApps
        presenting = controller.presenting
        presentWhenMirroring = controller.store.presentWhenMirroring
        situation = controller.situation
        hiddenOnTheGoCount = controller.store.hiddenOnTheGo.count
        iconSpacing = controller.store.iconSpacing
        hotKeys = controller.store.hotKeys
        let hiddenCount = controller.lastPlan.appsToHide.count
        if controller.presenting {
            modeText = "Präsentationsmodus, \(hiddenCount) App(s) versteckt"
        } else {
            modeText = controller.mode == .collapsed ? "eingeklappt, \(hiddenCount) App(s) versteckt" : "ausgeklappt"
        }
    }

    func setPlacement(_ placement: Placement, for identifier: String) {
        controller?.setPlacement(placement, for: identifier)
        reloadRows()
    }

    func setHiddenOnTheGo(_ hidden: Bool, for identifier: String) {
        controller?.setHiddenOnTheGo(hidden, for: identifier)
        hiddenOnTheGoCount = controller?.store.hiddenOnTheGo.count ?? 0
        reloadRows()
    }

    private func reloadRows() {
        if let controller {
            rows = controller.currentRows()
        }
    }

    func requestAccessibility() {
        MenuBarInventory.requestTrust()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        message = "Erlaube „Icon Hider“ unter Systemeinstellungen › Datenschutz & Sicherheit › Bedienungshilfen und klicke danach auf „Aktualisieren“."
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            message = nil
        } catch {
            message = "Autostart ließ sich nicht ändern: \(error.localizedDescription)"
        }
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    func setClockOpensNotificationCenter(_ enabled: Bool) {
        controller?.setClockOpensNotificationCenter(enabled)
        clockOpensNotificationCenter = enabled
    }

    func setOverflowOpening(_ value: OverflowOpening) {
        controller?.setOverflowOpening(value)
        overflowOpening = value
    }

    func setAutoHideDelay(_ delay: AutoHideDelay) {
        controller?.setAutoHideDelay(delay)
        autoHideDelay = delay
    }

    func setAskForNewApps(_ enabled: Bool) {
        controller?.setAskForNewApps(enabled)
        askForNewApps = enabled
    }

    func togglePresentation() {
        controller?.togglePresentation()
        refreshState()
    }

    func setPresentWhenMirroring(_ enabled: Bool) {
        controller?.setPresentWhenMirroring(enabled)
        refreshState()
    }

    func setIconSpacing(_ spacing: IconSpacing) {
        guard spacing != iconSpacing else { return }
        controller?.setIconSpacing(spacing)
        iconSpacing = spacing
        message = "Icon-Abstand „\(spacing.title)“ gespeichert. Jede App übernimmt ihn bei ihrem nächsten Start – für alle auf einmal: einmal ab- und wieder anmelden."
    }

    func setArrowStyle(_ style: ArrowStyle) {
        controller?.setArrowStyle(style)
        arrowStyle = style
    }

    func setCollapseAtLaunch(_ enabled: Bool) {
        controller?.store.collapseAtLaunch = enabled
        collapseAtLaunch = enabled
    }

    // MARK: Kurzbefehle aufnehmen

    func startRecording(_ action: HotKeyAction) {
        finishRecording()
        recording = action
        hotKeyErrors[action] = nil
        controller?.suspendHotKeys()
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                self?.record(event)
            }
            return nil
        }
    }

    private func record(_ event: NSEvent) {
        guard let action = recording else { return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let hasModifier = !flags.isDisjoint(with: [.command, .option, .control, .shift])
        if event.keyCode == 53, !hasModifier {   // Esc ohne Modifikator: abbrechen
            finishRecording()
            return
        }
        let combo = KeyCombo(keyCode: UInt32(event.keyCode),
                             modifiers: KeyNames.carbonModifiers(flags),
                             keyName: KeyNames.name(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers))
        hotKeyErrors[action] = controller?.setHotKey(combo, for: action)
        finishRecording()
    }

    func finishRecording() {
        if let recordMonitor {
            NSEvent.removeMonitor(recordMonitor)
        }
        recordMonitor = nil
        if recording != nil {
            recording = nil
            controller?.resumeHotKeys()
        }
        hotKeys = controller?.store.hotKeys ?? hotKeys
    }

    func turnOffHotKey(_ action: HotKeyAction) {
        hotKeyErrors[action] = controller?.setHotKey(nil, for: action)
        hotKeys = controller?.store.hotKeys ?? hotKeys
    }

    func resetHotKey(_ action: HotKeyAction) {
        controller?.resetHotKey(action)
        hotKeyErrors[action] = nil
        hotKeys = controller?.store.hotKeys ?? hotKeys
    }

    // MARK: Sonstiges

    func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func copyDiagnostics() {
        guard let controller else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(controller.diagnosticReport(), forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            self.copied = false
        }
    }

    func icon(for identifier: String) -> NSImage {
        if let cached = iconCache[identifier] {
            return cached
        }
        let image: NSImage
        if let running = controller?.apps.icon(for: identifier) {
            image = running
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        }
        iconCache[identifier] = image
        return image
    }
}

// MARK: - Fenster

/// Das Fenster stellt sich beim Öffnen so hoch, dass alle Einstellungen und ein
/// Stück der App-Liste zu sehen sind (höchstens so hoch wie der Bildschirm).
/// Wächst der Einstellungsteil später, wächst das Fenster mit.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    let model: SettingsModel
    private var window: NSWindow?
    private var needsInitialFit = true
    private var fitScheduled = false

    init(controller: BarController) {
        model = SettingsModel(controller: controller)
        super.init()
        model.onLayoutChange = { [weak self] in
            self?.scheduleFit()
        }
    }

    func show() {
        let isNew = window == nil
        if isNew {
            let hosting = NSHostingController(rootView: SettingsView(model: model))
            // Die Größe bestimmt fitWindow(), nicht SwiftUI.
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "Icon Hider"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: SettingsLayout.width, height: 700))
            window.contentMinSize = NSSize(width: SettingsLayout.minimumWidth, height: 360)
            window.isReleasedWhenClosed = false
            window.delegate = self
            self.window = window
        }
        needsInitialFit = true
        model.refresh()
        window?.layoutIfNeeded()
        fitWindow()
        if isNew {
            window?.center()
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Eine laufende Aufnahme endet, wenn das Fenster nicht mehr vorn ist.
    func windowDidResignKey(_ notification: Notification) {
        model.finishRecording()
    }

    private func scheduleFit() {
        guard !fitScheduled else { return }
        fitScheduled = true
        Task { @MainActor [weak self] in
            self?.fitScheduled = false
            self?.fitWindow()
        }
    }

    private func fitWindow() {
        guard let window,
              model.generalHeight > 0, model.contentHeight > 0, model.footerHeight > 0 else { return }
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let titleBar = window.frame.height - window.contentLayoutRect.height
        let available = visible.height - SettingsLayout.screenMargin - titleBar
        let generalBottom = SettingsLayout.padding + model.generalHeight + SettingsLayout.spacing
        let wanted = min(model.contentHeight, generalBottom + SettingsLayout.appsArea) + model.footerHeight + 1
        let minimum = min(model.contentHeight, generalBottom + SettingsLayout.minimumAppsArea) + model.footerHeight + 1
        let current = window.contentLayoutRect.height

        var target = needsInitialFit ? wanted : max(current, minimum)
        target = min(target, available)
        if needsInitialFit {
            EventLog.shared.add("Einstellungen: Inhalt \(Int(model.contentHeight)) pt, davon Einstellungen \(Int(model.generalHeight)) pt; Fenster \(Int(target)) pt hoch (Platz: \(Int(available)) pt)")
        }
        needsInitialFit = false
        window.contentMinSize = NSSize(width: SettingsLayout.minimumWidth, height: min(minimum, available))
        guard abs(target - current) > 0.5 else { return }

        var frame = window.frame
        let newHeight = target + titleBar
        frame.origin.y += frame.height - newHeight   // die obere Kante bleibt stehen
        frame.size.height = newHeight
        if frame.minY < visible.minY { frame.origin.y = visible.minY }
        if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
        window.setFrame(frame, display: true, animate: window.isVisible)
    }
}

// MARK: - Ansichten

struct SettingsView: View {
    let model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: SettingsLayout.spacing) {
                    VStack(alignment: .leading, spacing: SettingsLayout.spacing) {
                        StatusBox(model: model)
                        AppearanceBox(model: model)
                        BehaviourBox(model: model)
                        SituationBox(model: model)
                        ShortcutBox(model: model)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        model.layoutChanged(general: height)
                    }
                    AppsBox(model: model)
                    EventsBox(model: model)
                }
                .padding(SettingsLayout.padding)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    model.layoutChanged(content: height)
                }
            }
            Divider()
            FooterBar(model: model)
                .padding(.horizontal, SettingsLayout.padding)
                .padding(.vertical, 10)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    model.layoutChanged(footer: height)
                }
        }
        .frame(minWidth: SettingsLayout.minimumWidth)
    }
}

/// Ein Kasten mit Überschrift; alle Einstellungsbereiche sehen gleich aus.
private struct Section<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 11) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        } label: {
            Text(title).font(.headline)
        }
    }
}

/// Eine Zeile mit Bezeichnung links und Bedienelement rechts, darunter eine Erklärung.
private struct OptionRow<Control: View>: View {
    let title: String
    var caption: String?
    var warning: String?
    @ViewBuilder let control: Control

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center) {
                Text(title).fontWeight(.medium)
                Spacer(minLength: 12)
                control
            }
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let warning {
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct StatusLine: View {
    let ok: Bool
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct StatusBox: View {
    let model: SettingsModel

    var body: some View {
        Section(title: "Status") {
            StatusLine(ok: model.engineAvailable, title: "Verstecken", detail: model.engineDetail)
            StatusLine(ok: model.runsFromApplications,
                       title: "Speicherort",
                       detail: model.runsFromApplications
                           ? "Läuft aus /Applications."
                           : "Läuft aus \(model.bundlePath). Bitte nach /Applications kopieren, sonst versteckt macOS auch den Knopf von Icon Hider.")
            HStack(alignment: .center) {
                StatusLine(ok: model.accessibilityTrusted,
                           title: "Bedienungshilfen",
                           detail: model.accessibilityTrusted
                               ? "Freigegeben: Icon-Erkennung, Schublade, Suche, Uhr-Klick und Doppelpfeil funktionieren."
                               : "Nicht freigegeben. Verstecken klappt trotzdem; für Icon-Erkennung, Schublade, Suche, Uhr-Klick und Doppelpfeil bitte freigeben.")
                Spacer()
                if !model.accessibilityTrusted {
                    Button("Freigeben …") { model.requestAccessibility() }
                }
            }
            if !model.conflicts.isEmpty {
                StatusLine(ok: false,
                           title: "Anderes Menüleisten-Tool aktiv",
                           detail: "\(model.conflicts.joined(separator: ", ")) läuft ebenfalls. Bitte beenden, sonst stören sich beide Apps.")
            }
            Text("Zustand: \(model.modeText). Umschalten mit Klick auf den Pfeil oder \(model.toggleShortcutText); Rechtsklick öffnet die Schublade.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AppearanceBox: View {
    let model: SettingsModel

    var body: some View {
        Section(title: "Darstellung") {
            ArrowStylePicker(model: model)
            Divider()
            OptionRow(title: "Abstand zwischen den Icons",
                      caption: "Enger heißt: Mehr Icons passen neben die Notch („Eng“ spart rund 8 pt pro Icon). Ändert eine versteckte Systemeinstellung, die jede App bei ihrem nächsten Start übernimmt – für alle auf einmal: ab- und wieder anmelden. „Standard“ stellt den macOS-Wert wieder her.") {
                Picker("", selection: Binding(
                    get: { model.iconSpacing },
                    set: { model.setIconSpacing($0) })) {
                    ForEach(IconSpacing.allCases, id: \.self) { spacing in
                        Text(spacing.title).tag(spacing)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
            }
        }
    }
}

private struct BehaviourBox: View {
    let model: SettingsModel

    var body: some View {
        Section(title: "Verhalten") {
            OptionRow(title: "Automatisch wieder verstecken",
                      caption: "Nach dem Zeigen verschwinden die Icons nach dieser Zeit von selbst – außer die Maus ist in der Menüleiste oder ein Menü ist offen.") {
                Picker("", selection: Binding(
                    get: { model.autoHideDelay },
                    set: { model.setAutoHideDelay($0) })) {
                    ForEach(AutoHideDelay.allCases, id: \.self) { delay in
                        Text(delay.title).tag(delay)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 330)
            }
            OptionRow(title: "Doppelpfeil von macOS (»)",
                      caption: "Passen nicht alle Icons neben die Notch, zeigt macOS einen Doppelpfeil mit den übrigen Icons. „Automatisch mit öffnen“: Icon Hider öffnet ihn beim Zeigen gleich mit und schließt ihn beim Verstecken.",
                      warning: model.overflowOpening == .automatic && !model.accessibilityTrusted ? "Braucht die Bedienungshilfen." : nil) {
                Picker("", selection: Binding(
                    get: { model.overflowOpening },
                    set: { model.setOverflowOpening($0) })) {
                    ForEach(OverflowOpening.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 330)
            }
            OptionRow(title: "Klick auf die Uhr öffnet die Mitteilungszentrale",
                      caption: "Solange etwas versteckt ist, ignoriert macOS Klicks auf Datum und Uhrzeit. Icon Hider spielt den Klick nach; die versteckten Icons blitzen dabei kurz auf (nicht im Präsentationsmodus).",
                      warning: model.clockOpensNotificationCenter && !model.accessibilityTrusted ? "Braucht die Bedienungshilfen." : nil) {
                Toggle("", isOn: Binding(
                    get: { model.clockOpensNotificationCenter },
                    set: { model.setClockOpensNotificationCenter($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            OptionRow(title: "Bei neuen Apps nachfragen",
                      caption: "Taucht eine neue App in der Menüleiste auf, fragt Icon Hider einmal: sichtbar lassen oder verstecken?",
                      warning: model.askForNewApps && !model.accessibilityTrusted ? "Braucht die Bedienungshilfen." : nil) {
                Toggle("", isOn: Binding(
                    get: { model.askForNewApps },
                    set: { model.setAskForNewApps($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            OptionRow(title: "Nach dem Start automatisch verstecken") {
                Toggle("", isOn: Binding(
                    get: { model.collapseAtLaunch },
                    set: { model.setCollapseAtLaunch($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            OptionRow(title: "Beim Anmelden starten") {
                Toggle("", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
        }
    }
}

private struct SituationBox: View {
    let model: SettingsModel

    var body: some View {
        Section(title: "Präsentation und unterwegs") {
            OptionRow(title: "Präsentationsmodus",
                      caption: "Versteckt alle Icons fremder Apps, egal wie sie eingestellt sind; Apples eigene (WLAN, Akku, Uhr …) bleiben. Ein Klick auf den Pfeil beendet ihn.") {
                Button(model.presenting ? "Beenden" : "Jetzt starten") { model.togglePresentation() }
            }
            OptionRow(title: "Automatisch, wenn der Bildschirm gespiegelt wird",
                      caption: "Zum Beispiel auf einen Beamer. Endet das Spiegeln, endet auch der Präsentationsmodus.") {
                Toggle("", isOn: Binding(
                    get: { model.presentWhenMirroring },
                    set: { model.setPresentWhenMirroring($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            Divider()
            OptionRow(title: "Unterwegs",
                      caption: "Gerade: \(model.situation.title). Ohne externen Bildschirm werden zusätzlich die Apps versteckt, die du unten mit „Unterwegs verstecken“ markierst (bisher \(model.hiddenOnTheGoCount)).") {
                Image(systemName: model.situation == .onTheGo ? "laptopcomputer" : "display")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ShortcutBox: View {
    let model: SettingsModel

    var body: some View {
        Section(title: "Kurzbefehle") {
            ForEach(HotKeyAction.allCases, id: \.self) { action in
                ShortcutRow(action: action, model: model)
            }
            Text("Zum Ändern auf die Kombination klicken und die neuen Tasten drücken (mit ⌘, ⌥ oder ⌃). Esc bricht ab.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ShortcutRow: View {
    let action: HotKeyAction
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(action.title)
                Spacer()
                Button {
                    model.recording == action ? model.finishRecording() : model.startRecording(action)
                } label: {
                    Text(model.recording == action ? "Tasten drücken …" : (model.hotKeys[action]?.displayString ?? "Aus"))
                        .frame(minWidth: 130)
                }
                Button("Aus") { model.turnOffHotKey(action) }
                    .disabled(model.hotKeys[action] == nil)
                Button("Standard") { model.resetHotKey(action) }
                    .disabled(model.hotKeys[action] == action.defaultCombo)
            }
            if let error = model.hotKeyErrors[action] {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }
}

/// Kacheln mit beiden Zuständen jedes Pfeils; ein Klick ändert das Symbol sofort.
private struct ArrowStylePicker: View {
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Symbol in der Menüleiste").fontWeight(.medium)
            HStack(spacing: 10) {
                ForEach(ArrowStyle.allCases) { style in
                    let selected = model.arrowStyle == style
                    Button {
                        model.setArrowStyle(style)
                    } label: {
                        VStack(spacing: 5) {
                            HStack(spacing: 8) {
                                arrow(style, collapsed: true)
                                arrow(style, collapsed: false)
                            }
                            .frame(height: 20)
                            Text(style.title).font(.caption)
                        }
                        .padding(.vertical, 7)
                        .padding(.horizontal, 10)
                        .frame(minWidth: 96)
                        .background(RoundedRectangle(cornerRadius: 8)
                            .fill(selected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1.5))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Links: Icons versteckt. Rechts: Icons sichtbar. Im Präsentationsmodus kommt ein Punkt dazu.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func arrow(_ style: ArrowStyle, collapsed: Bool) -> some View {
        Image(nsImage: style.image(collapsed: collapsed))
            .renderingMode(.template)
            .foregroundStyle(.primary)
    }
}

private struct AppsBox: View {
    let model: SettingsModel

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.accessibilityTrusted
                     ? "Apps mit Menüleisten-Icon. Wo das Icon in der Leiste steht, spielt keine Rolle. „Immer versteckt“ bleibt auch beim Zeigen weg und ist über Schublade und Suche erreichbar."
                     : "Ohne Bedienungshilfen weiß Icon Hider nicht, welche Apps ein Icon haben. Darum stehen hier alle laufenden Apps.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if model.rows.isEmpty {
                    Text("Keine Apps gefunden.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                            AppRowView(row: row, model: model)
                                .padding(.horizontal, 8)
                                .background(index.isMultiple(of: 2) ? Color.clear : Color.secondary.opacity(0.07))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.2)))
                }
                if !model.ownersWithoutBundleID.isEmpty {
                    Label("Nicht steuerbar (ohne Bundle-ID, macOS versteckt sie beim Einklappen immer): \(model.ownersWithoutBundleID.joined(separator: ", "))",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
            .padding(6)
        } label: {
            Text("Apps in der Menüleiste").font(.headline)
        }
    }
}

private struct AppRowView: View {
    let row: AppRow
    let model: SettingsModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: model.icon(for: row.bundleIdentifier))
                .resizable()
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(row.name).fontWeight(.medium)
                    if !row.isRunning {
                        Text("läuft nicht").font(.caption).foregroundStyle(.secondary)
                    }
                    if let count = row.menuBarItemCount, count > 1 {
                        Text("\(count) Icons").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(row.bundleIdentifier).font(.caption).foregroundStyle(.secondary)
                ForEach(row.issues, id: \.self) { issue in
                    IssueView(issue: issue, model: model)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Picker("", selection: Binding(
                    get: { row.placement },
                    set: { model.setPlacement($0, for: row.bundleIdentifier) })) {
                    ForEach(Placement.allCases, id: \.self) { placement in
                        Text(placement.title).tag(placement)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 300)
                if row.placement == .visible {
                    Toggle("Unterwegs verstecken", isOn: Binding(
                        get: { row.hiddenOnTheGo },
                        set: { model.setHiddenOnTheGo($0, for: row.bundleIdentifier) }))
                        .toggleStyle(.checkbox)
                        .font(.caption)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

private struct IssueView: View {
    let issue: AppIssue
    let model: SettingsModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.message)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                if case .outsideApplicationsFolder(let path) = issue {
                    Button("Im Finder zeigen") { model.revealInFinder(path) }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
    }
}

private struct EventsBox: View {
    let model: SettingsModel

    var body: some View {
        DisclosureGroup("Letzte Ereignisse") {
            Text(model.recentEvents.joined(separator: "\n"))
                .font(.system(.caption, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(.top, 4)
        }
    }
}

private struct FooterBar: View {
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = model.message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.blue)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if model.isReadingInventory {
                    ProgressView().controlSize(.small)
                    Text("Lese Menüleiste …").font(.callout)
                }
                Spacer()
                Button("Aktualisieren") { model.refresh() }
                Button(model.copied ? "Kopiert ✓" : "Diagnose kopieren") { model.copyDiagnostics() }
            }
        }
    }
}
