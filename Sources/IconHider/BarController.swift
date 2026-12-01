import AppKit
import IconHiderCore

/// Verbindet Knopf, Schublade, Suche, Einstellungen und macOS. Entscheidet selbst
/// nichts: Was versteckt wird, berechnet `VisibilityPolicy`; wie es durchgesetzt
/// wird, regelt `RestrictionCoordinator`. Positionen in der Leiste spielen keine Rolle.
@MainActor
final class BarController: NSObject {
    enum CollapseReason { case user, launch, autoHide }
    enum PresentationCause { case manual, mirroring }

    let store = SectionStore()
    let apps = RunningAppsMonitor()
    let displays = DisplayMonitor()
    let ownBundleIdentifier = Bundle.main.bundleIdentifier ?? "io.github.dandemc.IconHider"
    let runsFromApplicationsFolder: Bool

    private(set) var mode: BarMode = .expanded
    /// Was die Schublade gerade kurz zeigt.
    private(set) var peek: PeekSession?
    private(set) var presenting = false
    private var presentationCause: PresentationCause?
    private(set) var situation: DisplaySituation = .desk
    private(set) var lastPlan = HidePlan(restriction: .none, appsToHide: [])
    private(set) var lastInventory: InventorySnapshot?
    private(set) var hotKeyProblems: Set<HotKeyAction> = []

    private let log = EventLog.shared
    private let statusItem: NSStatusItem
    private let activator: AssessmentActivator
    private let coordinator: RestrictionCoordinator
    private let notices = NoticePresenter()
    private let newApps = NewAppPrompter()
    private var settings: SettingsWindowController?
    private lazy var search: SearchPanelController = makeSearch()
    private var pendingPress: String?
    private var appsChangeTask: Task<Void, Never>?
    private var peekMonitor: Any?
    private var peekCheckTask: Task<Void, Never>?
    private var autoHideTask: Task<Void, Never>?
    private var warnedOutsideApps: Set<String> = []
    private var wakeObserver: NSObjectProtocol?
    private var menuBarAgentPID: pid_t?
    // Uhr-Klick: Beobachter, die beim Drücken begonnene Suche nach der Uhr, der
    // laufende Versuch und ob die Einschränkung dafür gerade aufgehoben ist.
    private var clockMonitor: Any?
    private var clockDownCheck: (location: CGPoint, task: Task<MenuBarClock.Check, Never>)?
    private var clockAttempt: ClockAttempt?
    private var clockLift = false
    private var overflowCancellation: SystemOverflow.Cancellation?

    // Einstellungen, die nur die App betreffen.
    private(set) var arrowStyle: ArrowStyle {
        get { ArrowStyle(rawValue: UserDefaults.standard.string(forKey: "arrowStyle") ?? "") ?? .standard }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "arrowStyle") }
    }
    private(set) var clockOpensNotificationCenter: Bool {
        get { UserDefaults.standard.object(forKey: "clockOpensNotificationCenter") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "clockOpensNotificationCenter") }
    }
    private(set) var overflowOpening: OverflowOpening {
        get { OverflowOpening(rawValue: UserDefaults.standard.string(forKey: "overflowOpening") ?? "") ?? .standard }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "overflowOpening") }
    }

    var clockHandlingActive: Bool { clockMonitor != nil }
    var toggleShortcutText: String { store.hotKey(for: .toggle)?.displayString ?? "kein Kurzbefehl" }

    override init() {
        let activator = AssessmentActivator()
        self.activator = activator
        coordinator = RestrictionCoordinator(activator: activator)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let folders = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).map(\.path)
        runsFromApplicationsFolder = ApplicationsFolder.contains(Bundle.main.bundlePath, folders: folders)
        super.init()
    }

    // MARK: - Start und Ende

    func start() {
        configureStatusItem()
        coordinator.onEvent = { [weak self] event in
            self?.handle(event)
        }
        apps.onChange = { [weak self] in
            self?.runningAppsChanged()
        }
        displays.onChange = { [weak self] in
            self?.displaysChanged()
        }
        store.remember(apps.snapshot())
        situation = displays.situation
        menuBarAgentPID = SystemOverflow.agentProcess()
        registerHotKeys()

        newApps.anchor = statusItem.button
        newApps.canShow = { [weak self] in self?.presenting == false }
        newApps.icon = { [weak self] identifier in self?.smallIcon(for: identifier, size: 32) }
        newApps.onAnswer = { [weak self] identifier, placement in
            self?.setPlacement(placement, for: identifier)
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.didWake()
                }
            }

        logStartup()
        Task { [weak self] in
            await self?.refreshInventory()
        }
        if displays.isMirroring, store.presentWhenMirroring {
            startPresentation(.mirroring)
        } else if store.collapseAtLaunch {
            Task { [weak self] in
                // Den anderen Menüleisten-Apps Zeit zum Starten lassen.
                try? await Task.sleep(for: .seconds(3))
                guard let self, !self.presenting, self.mode == .expanded else { return }
                self.collapse(.launch)
            }
        }
    }

    func shutdown() {
        stopWatchingPeek()
        removeClockMonitor()
        autoHideTask?.cancel()
        coordinator.releaseAll()
        log.add("Beendet – alle Icons wieder sichtbar")
    }

    private func logStartup() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        log.add("Icon Hider \(version) gestartet auf macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        log.add(AssessmentActivator.isAvailable
                ? "Prüfungsmodus: verfügbar"
                : "Prüfungsmodus: nicht verfügbar – \(AssessmentActivator.unavailableReason ?? "?")")
        log.add(runsFromApplicationsFolder
                ? "Speicherort: /Applications"
                : "Speicherort: \(Bundle.main.bundlePath) – Verstecken bleibt gesperrt, bis die App aus /Applications läuft")
        log.add("Bedienungshilfen: \(MenuBarInventory.isTrusted ? "freigegeben" : "nicht freigegeben")")
        log.add("Kurzbefehle: " + HotKeyAction.allCases.map { action in
            "\(action.title) \(store.hotKey(for: action)?.displayString ?? "aus")\(hotKeyProblems.contains(action) ? " (belegt)" : "")"
        }.joined(separator: ", "))
        log.add("Uhr-Klick: \(clockStatusText)")
        log.add("Doppelpfeil: \(overflowOpening.title); Auto-Hide: \(store.autoHideDelay.title); Bildschirme: \(situation.title)")
        let conflicts = ConflictDetector.conflicts(in: apps.snapshot())
        if !conflicts.isEmpty {
            log.add("Achtung, läuft ebenfalls: \(conflicts.joined(separator: ", "))")
        }
    }

    var clockStatusText: String {
        if !clockOpensNotificationCenter { return "aus" }
        if !MenuBarInventory.isTrusted { return "braucht die Bedienungshilfen" }
        return "öffnet die Mitteilungszentrale, während etwas versteckt ist"
    }

    // MARK: - Umschalten

    func toggle() {
        if presenting {
            stopPresentation()
        } else if mode == .collapsed {
            expand()
        } else {
            collapse(.user)
        }
    }

    func collapse(_ reason: CollapseReason) {
        guard AssessmentActivator.isAvailable else {
            notify("Verstecken ist auf diesem System nicht möglich: \(AssessmentActivator.unavailableReason ?? "unbekannter Grund")")
            return
        }
        guard runsFromApplicationsFolder else {
            notify("Bitte Icon Hider nach /Applications kopieren und von dort starten. Sonst versteckt macOS auch den Knopf von Icon Hider selbst.")
            return
        }
        mode = .collapsed
        autoHideTask?.cancel()
        endPeek(reconcileAfter: false)
        switch reason {
        case .user: log.add("Einklappen")
        case .launch: log.add("Einklappen (automatisch nach dem Start)")
        case .autoHide: log.add("Automatisch wieder versteckt (nach \(store.autoHideDelay.title))")
        }
        overflowCancellation?.cancel()
        overflowCancellation = nil
        reconcile()
        closeOverflowIfWanted()
        if reason == .user {
            explainCollapse()
        }
    }

    func expand() {
        mode = .expanded
        endPeek(reconcileAfter: false)
        log.add("Ausklappen")
        reconcile()
        openOverflowIfWanted()
        scheduleAutoHide()
    }

    /// Berechnet, was gelten soll, und gibt es an die Steuerung weiter.
    func reconcile(force: Bool = false) {
        let plan = VisibilityPolicy.plan(VisibilityInput(mode: mode,
                                                         presenting: presenting,
                                                         onTheGo: situation == .onTheGo,
                                                         runningApps: apps.snapshot(),
                                                         knownBundleIdentifiers: store.knownBundleIdentifiers,
                                                         placements: store.placements,
                                                         hiddenOnTheGo: store.hiddenOnTheGo,
                                                         peek: peek,
                                                         liftEverything: clockLift,
                                                         ownBundleIdentifier: ownBundleIdentifier))
        lastPlan = plan
        coordinator.apply(plan.restriction, force: force)
        // Musste sich nichts ändern, kann ein wartendes Öffnen sofort passieren.
        pressPendingIfReady()
        updateClockMonitor()
        updateButton()
        settings?.model.refreshState()
    }

    private func handle(_ event: RestrictionCoordinator.Event) {
        switch event {
        case .holding:
            if clockAttempt == nil {
                let names = lastPlan.appsToHide.map(displayName)
                log.add("macOS versteckt jetzt: \(names.isEmpty ? "–" : names.joined(separator: ", "))")
            }
            pressPendingIfReady()
        case .released:
            if clockAttempt == nil {
                log.add("Keine Einschränkung aktiv – alle Icons sichtbar")
            }
            pressPendingIfReady()
        case .failed(let message, let stillHolding):
            log.add("Fehler: \(message)")
            if stillHolding == nil, mode == .collapsed || presenting {
                mode = .expanded
                presenting = false
                presentationCause = nil
                endPeek(reconcileAfter: false)
                notify("Verstecken hat nicht geklappt, deshalb bleibt alles sichtbar.\n\(message)")
            } else {
                notify("Die Änderung hat nicht geklappt, es gilt weiter die vorherige Auswahl.\n\(message)")
            }
        }
        updateButton()
        settings?.model.refreshState()
    }

    /// Hinweise direkt beim Einklappen, damit niemand rätseln muss.
    private func explainCollapse() {
        var parts: [String] = []
        let running = apps.snapshot()

        let conflicts = ConflictDetector.conflicts(in: running)
        if !conflicts.isEmpty {
            parts.append("\(conflicts.joined(separator: ", ")) läuft ebenfalls. Bitte beenden, sonst stören sich beide Apps.")
        }
        if lastPlan.appsToHide.isEmpty {
            parts.append("Nichts zu verstecken: Keine laufende App steht auf „Versteckt“. Rechtsklick › Einstellungen …")
        }

        let placements = store.placements
        let knownWithItems = store.appsWithMenuBarItems
        let alsoHidden = running.filter { app in
            guard let identifier = app.bundleIdentifier,
                  identifier != ownBundleIdentifier,
                  !app.isApple,
                  !app.runsFromApplicationsFolder,
                  (placements[identifier] ?? .visible) == .visible,
                  !warnedOutsideApps.contains(identifier) else { return false }
            return knownWithItems.contains(identifier)
        }
        if !alsoHidden.isEmpty, !lastPlan.appsToHide.isEmpty {
            alsoHidden.compactMap(\.bundleIdentifier).forEach { warnedOutsideApps.insert($0) }
            let names = alsoHidden.map(\.name).joined(separator: ", ")
            parts.append("macOS versteckt zusätzlich: \(names). Diese Apps laufen außerhalb von /Applications. Über Rechtsklick kommst du trotzdem an ihr Menü.")
        }

        if !parts.isEmpty {
            notify(parts.joined(separator: "\n\n"))
        }
    }

    // MARK: - Präsentationsmodus

    func togglePresentation() {
        presenting ? stopPresentation() : startPresentation(.manual)
    }

    func startPresentation(_ cause: PresentationCause) {
        guard !presenting else { return }
        guard AssessmentActivator.isAvailable, runsFromApplicationsFolder else {
            notify("Der Präsentationsmodus braucht das Verstecken – das geht gerade nicht. Details in den Einstellungen.")
            return
        }
        presenting = true
        presentationCause = cause
        autoHideTask?.cancel()
        overflowCancellation?.cancel()
        endPeek(reconcileAfter: false)
        log.add(cause == .mirroring ? "Präsentationsmodus an (Bildschirm wird gespiegelt)" : "Präsentationsmodus an")
        reconcile()
    }

    func stopPresentation() {
        guard presenting else { return }
        presenting = false
        presentationCause = nil
        endPeek(reconcileAfter: false)
        log.add("Präsentationsmodus aus")
        reconcile()
        newApps.showNextIfIdle()
    }

    // MARK: - Bildschirme: unterwegs und Spiegeln

    private func displaysChanged() {
        let current = displays.situation
        if current != situation {
            situation = current
            log.add("Bildschirme: \(situation.title)")
            reconcile()
        }
        let mirroring = displays.isMirroring
        if mirroring, store.presentWhenMirroring, !presenting {
            startPresentation(.mirroring)
        } else if !mirroring, presenting, presentationCause == .mirroring {
            stopPresentation()
        }
        settings?.model.refreshState()
    }

    // MARK: - Automatisch wieder verstecken

    private func scheduleAutoHide() {
        autoHideTask?.cancel()
        guard mode == .expanded, !presenting, let interval = store.autoHideDelay.interval else { return }
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(interval))
            while !Task.isCancelled {
                guard let self, self.mode == .expanded, !self.presenting else { return }
                if AutoHide.mayHide(pointerInMenuBar: Self.pointerInMenuBar(), menuOrPopoverOpen: OpenMenus.anyOpen()) {
                    self.collapse(.autoHide)
                    return
                }
                try? await Task.sleep(for: .seconds(AutoHide.recheckInterval))
            }
        }
    }

    func setAutoHideDelay(_ delay: AutoHideDelay) {
        store.autoHideDelay = delay
        log.add("Automatisch wieder verstecken: \(delay.title)")
        if mode == .expanded {
            scheduleAutoHide()
        }
    }

    // MARK: - Schublade und Suche

    func drawerInput() -> DrawerInput {
        DrawerInput(runningApps: apps.snapshot(),
                    appsHiddenNow: Set(lastPlan.appsToHide),
                    placements: store.placements,
                    hiddenOnTheGo: store.hiddenOnTheGo,
                    onTheGo: situation == .onTheGo,
                    presenting: presenting,
                    appsWithMenuBarItems: store.appsWithMenuBarItems,
                    restrictionActive: coordinator.held != .none,
                    peeked: peek?.bundleIdentifier,
                    ownBundleIdentifier: ownBundleIdentifier)
    }

    func toggleSearch() {
        search.toggle()
    }

    private func makeSearch() -> SearchPanelController {
        let search = SearchPanelController()
        search.entries = { [weak self] in
            guard let self else { return [] }
            return Drawer.entries(self.drawerInput(), includeVisible: true)
        }
        search.model.icon = { [weak self] identifier in self?.smallIcon(for: identifier, size: 22) }
        search.onOpen = { [weak self] entry in
            self?.open(entry)
        }
        return search
    }

    /// Zeigt eine versteckte App kurz und öffnet ihr Menü. Sie verschwindet von
    /// selbst wieder, sobald du danach woanders hinklickst. Ist sie gerade sichtbar,
    /// wird nur ihr Menü geöffnet.
    func open(_ entry: DrawerEntry) {
        if peek?.bundleIdentifier == entry.bundleIdentifier {
            endPeek()
            return
        }
        guard let pid = apps.processIdentifier(for: entry.bundleIdentifier) else { return }
        let hadPeek = peek != nil
        endPeek(reconcileAfter: false)
        guard entry.isHiddenNow else {
            if hadPeek { reconcile() }
            press(entry.bundleIdentifier)
            return
        }
        if presenting, entry.liftsEverything {
            if hadPeek { reconcile() }
            notify("„\(entry.name)“ lässt sich nur zeigen, wenn kurz alle Icons erscheinen. Das passiert im Präsentationsmodus nicht – beende ihn dafür.")
            return
        }
        peek = PeekSession(bundleIdentifier: entry.bundleIdentifier,
                           liftsEverything: entry.liftsEverything,
                           baselineWindows: PopupWindows.numbers(ownedBy: pid))
        pendingPress = entry.bundleIdentifier
        log.add(entry.liftsEverything
                ? "Zeige kurz alles für \(entry.name) (macOS lässt es nicht anders zu)"
                : "Zeige kurz: \(entry.name)")
        startWatchingPeek()
        reconcile()
    }

    private func endPeek(reconcileAfter: Bool = true) {
        stopWatchingPeek()
        pendingPress = nil
        guard let ended = peek else { return }
        peek = nil
        log.add("Kurzes Zeigen beendet: \(displayName(ended.bundleIdentifier))")
        if reconcileAfter {
            reconcile()
        }
    }

    /// Jeder Klick in einer anderen App ist ein Anlass zu prüfen, ob du fertig bist.
    private func startWatchingPeek() {
        guard peekMonitor == nil else { return }
        peekMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let synthetic = event.cgEvent?.getIntegerValueField(.eventSourceUserData) == MenuBarClock.syntheticMarker
            MainActor.assumeIsolated {
                if !synthetic {
                    self?.checkPeekSoon()
                }
            }
        }
    }

    private func stopWatchingPeek() {
        peekCheckTask?.cancel()
        peekCheckTask = nil
        if let peekMonitor {
            NSEvent.removeMonitor(peekMonitor)
        }
        peekMonitor = nil
    }

    private func checkPeekSoon() {
        peekCheckTask?.cancel()
        peekCheckTask = Task { [weak self] in
            // Dem Menü Zeit lassen, sich zu öffnen oder zu schließen.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, let peek = self.peek else { return }
            guard let pid = self.apps.processIdentifier(for: peek.bundleIdentifier) else {
                self.endPeek()
                return
            }
            if peek.isFinished(openWindows: PopupWindows.numbers(ownedBy: pid),
                               pointerInMenuBar: Self.pointerInMenuBar()) {
                self.endPeek()
            }
        }
    }

    static func pointerInMenuBar() -> Bool {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.contains { screen in
            let frame = screen.frame
            let barHeight = max(frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
            return location.x >= frame.minX && location.x <= frame.maxX
                && location.y >= frame.maxY - barHeight && location.y <= frame.maxY
        }
    }

    private func pressPendingIfReady() {
        guard let identifier = pendingPress, !coordinator.isApplying else { return }
        pendingPress = nil
        press(identifier)
    }

    private func press(_ identifier: String) {
        let name = displayName(identifier)
        guard MenuBarInventory.isTrusted else {
            notify("„\(name)“ ist jetzt sichtbar. Damit Icon Hider das Menü gleich mit öffnet, gib in den Einstellungen die Bedienungshilfen frei.")
            return
        }
        guard let pid = apps.processIdentifier(for: identifier) else { return }
        Task { [weak self] in
            // macOS braucht einen Moment, um das Icon wieder in die Leiste zu setzen.
            try? await Task.sleep(for: .milliseconds(600))
            let opened = await MenuBarInventory.pressFirstItem(pid: pid)
            self?.log.add(opened
                          ? "Menü von \(name) geöffnet"
                          : "Menü von \(name) ließ sich nicht öffnen – das Icon ist aber sichtbar")
        }
    }

    // MARK: - Doppelpfeil (»)

    func setOverflowOpening(_ value: OverflowOpening) {
        overflowOpening = value
        log.add("Doppelpfeil: \(value.title)")
    }

    /// Nur wenn du es eingestellt hast: Icon Hider fasst den Doppelpfeil sonst nie an.
    private func openOverflowIfWanted() {
        overflowCancellation?.cancel()
        overflowCancellation = nil
        guard overflowOpening == .automatic, !presenting, MenuBarInventory.isTrusted else { return }
        let cancellation = SystemOverflow.Cancellation()
        overflowCancellation = cancellation
        let agent = SystemOverflow.agentProcess()
        let pointerX = NSEvent.mouseLocation.x
        let screens = SystemOverflow.screenRanges()
        Task { [weak self] in
            let outcome = await SystemOverflow.openAfterExpand(agent: agent,
                                                               pointerX: pointerX,
                                                               screens: screens,
                                                               cancellation: cancellation)
            guard outcome != .cancelled else { return }
            self?.log.add(outcome.logText)
        }
    }

    private func closeOverflowIfWanted() {
        guard overflowOpening == .automatic, MenuBarInventory.isTrusted else { return }
        let agent = SystemOverflow.agentProcess()
        Task { [weak self] in
            if await SystemOverflow.closeIfOpen(agent: agent) {
                self?.log.add("Doppelpfeil wieder geschlossen")
            }
        }
    }

    // MARK: - Uhr-Klick

    func setClockOpensNotificationCenter(_ enabled: Bool) {
        clockOpensNotificationCenter = enabled
        log.add("Uhr-Klick: \(clockStatusText)")
        updateClockMonitor()
    }

    /// Beobachtet Klicks nur, solange etwas versteckt sein kann, die Bedienungshilfen
    /// freigegeben sind und die Einstellung an ist.
    func updateClockMonitor() {
        let wanted = clockOpensNotificationCenter && MenuBarInventory.isTrusted
            && (mode == .collapsed || presenting || store.placements.values.contains(.alwaysHidden))
        if wanted, clockMonitor == nil {
            clockMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                let type = event.type
                let location = event.cgEvent?.location
                let flags = event.modifierFlags
                let synthetic = event.cgEvent?.getIntegerValueField(.eventSourceUserData) == MenuBarClock.syntheticMarker
                MainActor.assumeIsolated {
                    self?.clockMonitorSaw(type, at: location, flags: flags, synthetic: synthetic)
                }
            }
        } else if !wanted {
            removeClockMonitor()
        }
    }

    private func removeClockMonitor() {
        if let clockMonitor {
            NSEvent.removeMonitor(clockMonitor)
        }
        clockMonitor = nil
        clockDownCheck = nil
    }

    /// Beim Drücken wird nachgesehen, ob es die Uhr ist und ob die Mitteilungszentrale
    /// schon offen ist (dann schließt der Klick sie von selbst). Erst beim Loslassen
    /// auf derselben Uhr wird der Klick nachgespielt. Im Präsentationsmodus nie: Das
    /// kurze Aufblitzen aller Icons wäre auf dem geteilten Bildschirm zu sehen.
    private func clockMonitorSaw(_ type: NSEvent.EventType, at location: CGPoint?,
                                 flags: NSEvent.ModifierFlags, synthetic: Bool) {
        guard !synthetic, clockAttempt == nil, !presenting, let location else { return }
        switch type {
        case .leftMouseDown:
            clockDownCheck = nil
            guard coordinator.held != .none,
                  flags.isDisjoint(with: [.command, .control]),
                  MenuBarClock.isInMenuBar(location) else { return }
            let processes = MenuBarClock.processes()
            let minimumPanelHeight = MenuBarClock.minimumPanelHeight()
            let task = Task {
                await MenuBarClock.check(processes, minimumPanelHeight: minimumPanelHeight)
            }
            clockDownCheck = (location, task)
        case .leftMouseUp:
            guard let down = clockDownCheck else { return }
            clockDownCheck = nil
            Task { [weak self] in
                let check = await down.task.value
                guard let self, !check.panelOpen,
                      let frame = check.clockFrames.first(where: { ClockGeometry.isOnClock(down.location, frame: $0) }),
                      ClockGeometry.isOnClock(location, frame: frame) else { return }
                self.clockClicked(at: location)
            }
        default:
            break
        }
    }

    private func clockClicked(at location: CGPoint) {
        guard clockAttempt == nil, !presenting, coordinator.held != .none else { return }
        log.add("Klick auf die Uhr – öffne die Mitteilungszentrale")
        runClockAttempt(.quick, at: location, started: ProcessInfo.processInfo.systemUptime)
    }

    private func runClockAttempt(_ attempt: ClockAttempt, at location: CGPoint, started: TimeInterval) {
        clockAttempt = attempt
        clockLift = true
        reconcile()
        let processes = MenuBarClock.processes()
        let minimumPanelHeight = MenuBarClock.minimumPanelHeight()
        let restore: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in
                self?.restoreAfterClock()
            }
        }
        Task { [weak self] in
            let outcome = await MenuBarClock.press(at: location,
                                                   attempt: attempt,
                                                   processes: processes,
                                                   minimumPanelHeight: minimumPanelHeight,
                                                   restore: restore)
            self?.clockAttemptFinished(attempt, outcome: outcome, at: location, started: started)
        }
    }

    private func restoreAfterClock() {
        guard clockLift else { return }
        clockLift = false
        reconcile()
    }

    private func clockAttemptFinished(_ attempt: ClockAttempt, outcome: ClockPressOutcome,
                                      at location: CGPoint, started: TimeInterval) {
        let milliseconds = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
        if let next = attempt.next(after: outcome), !presenting {
            log.add("Uhr: nach \(milliseconds) ms noch kein Panel – zweiter, geduldigerer Versuch")
            runClockAttempt(next, at: location, started: started)
            return
        }
        clockAttempt = nil
        restoreAfterClock()
        switch outcome {
        case .panelShown:
            log.add("Mitteilungszentrale offen nach \(milliseconds) ms, Icons wieder versteckt")
        case .noPanel:
            log.add("Uhr: Die Mitteilungszentrale ging nicht auf (\(milliseconds) ms)")
        case .noClock:
            log.add("Uhr: über die Bedienungshilfen nicht gefunden")
        }
    }

    // MARK: - Kurzbefehle

    func registerHotKeys() {
        hotKeyProblems = []
        for action in HotKeyAction.allCases {
            let registered = HotKeyCenter.shared.register(action, combo: store.hotKey(for: action)) { [weak self] in
                self?.perform(action)
            }
            if !registered {
                hotKeyProblems.insert(action)
            }
        }
    }

    private func perform(_ action: HotKeyAction) {
        switch action {
        case .toggle: toggle()
        case .search: toggleSearch()
        case .presentation: togglePresentation()
        }
    }

    /// Während in den Einstellungen eine Kombination aufgenommen wird, sollen die
    /// bisherigen Kurzbefehle nicht auslösen.
    func suspendHotKeys() {
        HotKeyAction.allCases.forEach { HotKeyCenter.shared.unregister($0) }
    }

    func resumeHotKeys() {
        registerHotKeys()
    }

    /// Gibt eine Fehlermeldung zurück, wenn die Kombination nicht geht.
    func setHotKey(_ combo: KeyCombo?, for action: HotKeyAction) -> String? {
        if let combo, let problem = ShortcutRules.problem(with: combo, for: action, current: store.hotKeys) {
            return problem.message
        }
        let previous = store.hotKey(for: action)
        store.setHotKey(combo, for: action)
        registerHotKeys()
        if hotKeyProblems.contains(action) {
            store.setHotKey(previous, for: action)
            registerHotKeys()
            return "macOS hat die Kombination nicht angenommen – vielleicht ist sie schon belegt."
        }
        log.add("Kurzbefehl „\(action.title)“: \(combo?.displayString ?? "aus")")
        updateButton()
        return nil
    }

    func resetHotKey(_ action: HotKeyAction) {
        store.resetHotKey(for: action)
        registerHotKeys()
        log.add("Kurzbefehl „\(action.title)“: Standard \(action.defaultCombo.displayString)")
    }

    // MARK: - Icon-Abstand

    func setIconSpacing(_ spacing: IconSpacing) {
        store.iconSpacing = spacing
        IconSpacingApplier.apply(spacing)
        log.add("Icon-Abstand: \(spacing.title) – wirkt für jede App bei ihrem nächsten Start")
    }

    // MARK: - Reaktionen auf das System

    private func runningAppsChanged() {
        appsChangeTask?.cancel()
        appsChangeTask = Task { [weak self] in
            // Starts kommen oft in Schüben; kurz sammeln.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            let running = self.apps.snapshot()
            let fresh = NewAppDetector.newApps(running: running,
                                               known: self.store.knownBundleIdentifiers,
                                               ownBundleIdentifier: self.ownBundleIdentifier)
            self.store.remember(running)
            if let peek = self.peek, self.apps.processIdentifier(for: peek.bundleIdentifier) == nil {
                self.endPeek(reconcileAfter: false)
            }
            if self.menuBarAgentRestarted() {
                // MenuBarAgent hat die Einschränkung vergessen: kurz warten, bis es
                // bereit ist, dann dieselbe Liste neu setzen.
                self.log.add("Die Menüleiste von macOS wurde neu gestartet – Verstecken wird erneuert")
                try? await Task.sleep(for: .milliseconds(1500))
                self.reconcile(force: true)
            } else if self.mode == .collapsed || self.presenting || self.coordinator.held != .none {
                self.reconcile()
            }
            if !fresh.isEmpty {
                self.checkNewApps(fresh)
            }
            self.settings?.model.refresh(readInventory: false)
        }
    }

    private func menuBarAgentRestarted() -> Bool {
        let current = SystemOverflow.agentProcess()
        defer { menuBarAgentPID = current ?? menuBarAgentPID }
        guard let previous = menuBarAgentPID, let current else { return false }
        return previous != current
    }

    /// Hat eine neue App nach ein paar Sekunden ein Icon in der Leiste, wird einmal nachgefragt.
    private func checkNewApps(_ fresh: [RunningAppInfo]) {
        guard store.askForNewApps, MenuBarInventory.isTrusted else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            let snapshot = await MenuBarInventory.read(fresh)
            guard let self else { return }
            for app in fresh {
                guard let identifier = app.bundleIdentifier, (snapshot.itemCounts[identifier] ?? 0) > 0 else { continue }
                self.store.rememberAppsWithMenuBarItems([identifier])
                self.log.add("Neu in der Menüleiste: \(app.name) – frage nach")
                self.newApps.enqueue(.init(bundleIdentifier: identifier, name: app.name))
            }
        }
    }

    private func didWake() {
        guard coordinator.held != .none || mode == .collapsed || presenting else { return }
        log.add("Aus dem Ruhezustand aufgewacht – Einschränkung wird erneuert")
        displaysChanged()
        reconcile(force: true)
    }

    // MARK: - Einstellungen und Diagnose

    func showSettings() {
        if settings == nil {
            settings = SettingsWindowController(controller: self)
        }
        settings?.show()
    }

    func setPlacement(_ placement: Placement, for identifier: String) {
        store.setPlacement(placement, for: identifier)
        if placement == .visible, peek?.bundleIdentifier == identifier {
            endPeek(reconcileAfter: false)
        }
        log.add("\(displayName(identifier)) → \(placement.title)")
        reconcile()
    }

    func setHiddenOnTheGo(_ hidden: Bool, for identifier: String) {
        store.setHiddenOnTheGo(hidden, for: identifier)
        log.add("\(displayName(identifier)): unterwegs \(hidden ? "verstecken" : "zeigen")")
        reconcile()
    }

    func setPresentWhenMirroring(_ enabled: Bool) {
        store.presentWhenMirroring = enabled
        log.add("Präsentationsmodus beim Spiegeln: \(enabled ? "an" : "aus")")
        displaysChanged()
    }

    func setAskForNewApps(_ enabled: Bool) {
        store.askForNewApps = enabled
        log.add("Bei neuen Apps nachfragen: \(enabled ? "an" : "aus")")
    }

    func setArrowStyle(_ style: ArrowStyle) {
        arrowStyle = style
        updateButton()
    }

    func currentRows() -> [AppRow] {
        AppCatalog.rows(runningApps: apps.snapshot(),
                        inventory: lastInventory,
                        placements: store.placements,
                        hiddenOnTheGo: store.hiddenOnTheGo,
                        names: store.names,
                        appsWithMenuBarItems: store.appsWithMenuBarItems,
                        ownBundleIdentifier: ownBundleIdentifier)
    }

    @discardableResult
    func refreshInventory() async -> InventorySnapshot? {
        guard MenuBarInventory.isTrusted else { return nil }
        let candidates = apps.snapshot().filter { !$0.isApple && $0.bundleIdentifier != ownBundleIdentifier }
        let snapshot = await MenuBarInventory.read(candidates)
        lastInventory = snapshot
        let withItems = Set(snapshot.itemCounts.compactMap { $0.value > 0 ? $0.key : nil })
        store.rememberAppsWithMenuBarItems(withItems)
        log.add("Menüleiste gelesen: \(withItems.count) Apps mit Icons, \(snapshot.unreadable.count) ohne Antwort")
        return snapshot
    }

    func diagnosticReport() -> String {
        var lines: [String] = []
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        lines.append("Icon Hider \(version) – Diagnose vom \(Date().formatted(date: .numeric, time: .standard))")
        lines.append("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Prüfungsmodus: \(AssessmentActivator.isAvailable ? "verfügbar" : "nicht verfügbar – \(AssessmentActivator.unavailableReason ?? "?")")")
        lines.append("Speicherort: \(Bundle.main.bundlePath)\(runsFromApplicationsFolder ? "" : " (NICHT /Applications)")")
        lines.append("Bedienungshilfen: \(MenuBarInventory.isTrusted ? "freigegeben" : "nicht freigegeben")")
        for action in HotKeyAction.allCases {
            lines.append("Kurzbefehl \(action.title): \(store.hotKey(for: action)?.displayString ?? "aus")\(hotKeyProblems.contains(action) ? " (von macOS abgelehnt)" : "")")
        }
        lines.append("Uhr-Klick: \(clockStatusText)\(clockHandlingActive ? " (wird beobachtet)" : "")")
        lines.append("Doppelpfeil: \(overflowOpening.title); Auto-Hide: \(store.autoHideDelay.title); Icon-Abstand: \(store.iconSpacing.title)")
        lines.append("Bildschirme: \(situation.title)\(displays.isMirroring ? ", gespiegelt" : "")")
        lines.append("Zustand: \(presenting ? "Präsentationsmodus" : (mode == .collapsed ? "eingeklappt" : "ausgeklappt")); macOS hält: \(describe(coordinator.held))")
        if let peek {
            lines.append("Schublade zeigt gerade: \(displayName(peek.bundleIdentifier))\(peek.liftsEverything ? " (ganze Leiste)" : "")")
        }
        lines.append("Versteckt werden: \(lastPlan.appsToHide.map(displayName).joined(separator: ", "))")
        let conflicts = ConflictDetector.conflicts(in: apps.snapshot())
        lines.append("Andere Menüleisten-Tools: \(conflicts.isEmpty ? "keine" : conflicts.joined(separator: ", "))")
        lines.append("")
        lines.append("Apps:")
        for row in currentRows() {
            var line = "- \(row.name) (\(row.bundleIdentifier)): \(row.placement.title)"
            if row.hiddenOnTheGo { line += ", unterwegs versteckt" }
            if !row.isRunning { line += ", läuft nicht" }
            if let count = row.menuBarItemCount { line += ", \(count) Icon(s)" }
            lines.append(line)
            row.issues.forEach { lines.append("    ! \($0.message)") }
        }
        if let owners = lastInventory?.ownersWithoutBundleID, !owners.isEmpty {
            lines.append("Icons ohne Bundle-ID (nicht steuerbar): \(owners.joined(separator: ", "))")
        }
        lines.append("")
        lines.append("Letzte Ereignisse:")
        lines.append(contentsOf: log.lines.suffix(80))
        return lines.joined(separator: "\n")
    }

    private func describe(_ restriction: Restriction) -> String {
        switch restriction {
        case .none: return "nichts (alles sichtbar)"
        case .allowOnly(let allowed): return "Erlaubt-Liste mit \(allowed.count) Einträgen"
        }
    }

    private func displayName(_ identifier: String) -> String {
        store.names[identifier] ?? identifier
    }

    // MARK: - Knopf und Menü

    private func configureStatusItem() {
        statusItem.autosaveName = "IconHiderToggle"
        statusItem.isVisible = true
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateButton()
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
            || event?.modifierFlags.contains(.option) == true
        if wantsMenu {
            showMenu()
        } else {
            toggle()
        }
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        let collapsed = mode == .collapsed
        button.image = presenting ? arrowStyle.presentationImage() : arrowStyle.image(collapsed: collapsed)
        let count = lastPlan.appsToHide.count
        if presenting {
            button.toolTip = "Icon Hider: Präsentationsmodus – alle fremden Icons versteckt. Klick: beenden"
        } else {
            button.toolTip = collapsed
                ? "Icon Hider: \(count) App(s) versteckt. Klick: zeigen · Rechtsklick: Schublade"
                : "Icon Hider: alles sichtbar\(count > 0 ? " außer \(count) immer versteckten" : ""). Klick: verstecken · Rechtsklick: Schublade"
        }
    }

    private func notify(_ text: String) {
        log.add("Hinweis: \(text.replacingOccurrences(of: "\n", with: " "))")
        notices.show(text, relativeTo: statusItem.button)
    }

    private func showMenu() {
        statusItem.menu = buildMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let entries = Drawer.entries(drawerInput())

        if entries.isEmpty {
            let empty = NSMenuItem(title: "Keine versteckte App läuft", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        var lastReason: DrawerEntry.Reason?
        for entry in entries {
            if entry.reason != lastReason {
                if lastReason != nil { menu.addItem(.separator()) }
                menu.addItem(NSMenuItem.sectionHeader(title: entry.reason.title))
                lastReason = entry.reason
            }
            menu.addItem(drawerItem(for: entry))
        }

        menu.addItem(.separator())
        menu.addItem(actionItem(title: "Suchen …", action: #selector(menuSearch), hotKey: .search))
        let presentation = actionItem(title: "Präsentationsmodus", action: #selector(menuPresentation), hotKey: .presentation)
        presentation.state = presenting ? .on : .off
        menu.addItem(presentation)
        let toggleTitle = presenting ? "Präsentationsmodus beenden" : (mode == .collapsed ? "Alle Icons zeigen" : "Icons verstecken")
        menu.addItem(actionItem(title: toggleTitle, action: #selector(menuToggle), hotKey: .toggle))
        menu.addItem(actionItem(title: "Einstellungen …", action: #selector(menuSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(actionItem(title: "Icon Hider beenden", action: #selector(menuQuit), key: "q"))
        return menu
    }

    private func actionItem(title: String, action: Selector, key: String = "", hotKey: HotKeyAction? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        // Den globalen Kurzbefehl anzeigen, sofern er ein einfacher Buchstabe ist.
        if let hotKey, let combo = store.hotKey(for: hotKey), combo.keyName.count == 1 {
            item.keyEquivalent = combo.keyName.lowercased()
            var mask: NSEvent.ModifierFlags = []
            if combo.modifiers & KeyCombo.control != 0 { mask.insert(.control) }
            if combo.modifiers & KeyCombo.option != 0 { mask.insert(.option) }
            if combo.modifiers & KeyCombo.shift != 0 { mask.insert(.shift) }
            if combo.modifiers & KeyCombo.command != 0 { mask.insert(.command) }
            item.keyEquivalentModifierMask = mask
        }
        return item
    }

    private func drawerItem(for entry: DrawerEntry) -> NSMenuItem {
        let item = NSMenuItem(title: entry.name, action: #selector(drawerEntryChosen(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = entry.bundleIdentifier
        item.image = smallIcon(for: entry.bundleIdentifier, size: 16)
        if peek?.bundleIdentifier == entry.bundleIdentifier {
            item.state = .on
        }
        if presenting, entry.liftsEverything, entry.isHiddenNow {
            item.isEnabled = false
        }
        if #available(macOS 14.4, *) {
            if !entry.isHiddenNow {
                item.subtitle = "Gerade sichtbar – öffnet das Menü"
            } else if entry.liftsEverything {
                item.subtitle = presenting
                    ? "Nicht im Präsentationsmodus (würde kurz alle Icons zeigen)"
                    : "Zeigt kurz alle Icons (läuft außerhalb von /Applications)"
            }
        }
        return item
    }

    func smallIcon(for identifier: String, size: CGFloat) -> NSImage? {
        guard let icon = apps.icon(for: identifier)?.copy() as? NSImage else { return nil }
        icon.size = NSSize(width: size, height: size)
        return icon
    }

    @objc private func drawerEntryChosen(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String,
              let entry = Drawer.entries(drawerInput()).first(where: { $0.bundleIdentifier == identifier }) else { return }
        open(entry)
    }

    @objc private func menuSearch() {
        toggleSearch()
    }

    @objc private func menuPresentation() {
        togglePresentation()
    }

    @objc private func menuToggle() {
        toggle()
    }

    @objc private func menuSettings() {
        showSettings()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}

/// Menüs und Popover einer App sind eigene Fenster über Ebene 0. Ihre Nummern
/// lassen sich ohne Bildschirmaufnahme-Recht lesen.
enum PopupWindows {
    static func numbers(ownedBy pid: pid_t) -> Set<Int> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        var numbers = Set<Int>()
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? Int, owner == Int(pid),
                  let layer = info[kCGWindowLayer as String] as? Int, layer > 0,
                  let number = info[kCGWindowNumber as String] as? Int else { continue }
            numbers.insert(number)
        }
        return numbers
    }
}
