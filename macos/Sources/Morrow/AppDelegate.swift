import AppKit
import Darwin
import SwiftUI
import os.log
import MorrowCore

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    nonisolated private static let log = Logger(subsystem: "com.morrow", category: "AppDelegate")

    var panelController: PanelWindowController?
    private var hookServer: HookServer?
    private var hookRecoveryTimer: Timer?
    private var lastHookCheck: Date = .distantPast
    private let hotKeyManager = GlobalHotKeyManager()
    private var localShortcutMonitor: Any?
    /// Another island already serves this hook socket: this one quits at
    /// launch, and touches nothing of the other's on the way out — its
    /// socket, its hosts' sockets, its saved sessions.
    private var standingAside = false
    /// Held for the life of the process; the kernel releases it on exit.
    private var islandLockFD: Int32 = -1
    /// Watches the launcher of an isolated run (see `watchLauncherIfNeeded`).
    private var launcherWatchdog: DispatchSourceTimer?
    let appState = AppState()

    /// Makes this process the only island on the Mac.
    ///
    /// Two guards already exist further down launch: the hook-socket check
    /// stops two copies that share `/tmp/morrow-<uid>.sock`, and the
    /// `com.morrow.app` check stops a second copy of this build. Neither is
    /// atomic, and neither sees the pre-rename CodeIsland app on
    /// `/tmp/codeisland-<uid>.sock`. Two copies started together — a login
    /// item and a double-click at the same moment — both pass the checks and
    /// both draw a notch.
    ///
    /// So the claim is a `flock` on `~/.morrow/single-island.lock` held for the
    /// life of the process. The kernel drops it when this process dies, so a
    /// crash leaves no stale lock. A second island that cannot take it brings
    /// the owner forward and exits without touching sessions, hooks or sockets.
    /// Isolated runs (`bench.sh`, previews) never reach here: they are
    /// deliberate second instances on a socket of their own.
    private func claimSingleIsland() -> Bool {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        // The legacy app is the same product under the old name. Quit it before
        // claiming, so an upgraded Mac has one island, not two.
        for legacy in NSRunningApplication.runningApplications(withBundleIdentifier: "com.codeisland.app")
        where legacy.processIdentifier != ownPID {
            Self.log.notice("Quitting legacy CodeIsland (pid \(legacy.processIdentifier, privacy: .public)): one island per Mac")
            legacy.terminate()
        }
        switch IslandLock.acquire(path: islandLockPath()) {
        case .acquired(let fd):
            islandLockFD = fd
            recordIslandOwner(fd: fd, pid: ownPID)
        case .heldByAnother:
            // Locked: another island is the one to keep.
            Self.log.error("Another island holds the single-island lock: this one quits and leaves it alone")
            otherIsland()?.activate()
            standingAside = true
            NSApp.terminate(nil)
            return false
        case .unavailable:
            Self.log.error("The single-island lock could not be opened: starting without it")
        }
        // A copy built before the lock existed holds no lock but may still be
        // running. It wins, so this one does not end up as a second notch.
        guard let other = NSRunningApplication.runningApplications(withBundleIdentifier: "com.morrow.app")
            .first(where: { $0.processIdentifier != ownPID }) else {
            return true
        }
        Self.log.error("Another Morrow (pid \(other.processIdentifier, privacy: .public)) is already running: this one quits and leaves it alone")
        other.activate()
        if islandLockFD >= 0 { close(islandLockFD) }
        islandLockFD = -1
        standingAside = true
        NSApp.terminate(nil)
        return false
    }

    /// The other Morrow on this Mac, if there is one.
    private func otherIsland() -> NSRunningApplication? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: "com.morrow.app")
            .first { $0.processIdentifier != ownPID }
    }

    /// `~/.morrow/single-island.lock`: per user, next to the rest of the app's
    /// state, so no other account can pre-create it.
    private func islandLockPath() -> String {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".morrow", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("single-island.lock").path
    }

    /// Records the owner so a stuck second copy is easy to trace.
    private func recordIslandOwner(fd: Int32, pid: Int32) {
        ftruncate(fd, 0)
        let owner = "\(pid)\n"
        _ = owner.withCString { write(fd, $0, strlen($0)) }
    }

    /// Quits this isolated island when the shell that launched it is gone.
    ///
    /// `bench.sh` kills its instance on exit, but a `kill -9` on the script or
    /// a crash leaves it running, and a stray second island is a second notch
    /// the user has to find and quit. The launcher pid is checked on a background
    /// queue: a main-run-loop timer here showed up in the idle benchmark as one
    /// hosting layout pass per tick.
    private func watchLauncherIfNeeded() {
        guard RuntimeEnvironment.isIsolated, let launcher = RuntimeEnvironment.launcherPID else { return }
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            guard kill(launcher, 0) != 0 else { return }
            Self.log.notice("Launcher \(launcher, privacy: .public) is gone: quitting this isolated island")
            DispatchQueue.main.async {
                self?.launcherWatchdog?.cancel()
                self?.launcherWatchdog = nil
                NSApp.terminate(nil)
            }
        }
        timer.resume()
        launcherWatchdog = timer
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Read before anything else: the launch Apple Event that says "login
        // item" is only current during this synchronous call.
        let isLoginLaunch = LaunchContext.isCurrentLaunchAtLogin()
        if let problem = RuntimeEnvironment.isolationProblem(ProcessInfo.processInfo.environment) {
            Self.log.error("\(problem, privacy: .public): quitting")
            standingAside = true
            NSApp.terminate(nil)
            return
        }
        let isolated = RuntimeEnvironment.isIsolated
        // One island per Mac. The hook-socket guard below only stops two
        // islands that share a socket; a copy launched with its own
        // CODEISLAND_SOCKET_PATH, and the pre-rename CodeIsland app on
        // /tmp/codeisland-<uid>.sock, both slip past it and draw a second
        // notch beside the first. Isolated runs (bench.sh, previews) are
        // deliberate second instances and stay exempt.
        if !isolated, !claimSingleIsland() { return }
        // Starts the benchmark's counter file when CODEISLAND_PERF_COUNTERS is set.
        _ = PerfCounters.shared
        // An isolated run lives only as long as the script that launched it.
        watchLauncherIfNeeded()
        // Feeds the values the panel bar shows into `IslandSignals`, so the bar
        // re-renders when something it displays changes — not on every manager
        // publish.
        IslandSignalsSync.shared.start()
        // One island per hook socket. A second one — `open -n`, a second copy
        // of the app — would take the socket from the first, which would go
        // on unheard, and remove its hosts' sockets. An island on a
        // CODEISLAND_SOCKET_PATH of its own is another socket's.
        if let other = HookSocketListener.islandListening(at: HookServer.socketPath) {
            Self.log.error("Another CodeIsland (pid \(other)) already serves \(HookServer.socketPath, privacy: .public): this one quits and leaves it alone")
            if #available(macOS 14.0, *) {
                NSRunningApplication(processIdentifier: other)?.activate()
            } else {
                NSRunningApplication(processIdentifier: other)?.activate(options: .activateIgnoringOtherApps)
            }
            standingAside = true
            NSApp.terminate(nil)
            return
        }
        ProcessInfo.processInfo.disableAutomaticTermination("CodeIsland must stay running")
        ProcessInfo.processInfo.disableSuddenTermination()
        // Pre-set app icon so Dock/menu bar match the user's selected UI theme.
        SettingsWindowController.applyDockIcon(for: StatusItemController.currentTheme())
        SettingsWindowController.shared.appState = appState
        StatusItemController.shared.appState = appState
        StatusItemController.shared.startObserving()
        // Start HookServer BEFORE installing hooks into CLI configs.
        // If we write settings.json first, Claude Code picks up the new hooks
        // immediately but the socket isn't listening yet — PermissionRequest
        // hooks get no response and Claude Code denies them.
        // launchd's 256 descriptors are few for an app holding a socket per
        // waiting hook.
        HookSocketListener.raiseDescriptorLimit()
        // A path another user took first fails it: HookSocketHealth logs who
        // holds it, shows it in Settings and tries again later.
        let server = HookServer(appState: appState)
        hookServer = server
        HookSocketHealth.shared.start(server)
        RemoteManager.shared.onDisconnect = { [weak appState] hostId in
            appState?.removeRemoteSessions(hostId: hostId)
        }
        // Each remote host's hooks arrive on a socket of its own, bound when
        // the host connects: the socket, not the payload, names the host.
        RemoteManager.shared.hookSockets = RemoteHookSockets(appState: appState)

        // Prewarm the usage footer off the launch path — first panel expansion
        // then shows data immediately instead of popping in a beat later.
        if !isolated {
            Task { @MainActor [weak appState] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                appState?.refreshClaudeUsageIfStale()
            }
        }

        // Hook installation does subprocess version detection plus disk I/O —
        // keep it off the main thread so app launch isn't blocked even when a
        // CLI binary hangs. See #139.
        if isolated {
            Self.log.notice("Isolated (CODEISLAND_ISOLATED=1): no hooks installed, no sessions discovered, no remote hosts connected")
        } else {
            Task.detached(priority: .userInitiated) {
                if ConfigInstaller.install() {
                    Self.log.info("Hooks installed")
                } else {
                    Self.log.warning("Failed to install hooks")
                }
            }
        }

        // Watch system sleep/wake so the mascot animations pause and re-anchor
        // their periodic schedules instead of pinning a core after wake (#225).
        MascotAnimationGate.shared.start()
        // Lock / screen saver / display sleep → event sounds hold off.
        SceneMuteMonitor.shared.start()
        // Back at the screen: follow-ups held back meanwhile go out now.
        // Gone from it: approvals / questions a push skipped while the user
        // was still there go to the phone now.
        SceneMuteMonitor.shared.onQuietChanged = { [weak appState] isQuiet in
            if isQuiet {
                PushNotifier.shared.userLeft()
            } else {
                appState?.followUps.wake()
            }
        }
        // Follow-up reminders also reach the phone / chat push channels.
        appState.connectPushToFollowUps()

        panelController = PanelWindowController(appState: appState)
        panelController?.showPanel()

        if !isolated {
            CustomAgentCommandManager.shared.syncAll()
        }
        // `CODEISLAND_PERF_DISCOVERY=1` lets an isolated run discover sessions
        // so `bench.sh` can measure discovery's cost acting on a fake HOME.
        // Process monitoring and the orphan reaper stay off (they check
        // `isIsolated` themselves), so no real agent is touched.
        if !isolated || RuntimeEnvironment.perfDiscoveryEnabled {
            appState.startSessionDiscovery()
        }
        if !isolated {
            appState.startCodexAppServerWatcher()
            appState.startAiWorkWatcher()
            appState.startCoworkWatcher()
            RemoteManager.shared.startup()
        }

        // Buddy bridge (opt-in): mirrors the Dynamic Island onto the companion
        // device and routes its button press back to TerminalActivator.
        ESP32StatePublisher.shared.attach(appState)
        ESP32BridgeManager.shared.onFocusRequest = { [weak appState] mascot in
            guard let appState else { return }
            ESP32FocusCoordinator.handle(mascot: mascot, appState: appState)
        }
        ESP32BridgeManager.shared.onControlCommand = { [weak appState] command in
            guard let appState else { return }
            // The hardware Buddy shows whatever is featured and has no session
            // id on the wire, so it keeps acting on the head of the queue.
            appState.handleBuddyControlCommand(command)
        }
        AppleCompanionPublisher.shared.attach(appState)
        AppleCompanionPublisher.shared.onFocusRequest = { [weak appState] mascot in
            guard let appState else { return }
            ESP32FocusCoordinator.handle(mascot: mascot, appState: appState)
        }
        AppleCompanionPublisher.shared.onControlCommand = { [weak appState] command, sessionId in
            guard let appState else { return }
            appState.handleBuddyControlCommand(command, expectedSessionId: sessionId)
        }
        AppleCompanionPublisher.shared.onQuestionAnswer = { [weak appState] answer, sessionId in
            guard let appState else { return }
            appState.answerCompanionQuestion(answer, expectedSessionId: sessionId)
        }
        let buddyEnabled = UserDefaults.standard.bool(forKey: SettingsKey.esp32BridgeEnabled)
        let buddySyncInterval = UserDefaults.standard.double(forKey: SettingsKey.esp32HeartbeatSeconds)
        let buddyBrightness = UserDefaults.standard.double(forKey: SettingsKey.buddyScreenBrightnessPercent)
        let buddyScreenOrientation = BuddyScreenOrientation(
            settingsValue: UserDefaults.standard.string(forKey: SettingsKey.buddyScreenOrientation)
        )
        ESP32StatePublisher.shared.configure(
            enabled: buddyEnabled,
            heartbeatSeconds: buddySyncInterval > 0 ? buddySyncInterval : SettingsDefaults.esp32HeartbeatSeconds,
            brightnessPercent: buddyBrightness > 0 ? buddyBrightness : SettingsDefaults.buddyScreenBrightnessPercent,
            screenOrientation: buddyScreenOrientation
        )
        let appleCompanionEnabled = UserDefaults.standard.bool(forKey: SettingsKey.appleCompanionEnabled)
        let appleCompanionHeartbeat = UserDefaults.standard.double(forKey: SettingsKey.appleCompanionHeartbeatSeconds)
        AppleCompanionPublisher.shared.configure(
            enabled: appleCompanionEnabled,
            heartbeatSeconds: appleCompanionHeartbeat > 0 ? appleCompanionHeartbeat : SettingsDefaults.appleCompanionHeartbeatSeconds
        )

        // Hooks auto-recovery: periodic + app activation trigger
        if !isolated {
            let timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.checkAndRepairHooks()
                }
            }
            // Hook repair is a safety net; a minute late is fine.
            timer.tolerance = 30
            hookRecoveryTimer = timer
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.checkAndRepairHooks()
                }
            }
        }

        // Preview mode: inject mock data if --preview flag is present. Release
        // builds take it only when isolated, for scripts/perf/bench.sh.
        #if DEBUG
        let previewAllowed = true
        #else
        let previewAllowed = isolated
        #endif
        if previewAllowed, let scenario = DebugHarness.requestedScenario() {
            Self.log.debug("Loading scenario: \(scenario.rawValue)")
            DebugHarness.apply(scenario, to: appState)
            // Isolated instances start no discovery, which is what starts the
            // cleanup tick; the benchmark measures it, so start it here.
            if isolated { appState.startCleanupTimer() }
            // --collapsed keeps the bar collapsed, for checking the compact layout.
            if DebugHarness.keepsCollapsed { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                if appState.surface == .collapsed {
                    withAnimation(NotchAnimation.pop) {
                        appState.surface = .sessionList
                    }
                }
            }
            return
        }

        // Sparkle runs scheduled checks itself on the cadence declared in
        // Info.plist (SUScheduledCheckInterval). Start the updater once — it
        // no-ops for Homebrew-installed builds (brew owns those upgrades).
        if !isolated {
            UpdateChecker.shared.start()
        }

        // The jingle confirms a launch the user just made; at login it is
        // noise on every boot for everyone with Launch at Login on.
        if isLoginLaunch {
            Self.log.info("Launched at login — skipping boot sound")
        } else {
            SoundManager.shared.playBoot()
        }
        setupGlobalShortcut()

        // Boot animation: expand on manual launch so user sees the island
        if !isLoginLaunch {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard appState.surface == .collapsed else { return }
                withAnimation(NotchAnimation.pop) {
                    appState.surface = .sessionList
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Explicitly reopening the menu-bar app should expose its real settings,
        // not ask SwiftUI to synthesize a placeholder Settings scene.
        SettingsWindowController.shared.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        PerfCounters.shared?.write()
        // Nothing was started; what is on disk is the other island's.
        guard !standingAside else { return }
        hookRecoveryTimer?.invalidate()
        teardownGlobalShortcut()
        appState.saveSessions()
        RemoteManager.shared.shutdown()
        hookServer?.stop()
        appState.stopCodexAppServerWatcher()
        appState.stopAiWorkWatcher()
        appState.stopSessionDiscovery()
    }

    // MARK: - Global Shortcuts

    func setupGlobalShortcut() {
        teardownGlobalShortcut()

        // Collect all enabled shortcut bindings, skip duplicates (first wins)
        var bindings: [(keyCode: UInt16, mods: NSEvent.ModifierFlags, action: ShortcutAction)] = []
        var seen: Set<String> = []
        for action in ShortcutAction.allCases {
            guard action.isEnabled else { continue }
            let b = action.binding
            let key = "\(b.keyCode)-\(b.modifiers.rawValue)"
            guard seen.insert(key).inserted else { continue }
            bindings.append((b.keyCode, b.modifiers, action))
        }
        guard !bindings.isEmpty else { return }

        // Global path: Carbon RegisterEventHotKey fires from any frontmost app
        // and — unlike an NSEvent global keyboard monitor — needs no
        // Accessibility permission. This is the primary handler. See #217.
        for b in bindings {
            hotKeyManager.register(keyCode: b.keyCode, modifiers: b.mods) { [weak self] in
                Task { @MainActor in self?.executeShortcut(b.action) }
            }
        }

        // Local monitor: same-app fallback so the shortcut still works (and is
        // swallowed) while CodeIsland's own panel/settings window is focused.
        let localHandler: (NSEvent) -> Bool = { [weak self] event in
            let eventMods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            for b in bindings where event.keyCode == b.keyCode && eventMods == b.mods {
                Task { @MainActor in self?.executeShortcut(b.action) }
                return true
            }
            return false
        }
        localShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            localHandler(event) ? nil : event
        }
    }

    private func teardownGlobalShortcut() {
        hotKeyManager.unregisterAll()
        if let m = localShortcutMonitor { NSEvent.removeMonitor(m) }
        localShortcutMonitor = nil
    }

    private func executeShortcut(_ action: ShortcutAction) {
        switch action {
        case .togglePanel:
            if appState.surface.isExpanded {
                withAnimation(NotchAnimation.close) { appState.surface = .collapsed }
            } else {
                withAnimation(NotchAnimation.open) {
                    appState.surface = .sessionList
                    appState.cancelCompletionQueue()
                    if appState.activeSessionId == nil {
                        appState.activeSessionId = appState.sessions.keys.sorted().first
                    }
                }
            }
        case .quickPrompt:
            if appState.surface == .quickPrompt {
                withAnimation(NotchAnimation.close) { appState.surface = .collapsed }
            } else {
                withAnimation(NotchAnimation.open) {
                    appState.surface = .quickPrompt
                }
            }
        // Card shortcuts act only on the card on screen (#308); with the
        // request hidden they open its card instead of acting unseen.
        case .approve, .approveAlways, .deny, .skipQuestion:
            appState.performCardShortcut(action)
        case .jumpToTerminal:
            if let id = appState.activeSessionId, let session = appState.sessions[id] {
                TerminalActivator.activate(session: session, sessionId: id)
            }
        }
    }

    private func checkAndRepairHooks() {
        guard Date().timeIntervalSince(lastHookCheck) > 60 else { return }
        lastHookCheck = Date()
        // A socket that could not start (its path taken) may start now.
        HookSocketHealth.shared.retryIfDown()
        // verifyAndRepair walks every enabled CLI and rewrites settings on
        // disk — keep it off the main thread so the activation observer (fires
        // on every app switch) can't stutter the UI. See #139.
        Task.detached(priority: .background) {
            let repaired = ConfigInstaller.verifyAndRepair()
            if !repaired.isEmpty {
                Self.log.info("Auto-repaired hooks for: \(repaired.joined(separator: ", "))")
            }
        }
    }

}
