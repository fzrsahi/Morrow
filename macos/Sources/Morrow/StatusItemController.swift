import AppKit
import MorrowCore
import SwiftUI

private final class StatusMenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    static let shared = StatusItemController()

    weak var appState: AppState?

    private var statusItem: NSStatusItem?
    private var popoverPanel: StatusMenuPanel?
    private var isClosingPopover = false
    private var popoverCloseToken: UUID?
    private var popoverAnchorTopY: CGFloat = 0
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var localKeyMonitor: Any?

    private var statusHeaderItem: NSMenuItem?
    private var toggleIslandItem: NSMenuItem?
    private var displaysMenuItem: NSMenuItem?
    private var appearanceMenuItem: NSMenuItem?
    private var soundItem: NSMenuItem?
    private var settingsItem: NSMenuItem?
    private var checkUpdatesItem: NSMenuItem?
    private var quitItem: NSMenuItem?
    private lazy var menu: NSMenu = makeMenu()

    var displaysProvider: () -> [DisplayDescriptor] = { ScreenDetector.descriptors() }
    var statusMenuForTesting: NSMenu { menu }

    static func activeDisplayCount(
        displays: [DisplayDescriptor],
        configs: [String: DisplayConfiguration]
    ) -> Int {
        displays.filter { configs[$0.id]?.enabled == true }.count
    }

    private func isIslandEffectivelyActive(displays: [DisplayDescriptor]) -> Bool {
        guard SettingsManager.shared.islandEnabled else { return false }
        let configs = SettingsManager.shared.displayConfigurations(for: displays)
        return Self.activeDisplayCount(displays: displays, configs: configs) > 0
    }

    func startObserving() {
        showStatusItem()
    }

    private func showStatusItem() {
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if let button = item.button {
                button.image = Self.menuBarIcon()
                button.imageScaling = .scaleProportionallyDown
                button.toolTip = "Morrow"
                button.target = self
                button.action = #selector(handleStatusButtonClick(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
            statusItem = item
        }
    }

    /// Menu-bar art is a *template* image by macOS convention (#313): alpha-only
    /// artwork that AppKit tints itself, so it tracks light/dark, the menu bar's
    /// own tint over a wallpaper, and the pressed/highlighted state. The
    /// full-colour app icon can do none of that and reads as a foreign sticker
    /// next to every system item.
    ///
    /// The mark is the island itself — a pill with the mascot's two eyes knocked
    /// out, which still resolves at 18pt where a scaled-down app icon turns to mush.
    static func menuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current else { return false }
            let pill = NSRect(x: 1.5, y: 5, width: 15, height: 8)
            NSColor.black.setFill()
            NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()

            ctx.saveGraphicsState()
            ctx.compositingOperation = .destinationOut
            let eye = CGFloat(2.6)
            for dx in [-3.7, 1.1] as [CGFloat] {
                NSBezierPath(ovalIn: NSRect(
                    x: pill.midX + dx,
                    y: pill.midY - eye / 2,
                    width: eye,
                    height: eye
                )).fill()
            }
            ctx.restoreGraphicsState()
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - Click & Popover Lifecycle

    static let popoverWidth: CGFloat = 296

    static func measurePopoverHeight(for view: StatusMenuPopoverView) -> CGFloat {
        let hostingView = NSHostingView(rootView: view)
        hostingView.sizingOptions = [.intrinsicContentSize]
        hostingView.layoutSubtreeIfNeeded()
        return ceil(hostingView.fittingSize.height)
    }

    static func popoverFrame(
        buttonRect: NSRect,
        panelSize: NSSize,
        visibleFrame: NSRect,
        gap: CGFloat = 6,
        edgePadding: CGFloat = 8
    ) -> NSRect {
        let topY = buttonRect.minY - gap
        let idealX = buttonRect.midX - panelSize.width / 2
        let minX = visibleFrame.minX + edgePadding
        let maxX = max(minX, visibleFrame.maxX - panelSize.width - edgePadding)
        let clampedX = min(max(idealX, minX), maxX)
        return NSRect(
            x: clampedX,
            y: topY - panelSize.height,
            width: panelSize.width,
            height: panelSize.height
        )
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isContextClick = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)

        if isContextClick {
            closePopover(animated: false)
            statusItem?.menu = menu
            sender.performClick(nil)
            return
        }

        togglePopover(from: sender)
    }

    private func togglePopover(from button: NSStatusBarButton) {
        let buttonRect = button.window?.convertToScreen(button.convert(button.bounds, to: nil)) ?? .zero
        let visibleFrame = button.window?.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        presentPopover(buttonRect: buttonRect, visibleFrame: visibleFrame)
    }

    var popoverPanelForTesting: NSWindow? { popoverPanel }
    var isClosingPopoverForTesting: Bool { isClosingPopover }

    func openPopoverForTesting() {
        presentPopover(
            buttonRect: NSRect(x: 600, y: 800, width: 24, height: 24),
            visibleFrame: NSRect(x: 0, y: 0, width: 1440, height: 900)
        )
    }

    private func presentPopover(buttonRect: NSRect, visibleFrame: NSRect) {
        guard !isClosingPopover else { return }
        if popoverPanel?.isVisible == true {
            closePopover()
            return
        }

        let popoverView = StatusMenuPopoverView(
            appState: appState,
            onToggleIsland: { [weak self] in
                self?.performToggleIslandEnabled()
            },
            onToggleDisplay: { [weak self] displayID in
                self?.performToggleDisplay(id: displayID)
            },
            onOpenSettings: { [weak self] page in
                self?.closePopover(animated: false)
                SettingsWindowController.shared.show(page: page)
            },
            onCheckForUpdates: { [weak self] in
                self?.closePopover(animated: false)
                self?.performCheckForUpdates()
            },
            onQuit: { [weak self] in
                self?.closePopover(animated: false)
                NSApp.terminate(nil)
            },
            onContentHeightChange: { [weak self] newHeight in
                DispatchQueue.main.async {
                    self?.resizePopover(toHeight: newHeight)
                }
            }
        )

        let hostingView = NSHostingView(rootView: popoverView)
        hostingView.sizingOptions = [.intrinsicContentSize]
        hostingView.layoutSubtreeIfNeeded()
        let initialHeight = max(120, ceil(hostingView.fittingSize.height))
        hostingView.sizingOptions = []

        let initialSize = NSSize(width: Self.popoverWidth, height: initialHeight)
        let visualEffectView = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialSize))
        visualEffectView.material = .popover
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 14
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.autoresizingMask = [.width, .height]

        hostingView.frame = visualEffectView.bounds
        hostingView.autoresizingMask = [.width, .height]
        visualEffectView.addSubview(hostingView)

        let frame = Self.popoverFrame(
            buttonRect: buttonRect,
            panelSize: initialSize,
            visibleFrame: visibleFrame
        )
        popoverAnchorTopY = frame.maxY

        let startFrame = frame.offsetBy(dx: 0, dy: 6)
        let panel = StatusMenuPanel(
            contentRect: startFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle]
        panel.alphaValue = 0
        popoverPanel = panel
        panel.contentView = visualEffectView
        panel.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = 1
        }

        installEventMonitors()
    }

    private func resizePopover(toHeight rawHeight: CGFloat) {
        guard let panel = popoverPanel, rawHeight > 0 else { return }
        let height = ceil(rawHeight)
        guard abs(panel.frame.height - height) > 0.5 else { return }
        let targetFrame = NSRect(x: panel.frame.minX, y: popoverAnchorTopY - height, width: Self.popoverWidth, height: height)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(targetFrame, display: true)
        }
    }

    func closePopover(animated: Bool = true) {
        removeEventMonitors()
        guard let closingPanel = popoverPanel, !isClosingPopover else { return }
        popoverPanel = nil

        guard animated else {
            closingPanel.orderOut(nil)
            closingPanel.contentView = nil
            return
        }

        isClosingPopover = true
        let token = UUID()
        popoverCloseToken = token
        let exitFrame = closingPanel.frame.offsetBy(dx: 0, dy: 5)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.11
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            closingPanel.animator().setFrame(exitFrame, display: true)
            closingPanel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                self?.finishClosingPopover(closingPanel, token: token)
            }
        })

        // AppKit can skip the animation completion when the window is not in a
        // GUI session. Release the close guard on a fallback path so the popover
        // can still be reopened instead of staying permanently locked.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            self?.finishClosingPopover(closingPanel, token: token)
        }
    }

    private func finishClosingPopover(_ panel: NSWindow, token: UUID) {
        guard popoverCloseToken == token else { return }
        popoverCloseToken = nil
        panel.orderOut(nil)
        panel.contentView = nil
        isClosingPopover = false
    }

    private func installEventMonitors() {
        removeEventMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover()
            }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self, let panel = self.popoverPanel else { return event }
            let buttonWindow = self.statusItem?.button?.window
            if event.window !== panel && event.window !== buttonWindow {
                self.closePopover()
            }
            return event
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popoverPanel?.isVisible == true else { return event }
            if event.keyCode == 53 { // Escape
                self.closePopover()
                return nil
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command {
                if event.charactersIgnoringModifiers == "," {
                    self.closePopover(animated: false)
                    SettingsWindowController.shared.show()
                    return nil
                }
                if event.charactersIgnoringModifiers?.lowercased() == "q" {
                    self.closePopover(animated: false)
                    NSApp.terminate(nil)
                    return nil
                }
            }
            return event
        }
    }

    private func removeEventMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    // MARK: - Native Context Menu

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        statusHeaderItem = headerItem

        menu.addItem(.separator())

        let toggleItem = NSMenuItem(
            title: L10n.shared["island_enabled"],
            action: #selector(toggleIslandEnabled),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)
        toggleIslandItem = toggleItem

        let displaysItem = NSMenuItem(
            title: L10n.shared["displays_section"],
            action: nil,
            keyEquivalent: ""
        )
        displaysItem.image = NSImage(systemSymbolName: "display.2", accessibilityDescription: nil)
        displaysItem.submenu = NSMenu()
        menu.addItem(displaysItem)
        displaysMenuItem = displaysItem

        let appearanceItem = NSMenuItem(
            title: L10n.shared["appearance"],
            action: nil,
            keyEquivalent: ""
        )
        appearanceItem.image = NSImage(systemSymbolName: "paintbrush", accessibilityDescription: nil)
        appearanceItem.submenu = NSMenu()
        menu.addItem(appearanceItem)
        appearanceMenuItem = appearanceItem

        let soundMenuItem = NSMenuItem(
            title: L10n.shared["sound"],
            action: #selector(toggleSoundEnabled),
            keyEquivalent: ""
        )
        soundMenuItem.target = self
        menu.addItem(soundMenuItem)
        soundItem = soundMenuItem

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: L10n.shared["settings_ellipsis"],
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)
        self.settingsItem = settingsItem

        let updatesItem = NSMenuItem(
            title: L10n.shared["check_for_updates"],
            action: #selector(checkForUpdates),
            keyEquivalent: ""
        )
        updatesItem.target = self
        updatesItem.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        menu.addItem(updatesItem)
        checkUpdatesItem = updatesItem

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.shared["quit"],
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        menu.addItem(quitItem)
        self.quitItem = quitItem

        menuNeedsUpdate(menu)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let displays = displaysProvider()
        let configs = SettingsManager.shared.displayConfigurations(for: displays)
        let active = isIslandEffectivelyActive(displays: displays)

        statusHeaderItem?.title = statusHeaderText(displays: displays)

        toggleIslandItem?.title = L10n.shared["island_enabled"]
        toggleIslandItem?.state = active ? .on : .off
        toggleIslandItem?.image = NSImage(
            systemSymbolName: active ? "macwindow" : "eye.slash",
            accessibilityDescription: nil
        )

        displaysMenuItem?.title = L10n.shared["displays_section"]
        displaysMenuItem?.isHidden = displays.count <= 1
        if let displaysSubmenu = displaysMenuItem?.submenu {
            displaysSubmenu.removeAllItems()
            for display in displays {
                let config = configs[display.id]
                    ?? DisplayDescriptor.defaultConfiguration(hasNotch: display.hasNotch, enabled: false)
                let modeLabel = config.displayMode == .notch
                    ? L10n.shared["display_mode_notch"]
                    : L10n.shared["display_mode_dynamic_island"]
                let item = NSMenuItem(
                    title: "\(display.name) · \(modeLabel)",
                    action: #selector(toggleDisplayEnabled(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = display.id
                item.state = config.enabled ? .on : .off
                displaysSubmenu.addItem(item)
            }
        }

        let currentThemeRaw = UserDefaults.standard.string(forKey: SettingsKey.islandUITheme)
            ?? SettingsDefaults.islandUITheme
        let currentTheme = IslandUITheme(rawValue: currentThemeRaw) ?? .pixel
        appearanceMenuItem?.title = L10n.shared["appearance"]
        if let appearanceSubmenu = appearanceMenuItem?.submenu {
            appearanceSubmenu.removeAllItems()
            for theme in [IslandUITheme.modern, IslandUITheme.pixel] {
                let item = NSMenuItem(
                    title: theme.title,
                    action: #selector(selectUITheme(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = theme.rawValue
                item.state = (theme == currentTheme) ? .on : .off
                appearanceSubmenu.addItem(item)
            }
        }

        let isSoundOn = UserDefaults.standard.bool(forKey: SettingsKey.soundEnabled)
        soundItem?.title = L10n.shared["sound"]
        soundItem?.state = isSoundOn ? .on : .off
        soundItem?.image = NSImage(
            systemSymbolName: isSoundOn ? "speaker.wave.2" : "speaker.slash",
            accessibilityDescription: nil
        )

        settingsItem?.title = L10n.shared["settings_ellipsis"]
        checkUpdatesItem?.title = L10n.shared["check_for_updates"]
        quitItem?.title = L10n.shared["quit"]
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem?.menu = nil
    }

    // MARK: - Actions & Testable Helpers

    func statusHeaderText(displays: [DisplayDescriptor]) -> String {
        let configs = SettingsManager.shared.displayConfigurations(for: displays)
        let summary = DisplaySettingsSummaryFormatter.summary(
            islandEnabled: SettingsManager.shared.islandEnabled,
            displays: displays,
            configs: configs,
            l10n: L10n.shared
        )
        var text = "Morrow v\(AppVersion.current) · \(summary)"
        if let count = appState?.sessions.count, count > 0 {
            text += " · \(count) \(L10n.shared["n_sessions"])"
        }
        return text
    }

    @objc func toggleIslandEnabled() {
        Task { @MainActor in
            self.performToggleIslandEnabled()
        }
    }

    func performToggleIslandEnabled() {
        let displays = displaysProvider()
        if isIslandEffectivelyActive(displays: displays) {
            SettingsManager.shared.islandEnabled = false
        } else {
            SettingsManager.shared.restoreIslandIfAllDisplaysOff(displays: displays)
        }
    }

    @objc private func toggleDisplayEnabled(_ sender: NSMenuItem) {
        guard let displayID = sender.representedObject as? String else { return }
        Task { @MainActor in
            self.performToggleDisplay(id: displayID)
        }
    }

    func performToggleDisplay(id displayID: String) {
        let displays = displaysProvider()
        guard let display = displays.first(where: { $0.id == displayID }) else { return }
        var configs = SettingsManager.shared.displayConfigurations(for: displays)
        var target = configs[displayID]
            ?? DisplayDescriptor.defaultConfiguration(hasNotch: display.hasNotch, enabled: false)
        target.enabled.toggle()
        if target.enabled && !SettingsManager.shared.islandEnabled {
            SettingsManager.shared.islandEnabled = true
        }
        configs[displayID] = target
        SettingsManager.shared.setDisplayConfiguration(target, for: displayID, displays: displays)
    }

    @objc private func selectUITheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let theme = IslandUITheme(rawValue: raw) else { return }
        Task { @MainActor in
            self.performSelectUITheme(theme)
        }
    }

    func performSelectUITheme(_ theme: IslandUITheme) {
        UserDefaults.standard.set(theme.rawValue, forKey: SettingsKey.islandUITheme)
    }

    @objc private func toggleSoundEnabled() {
        Task { @MainActor in
            self.performToggleSoundEnabled()
        }
    }

    func performToggleSoundEnabled() {
        let current = UserDefaults.standard.bool(forKey: SettingsKey.soundEnabled)
        UserDefaults.standard.set(!current, forKey: SettingsKey.soundEnabled)
    }

    @objc private func openSettings() {
        Task { @MainActor in
            SettingsWindowController.shared.show()
        }
    }

    @objc private func checkForUpdates() {
        Task { @MainActor in
            self.performCheckForUpdates()
        }
    }

    func performCheckForUpdates() {
        let updater = UpdateChecker.shared
        if updater.isHomebrewInstall || updater.readOnlyInstallReason != nil || !updater.updater.canCheckForUpdates {
            SettingsWindowController.shared.show(page: .about)
        } else {
            updater.checkForUpdates()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
