import AppKit
import SwiftUI

@MainActor
class SettingsWindowController {
    static let shared = SettingsWindowController()
    static let selectPageNotification = Notification.Name("MorrowSelectSettingsPage")
    private var window: NSWindow?
    weak var appState: AppState?

    private var closeObserver: NSObjectProtocol?

    private func clearCloseObserver() {
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
            self.closeObserver = nil
        }
    }

    func show(page: SettingsPage? = nil) {
        // Switch to regular activation policy so the window can receive focus
        NSApp.setActivationPolicy(.regular)
        // Use the theme-appropriate app icon so Dock & ⌘Tab match the user's UI theme.
        let theme = StatusItemController.currentTheme()
        Self.applyDockIcon(for: theme)
        DispatchQueue.main.async {
            Self.applyDockIcon(for: StatusItemController.currentTheme())
        }

        if let window = window {
            if let page {
                NotificationCenter.default.post(name: Self.selectPageNotification, object: page)
            }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenSize = screen?.frame.size ?? NSSize(width: 1440, height: 900)
        let window = Self.makeWindow(
            appState: appState,
            screenSize: screenSize,
            initialPage: page ?? .general
        )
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
                    Self.applyDockIcon(for: StatusItemController.currentTheme())
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        Self.applyDockIcon(for: StatusItemController.currentTheme())
                    }
                }
            }
        }

        self.window = window
    }

    static func makeWindow(
        appState: AppState?,
        screenSize: NSSize,
        initialPage: SettingsPage = .general
    ) -> NSWindow {
        let settingsView = SettingsView(appState: appState, initialPage: initialPage)
        let hostingView = NSHostingView(rootView: settingsView)

        let winW = min(660, screenSize.width * 0.5)
        let winH = min(540, screenSize.height * 0.6)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: winW, height: winH),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titleVisibility = .visible
        window.title = L10n.shared["settings_title"]
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = .windowBackgroundColor
        window.contentView = hostingView
        window.contentMinSize = NSSize(
            width: min(560, screenSize.width * 0.4),
            height: min(420, screenSize.height * 0.4)
        )
        window.center()
        window.isReleasedWhenClosed = false
        return window
    }

    static func bundleAppIcon() -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        image.size = NSSize(width: 256, height: 256)
        return image
    }

    static func appIcon(for theme: IslandUITheme) -> NSImage {
        switch theme {
        case .modern:
            return modernAppIcon()
        case .pixel:
            return pixelAppIcon()
        }
    }

    static func applyDockIcon(for theme: IslandUITheme) {
        let icon = appIcon(for: theme)
        NSApp.applicationIconImage = icon
        let tileSize = NSApp.dockTile.size
        let frameSize = (tileSize.width > 0 && tileSize.height > 0)
            ? tileSize
            : NSSize(width: 128, height: 128)
        let imageView = NSImageView(frame: NSRect(origin: .zero, size: frameSize))
        imageView.image = icon
        imageView.imageScaling = .scaleProportionallyUpOrDown
        NSApp.dockTile.contentView = imageView
        NSApp.dockTile.display()
    }

    /// Crisp 256×256 Modern Tomo icon for Dock / ⌘Tab when `islandUITheme == .modern`.
    static func modernAppIcon() -> NSImage {
        let size = NSSize(width: 256, height: 256)
        return NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!

            func cg(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
                NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a).cgColor
            }
            func fillGrad(_ path: CGPath, _ stops: [(CGFloat, CGColor)], _ start: CGPoint, _ end: CGPoint) {
                let colors = stops.map(\.1) as CFArray
                let locs = stops.map(\.0)
                let grad = CGGradient(colorsSpace: cs, colors: colors, locations: locs)!
                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()
                ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                ctx.restoreGState()
            }

            // Standard macOS squircle: 206×206 centered with 25px margin on all sides
            let sq = CGPath(roundedRect: CGRect(x: 25, y: 25, width: 206, height: 206), cornerWidth: 46.25, cornerHeight: 46.25, transform: nil)
            fillGrad(sq, [(0, cg(13, 17, 30)), (1, cg(26, 34, 58))], CGPoint(x: 128, y: 25), CGPoint(x: 128, y: 231))

            ctx.saveGState()
            ctx.addPath(sq)
            ctx.clip()

            // Radial cyan-indigo halo
            let haloGrad = CGGradient(
                colorsSpace: cs,
                colors: [cg(125, 211, 252, 0.26), cg(108, 123, 255, 0.12), cg(13, 17, 30, 0)] as CFArray,
                locations: [0, 0.55, 1]
            )!
            ctx.drawRadialGradient(haloGrad, startCenter: CGPoint(x: 128, y: 128), startRadius: 0, endCenter: CGPoint(x: 128, y: 128), endRadius: 96, options: [])

            // Tactile indigo side nubs
            ctx.setFillColor(cg(108, 123, 255))
            for nubX in [47.5, 198.0] as [CGFloat] {
                ctx.addPath(CGPath(roundedRect: CGRect(x: nubX, y: 111.5, width: 10.5, height: 28), cornerWidth: 5.25, cornerHeight: 5.25, transform: nil))
                ctx.fillPath()
            }

            // Porcelain pocket shell with soft drop shadow
            let shell = CGPath(roundedRect: CGRect(x: 54.5, y: 61, width: 147, height: 134), cornerWidth: 37, cornerHeight: 37, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 10, color: cg(3, 5, 12, 0.72))
            ctx.addPath(shell)
            ctx.setFillColor(cg(241, 245, 249))
            ctx.fillPath()
            ctx.restoreGState()

            fillGrad(shell, [(0, cg(241, 245, 249)), (0.65, cg(203, 213, 225)), (1, cg(148, 163, 248))], CGPoint(x: 128, y: 61), CGPoint(x: 128, y: 195))

            // Warm dawn top LED + halo
            ctx.setFillColor(cg(255, 226, 154, 0.30))
            ctx.fillEllipse(in: CGRect(x: 128 - 6.5, y: 74.5 - 6.5, width: 13, height: 13))
            ctx.setFillColor(cg(255, 226, 154))
            ctx.fillEllipse(in: CGRect(x: 128 - 4.0, y: 74.5 - 4.0, width: 8, height: 8))

            // Glossy dark Dynamic Island screen
            let screen = CGPath(roundedRect: CGRect(x: 70.5, y: 85.5, width: 115, height: 79), cornerWidth: 24, cornerHeight: 24, transform: nil)
            fillGrad(screen, [(0, cg(8, 11, 20)), (1, cg(18, 24, 44))], CGPoint(x: 128, y: 85.5), CGPoint(x: 128, y: 164.5))
            ctx.addPath(screen)
            ctx.setStrokeColor(cg(125, 211, 252, 0.42))
            ctx.setLineWidth(1.0)
            ctx.strokePath()

            // Glowing cyan ^ ‿ ^ face (halo pass + crisp core pass)
            let face = CGMutablePath()
            face.move(to: CGPoint(x: 93.5, y: 121.5))
            face.addQuadCurve(to: CGPoint(x: 111.0, y: 121.5), control: CGPoint(x: 102.25, y: 108.0))
            face.move(to: CGPoint(x: 145.0, y: 121.5))
            face.addQuadCurve(to: CGPoint(x: 162.5, y: 121.5), control: CGPoint(x: 153.75, y: 108.0))
            face.move(to: CGPoint(x: 113.5, y: 138.0))
            face.addQuadCurve(to: CGPoint(x: 142.5, y: 138.0), control: CGPoint(x: 128.0, y: 151.0))

            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(face)
            ctx.setStrokeColor(cg(125, 211, 252, 0.28))
            ctx.setLineWidth(8.5)
            ctx.strokePath()

            ctx.addPath(face)
            ctx.setStrokeColor(cg(165, 236, 255))
            ctx.setLineWidth(5.2)
            ctx.strokePath()

            // Three subtle indigo chin dots
            ctx.setFillColor(cg(108, 123, 255, 0.55))
            for cx in [117.0, 128.0, 139.0] as [CGFloat] {
                ctx.fillEllipse(in: CGRect(x: cx - 2.5, y: 178 - 2.5, width: 5, height: 5))
            }

            ctx.restoreGState()

            // Subtle top specular squircle rim
            let rim = CGPath(roundedRect: CGRect(x: 25.5, y: 25.5, width: 205, height: 205), cornerWidth: 45.75, cornerHeight: 45.75, transform: nil)
            ctx.addPath(rim)
            ctx.setLineWidth(1.0)
            ctx.replacePathWithStrokedPath()
            fillGrad(ctx.path!, [(0, cg(255, 255, 255, 0.24)), (0.4, cg(125, 211, 252, 0.10)), (1, cg(255, 255, 255, 0.04))], CGPoint(x: 128, y: 25), CGPoint(x: 128, y: 231))

            return true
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
            for cx in [6, 9, 12] {
                fill(px + cx, py + 14, 2, 1, indigo)
            }
            return true
        }
        return image
    }
}
