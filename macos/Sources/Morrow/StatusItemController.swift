import AppKit
import MorrowCore

extension UserDefaults {
    @objc dynamic var hideWhenNoSession: Bool {
        bool(forKey: SettingsKey.hideWhenNoSession)
    }

    @objc dynamic var islandUITheme: String? {
        string(forKey: SettingsKey.islandUITheme)
    }
}

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    static let shared = StatusItemController()

    private var statusItem: NSStatusItem?
    private var observation: NSKeyValueObservation?
    private var themeObservation: NSKeyValueObservation?
    private var toggleIslandItem: NSMenuItem?
    private var settingsItem: NSMenuItem?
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
        syncVisibility()
        observation = UserDefaults.standard.observe(
            \.hideWhenNoSession, options: [.new]
        ) { [weak self] _, _ in
            Task { @MainActor in self?.syncVisibility() }
        }
        themeObservation = UserDefaults.standard.observe(
            \.islandUITheme, options: [.new]
        ) { [weak self] _, _ in
            Task { @MainActor in self?.syncThemeIcons() }
        }
    }

    private func syncVisibility() {
        showStatusItem()
    }

    private func syncThemeIcons() {
        let theme = Self.currentTheme()
        statusItem?.button?.image = Self.menuBarIcon(theme: theme)
        NSApp.applicationIconImage = SettingsWindowController.appIcon(for: theme)
    }

    private func showStatusItem() {
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let theme = Self.currentTheme()
            if let button = item.button {
                button.image = Self.menuBarIcon(theme: theme)
                button.imageScaling = .scaleProportionallyDown
                button.toolTip = "Morrow"
            }
            NSApp.applicationIconImage = SettingsWindowController.appIcon(for: theme)
            item.menu = menu
            statusItem = item
        }
    }

    static func currentTheme(defaults: UserDefaults = .standard) -> IslandUITheme {
        let raw = defaults.string(forKey: SettingsKey.islandUITheme) ?? SettingsDefaults.islandUITheme
        return IslandUITheme(rawValue: raw) ?? .pixel
    }

    /// Menu-bar art is a *template* image by macOS convention (#313): alpha-only
    /// artwork that AppKit tints itself, so it tracks light/dark, the menu bar's
    /// own tint over a wallpaper, and the pressed/highlighted state.
    ///
    /// Renders **Tomo** (#485) as an 18pt template silhouette in either
    /// `.modern` (smooth pocket shell + Dynamic Island screen + `^ ‿ ^` face)
    /// or `.pixel` (crisp 16-bit stepped shell + square CRT screen + pixel face).
    static func menuBarIcon() -> NSImage {
        menuBarIcon(theme: currentTheme())
    }

    static func menuBarIcon(theme: IslandUITheme) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current else { return false }
            NSColor.black.setFill()
            NSColor.black.setStroke()

            switch theme {
            case .modern:
                let shell = NSRect(x: 2.2, y: 2.2, width: 13.6, height: 13.6)
                NSBezierPath(roundedRect: shell, xRadius: 3.4, yRadius: 3.4).fill()

                for nubX in [1.0, 15.8] as [CGFloat] {
                    NSBezierPath(
                        roundedRect: NSRect(x: nubX, y: 7.0, width: 1.2, height: 4.0),
                        xRadius: 0.6,
                        yRadius: 0.6
                    ).fill()
                }

                ctx.saveGraphicsState()
                ctx.compositingOperation = .destinationOut
                let screen = NSRect(x: 4.2, y: 5.4, width: 9.6, height: 7.2)
                NSBezierPath(roundedRect: screen, xRadius: 1.8, yRadius: 1.8).fill()
                ctx.restoreGraphicsState()

                for (x1, x2) in [(5.6, 8.0), (10.0, 12.4)] as [(CGFloat, CGFloat)] {
                    let eye = NSBezierPath()
                    eye.lineWidth = 1.35
                    eye.lineCapStyle = .round
                    eye.lineJoinStyle = .round
                    eye.move(to: NSPoint(x: x1, y: 9.2))
                    eye.line(to: NSPoint(x: (x1 + x2) / 2, y: 10.7))
                    eye.line(to: NSPoint(x: x2, y: 9.2))
                    eye.stroke()
                }

                let smile = NSBezierPath()
                smile.lineWidth = 1.2
                smile.lineCapStyle = .round
                smile.move(to: NSPoint(x: 7.4, y: 7.2))
                smile.curve(
                    to: NSPoint(x: 10.6, y: 7.2),
                    controlPoint1: NSPoint(x: 8.5, y: 6.2),
                    controlPoint2: NSPoint(x: 9.5, y: 6.2)
                )
                smile.stroke()

            case .pixel:
                // Stepped 16-bit pocket shell with 1px corner cutouts & side nubs
                NSBezierPath(rect: NSRect(x: 3, y: 2, width: 12, height: 14)).fill()
                NSBezierPath(rect: NSRect(x: 2, y: 3, width: 14, height: 12)).fill()
                NSBezierPath(rect: NSRect(x: 1, y: 7, width: 1, height: 4)).fill()
                NSBezierPath(rect: NSRect(x: 16, y: 7, width: 1, height: 4)).fill()

                // Square CRT screen knocked out
                ctx.saveGraphicsState()
                ctx.compositingOperation = .destinationOut
                NSBezierPath(rect: NSRect(x: 4, y: 5, width: 10, height: 8)).fill()
                ctx.restoreGraphicsState()

                // Pixel ^ ^ eyes and 2px smile
                for (px, py) in [(6, 9), (7, 10), (8, 9), (10, 9), (11, 10), (12, 9), (8, 6), (9, 6)] {
                    NSBezierPath(rect: NSRect(x: px, y: py, width: 1, height: 1)).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private func hideStatusItem() {
        guard let statusItem else { return }
        NSStatusBar.system.removeStatusItem(statusItem)
        self.statusItem = nil
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let toggleItem = NSMenuItem(
            title: L10n.shared["island_enabled"],
            action: #selector(toggleIslandEnabled),
            keyEquivalent: ""
        )
        toggleItem.target = self
        toggleItem.state = isIslandEffectivelyActive(displays: displaysProvider()) ? .on : .off
        menu.addItem(toggleItem)
        toggleIslandItem = toggleItem

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: L10n.shared["settings_ellipsis"],
            action: #selector(openSettings),
            keyEquivalent: ""
        )
        settingsItem.target = self
        menu.addItem(settingsItem)
        self.settingsItem = settingsItem

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.shared["quit"],
            action: #selector(quitApp),
            keyEquivalent: ""
        )
        quitItem.target = self
        menu.addItem(quitItem)
        self.quitItem = quitItem

        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        toggleIslandItem?.title = L10n.shared["island_enabled"]
        toggleIslandItem?.state = isIslandEffectivelyActive(displays: displaysProvider()) ? .on : .off
        settingsItem?.title = L10n.shared["settings_ellipsis"]
        quitItem?.title = L10n.shared["quit"]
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

    @objc private func openSettings() {
        Task { @MainActor in
            SettingsWindowController.shared.show()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
