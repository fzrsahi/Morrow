import AppKit
import SwiftUI

@MainActor
class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    weak var appState: AppState?

    private var closeObserver: NSObjectProtocol?

    private func clearCloseObserver() {
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
            self.closeObserver = nil
        }
    }

    func show() {
        // Switch to regular activation policy so the window can receive focus
        NSApp.setActivationPolicy(.regular)
        // Use the theme-appropriate app icon so Dock & ⌘Tab match the user's UI theme.
        NSApp.applicationIconImage = Self.appIcon(for: StatusItemController.currentTheme())

        if let window = window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let settingsView = SettingsView(appState: appState)
        let hostingView = NSHostingView(rootView: settingsView)

        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenW = screen?.frame.width ?? 1440
        let screenH = screen?.frame.height ?? 900
        let winW = min(660, screenW * 0.5)
        let winH = min(540, screenH * 0.6)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: winW, height: winH),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titleVisibility = .visible
        window.title = L10n.shared["settings_title"]
        window.backgroundColor = .windowBackgroundColor
        window.contentView = hostingView
        window.contentMinSize = NSSize(width: min(560, screenW * 0.4), height: min(420, screenH * 0.4))
        window.toolbar = nil
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        // Revert to accessory policy after close without hiding the entire app.
        // Hiding here causes the panel to blink even though only the settings
        // window is being dismissed.
        clearCloseObserver()
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.window = nil
                self?.clearCloseObserver()
                DispatchQueue.main.async {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }

        self.window = window
    }

    static func bundleAppIcon() -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        image.size = NSSize(width: 256, height: 256)
        return image
    }

    static func appIcon(for theme: IslandUITheme) -> NSImage {
        switch theme {
        case .modern:
            return bundleAppIcon()
        case .pixel:
            return pixelAppIcon()
        }
    }

    /// Crisp 256×256 16-bit Pixel Tomo icon for Dock / ⌘Tab when `islandUITheme == .pixel`.
    static func pixelAppIcon() -> NSImage {
        let size = NSSize(width: 256, height: 256)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setShouldAntialias(false)

            let unit: CGFloat = 7.5
            let ox: CGFloat = 23.0
            let oy: CGFloat = 23.0

            func fill(_ gx: Int, _ gy: Int, _ gw: Int, _ gh: Int, _ color: NSColor) {
                color.setFill()
                NSRect(
                    x: ox + CGFloat(gx) * unit,
                    y: oy + CGFloat(gy) * unit,
                    width: CGFloat(gw) * unit,
                    height: CGFloat(gh) * unit
                ).fill()
            }

            let bgTop = NSColor(srgbRed: 13 / 255, green: 17 / 255, blue: 30 / 255, alpha: 1)
            let bgBot = NSColor(srgbRed: 26 / 255, green: 34 / 255, blue: 58 / 255, alpha: 1)
            let border = NSColor(srgbRed: 125 / 255, green: 211 / 255, blue: 252 / 255, alpha: 1)
            let indigo = NSColor(srgbRed: 82 / 255, green: 100 / 255, blue: 232 / 255, alpha: 1)
            let white = NSColor.white
            let silver = NSColor(srgbRed: 226 / 255, green: 232 / 255, blue: 240 / 255, alpha: 1)
            let bevel = NSColor(srgbRed: 148 / 255, green: 163 / 255, blue: 184 / 255, alpha: 1)
            let led = NSColor(srgbRed: 1, green: 226 / 255, blue: 154 / 255, alpha: 1)
            let screen = NSColor(srgbRed: 8 / 255, green: 11 / 255, blue: 20 / 255, alpha: 1)
            let cyan = NSColor(srgbRed: 155 / 255, green: 233 / 255, blue: 245 / 255, alpha: 1)

            // 28×28 stepped pixel squircle
            for y in 0..<28 {
                for x in 0..<28 {
                    let dx = min(x, 27 - x)
                    let dy = min(y, 27 - y)
                    if dx + dy < 3 { continue }
                    let c = (dx == 0 || dy == 0 || dx + dy == 3) ? border : (y < 14 ? bgTop : bgBot)
                    fill(x, y, 1, 1, c)
                }
            }

            // Tomo 16-bit handheld centered at (4, 4)
            let px = 4, py = 4
            fill(px + 1, py + 8, 2, 4, indigo)
            fill(px + 17, py + 8, 2, 4, indigo)
            fill(px + 4, py + 3, 12, 1, white)
            fill(px + 3, py + 4, 14, 12, silver)
            fill(px + 4, py + 16, 12, 1, bevel)
            fill(px + 3, py + 4, 1, 12, bevel)
            fill(px + 16, py + 4, 1, 12, bevel)
            fill(px + 9, py + 4, 2, 1, led)
            fill(px + 5, py + 6, 10, 7, screen)

            for (ex, ey) in [
                (6, 9), (7, 8), (8, 9),
                (11, 9), (12, 8), (13, 9),
                (8, 11), (9, 12), (10, 12), (11, 11),
            ] {
                fill(px + ex, py + ey, 1, 1, cyan)
            }
            for cx in [7, 10, 12] {
                fill(px + cx, py + 15, 1, 1, indigo)
            }
            return true
        }
        return image
    }
}
