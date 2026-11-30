import AppKit
import SwiftUI
import XCTest
@testable import Morrow
import MorrowCore

/// #44: with AI Agents switched off the idle notch must still carry the
/// Morrow mascot, and agent sessions must no longer drive the collapsed bar.
@MainActor
final class IdleMascotTests: XCTestCase {
    private let suiteName = "IdleMascotTests"

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        MascotAnimationGate.shared.setPanelVisible(false)
        let suite = UserDefaults(suiteName: suiteName)
        suite?.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() async throws {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        MascotAnimationGate.shared.setPanelVisible(true)
        try await super.tearDown()
    }

    func testAgentsDisabledResolvesToMorrowMascot() {
        XCTAssertEqual(
            IdleMascotSource.resolved(agentsEnabled: false, defaultSource: "codex"),
            IdleMascotSource.morrow
        )
    }

    func testAgentsEnabledKeepsConfiguredIdleMascot() {
        XCTAssertEqual(
            IdleMascotSource.resolved(agentsEnabled: true, defaultSource: "codex"),
            "codex"
        )
        XCTAssertEqual(
            IdleMascotSource.resolved(agentsEnabled: true, defaultSource: "  "),
            SettingsDefaults.defaultSource
        )
        XCTAssertEqual(SettingsDefaults.defaultSource, IdleMascotSource.morrow)
    }

    func testIdleSessionsShowTomoByDefaultWhenNoAgentIsWorking() {
        let state = AppState()
        var session = SessionSnapshot()
        session.source = "gemini"
        session.status = .idle
        session.lastActivity = Date()
        state.sessions["s1"] = session
        state.activeSessionId = "s1"
        state.refreshDerivedState()

        XCTAssertEqual(state.status, .idle)
        XCTAssertEqual(
            IdleMascotSource.resolved(agentsEnabled: true, defaultSource: SettingsDefaults.defaultSource),
            IdleMascotSource.morrow
        )
    }

    func testMorrowMascotDrawsVisiblePixels() throws {
        for source in [IdleMascotSource.morrow, "tomo"] {
            let mascot = MascotView(source: source, status: .idle, size: 27)
                .environment(\.mascotAnimationsActive, false)
                .environment(\.mascotStaticTime, 1.0)
            let image = try XCTUnwrap(OffscreenRender.rasterize(mascot, scale: 2))
            XCTAssertGreaterThan(tomoCoverage(image).opaque, 100, "Tomo (\(source)) must be drawn at 27pt")
        }
    }

    func testTomoIdleExpressionsAnimateDistinctlyInBothThemes() throws {
        let sampleTimes: [(name: String, time: Double)] = [
            ("happy", 0.0),
            ("blink", 1.35),
            ("glanceLeft", 2.8),
            ("glanceRight", 3.6),
            ("wink", 5.8),
        ]
        for theme in [IslandUITheme.modern, IslandUITheme.pixel] {
            let suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            suite.set(theme.rawValue, forKey: SettingsKey.islandUITheme)

            var signatures: [String: [UInt8]] = [:]
            for sample in sampleTimes {
                let mascot = MascotView(source: IdleMascotSource.morrow, status: .idle, size: 27)
                    .environment(\.mascotAnimationsActive, false)
                    .environment(\.mascotStaticTime, sample.time)
                    .defaultAppStorage(suite)
                let image = try XCTUnwrap(OffscreenRender.rasterize(mascot, scale: 3))
                let cov = tomoCoverage(image)
                XCTAssertGreaterThan(cov.opaque, 500, "Tomo must render for \(sample.name) in \(theme)")
                XCTAssertGreaterThan(cov.shell, 200)
                XCTAssertGreaterThan(cov.screen, 100)
                XCTAssertGreaterThan(cov.cyan, 30)
                signatures[sample.name] = cyanPixelSignature(image)
            }

            let uniqueFaces = Set(signatures.values)
            XCTAssertEqual(
                uniqueFaces.count,
                sampleTimes.count,
                "All 5 Tomo standby expressions must produce distinct faces in \(theme)"
            )
        }
    }

    /// Tomo is the #485 choice: both `islandUITheme` finishes must read at the
    /// 20pt size used by the collapsed pill, without any preview backdrop.
    func testTomoDrawsVisiblePixelsAt20PointsInBothThemes() throws {
        let modernImg = try renderTomo(theme: .modern)
        let modern = tomoCoverage(modernImg)
        XCTAssertGreaterThan(modern.opaque, 500, "Tomo must be visible at 20pt in Modern")
        XCTAssertGreaterThan(modern.shell, 200, "Modern's porcelain shell must survive at 20pt")
        XCTAssertGreaterThan(modern.screen, 100, "Modern's dark Dynamic Island screen must survive at 20pt")
        XCTAssertGreaterThan(modern.cyan, 40, "Modern's cyan face must survive at 20pt")

        let pixelImg = try renderTomo(theme: .pixel)
        let pixel = tomoCoverage(pixelImg)
        XCTAssertGreaterThan(pixel.opaque, 500, "Tomo must be visible at 20pt in Pixel")
        XCTAssertGreaterThan(pixel.shell, 200, "Pixel's 16-bit silver shell must survive at 20pt")
        XCTAssertGreaterThan(pixel.screen, 100, "Pixel's black CRT screen must survive at 20pt")
        XCTAssertGreaterThan(pixel.cyan, 30, "Pixel's cyan face must survive at 20pt")

        XCTAssertNotEqual(
            pixelAlphaSignature(modernImg),
            pixelAlphaSignature(pixelImg),
            "Modern and Pixel Tomo renders must remain visually distinct"
        )

        XCTAssertTrue(modern.cornerAlpha.allSatisfy { $0 <= 16 }
                      && pixel.cornerAlpha.allSatisfy { $0 <= 16 },
                      "no dark preview backing rect may be drawn")
    }

    func testMenuBarIconRenders18ptTemplateInBothThemes() throws {
        let modern = StatusItemController.menuBarIcon(theme: .modern)
        let pixel = StatusItemController.menuBarIcon(theme: .pixel)

        XCTAssertTrue(modern.isTemplate)
        XCTAssertTrue(pixel.isTemplate)
        XCTAssertEqual(modern.size, NSSize(width: 18, height: 18))
        XCTAssertEqual(pixel.size, NSSize(width: 18, height: 18))

        let modernCG = try XCTUnwrap(modern.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let pixelCG = try XCTUnwrap(pixel.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertGreaterThan(tomoCoverage(modernCG).opaque, 50)
        XCTAssertGreaterThan(tomoCoverage(pixelCG).opaque, 50)
        XCTAssertNotEqual(
            pixelAlphaSignature(modernCG),
            pixelAlphaSignature(pixelCG),
            "Modern and Pixel menu bar icons must have distinct silhouettes"
        )
    }

    func testStatusItemCurrentThemeReadsDefaultsAndFallsBack() throws {
        let suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        XCTAssertEqual(
            StatusItemController.currentTheme(defaults: suite),
            IslandUITheme(rawValue: SettingsDefaults.islandUITheme) ?? .pixel
        )
        suite.set(IslandUITheme.modern.rawValue, forKey: SettingsKey.islandUITheme)
        XCTAssertEqual(StatusItemController.currentTheme(defaults: suite), .modern)
        suite.set(IslandUITheme.pixel.rawValue, forKey: SettingsKey.islandUITheme)
        XCTAssertEqual(StatusItemController.currentTheme(defaults: suite), .pixel)
    }

    func testDockAppIconRenders256ptTomoWithFaceAndPaddingInBothThemes() throws {
        let modernIcon = SettingsWindowController.appIcon(for: .modern)
        let pixelIcon = SettingsWindowController.appIcon(for: .pixel)
        XCTAssertEqual(modernIcon.size, NSSize(width: 256, height: 256))
        XCTAssertEqual(pixelIcon.size, NSSize(width: 256, height: 256))

        let modernCG = try XCTUnwrap(modernIcon.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let pixelCG = try XCTUnwrap(pixelIcon.cgImage(forProposedRect: nil, context: nil, hints: nil))

        for (name, cov) in [("modern", tomoCoverage(modernCG)), ("pixel", tomoCoverage(pixelCG))] {
            XCTAssertGreaterThan(cov.opaque, 10_000, "\(name) Dock icon must be visible")
            XCTAssertGreaterThan(cov.shell, 2_000, "\(name) Dock icon must draw Tomo's shell")
            XCTAssertGreaterThan(cov.screen, 1_000, "\(name) Dock icon must draw Tomo's screen")
            XCTAssertGreaterThan(cov.cyan, 150, "\(name) Dock icon must draw Tomo's cyan face")
            XCTAssertTrue(cov.cornerAlpha.allSatisfy { $0 <= 16 }, "\(name) Dock icon corners must be transparent")
        }

        // Standard macOS icon outer padding: (10, 10) must remain transparent in both themes.
        XCTAssertLessThanOrEqual(alphaAt(modernCG, x: 10, y: 10), 16)
        XCTAssertLessThanOrEqual(alphaAt(pixelCG, x: 10, y: 10), 16)
        XCTAssertNotEqual(pixelAlphaSignature(modernCG), pixelAlphaSignature(pixelCG))
    }

    func testApplyDockIconUpdatesApplicationIconAndDockTile() throws {
        SettingsWindowController.applyDockIcon(for: .pixel)
        let pixelAppIcon = try XCTUnwrap(NSApp.applicationIconImage)
        let pixelTileView = try XCTUnwrap(NSApp.dockTile.contentView as? NSImageView)
        let pixelTileImage = try XCTUnwrap(pixelTileView.image)
        let pixelAppCG = try XCTUnwrap(pixelAppIcon.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let pixelTileCG = try XCTUnwrap(pixelTileImage.cgImage(forProposedRect: nil, context: nil, hints: nil))

        SettingsWindowController.applyDockIcon(for: .modern)
        let modernAppIcon = try XCTUnwrap(NSApp.applicationIconImage)
        let modernTileView = try XCTUnwrap(NSApp.dockTile.contentView as? NSImageView)
        let modernTileImage = try XCTUnwrap(modernTileView.image)
        let modernAppCG = try XCTUnwrap(modernAppIcon.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let modernTileCG = try XCTUnwrap(modernTileImage.cgImage(forProposedRect: nil, context: nil, hints: nil))

        XCTAssertNotEqual(pixelAlphaSignature(pixelAppCG), pixelAlphaSignature(modernAppCG))
        XCTAssertNotEqual(pixelAlphaSignature(pixelTileCG), pixelAlphaSignature(modernTileCG))
    }

    /// Default behaviour stays intact: agents on keeps the configured idle mascot.
    func testAgentsEnabledUsesConfiguredIdleMascot() throws {
        let suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        suite.set(true, forKey: SettingsKey.agentsEnabled)
        suite.set(false, forKey: SettingsKey.hideWhenNoSession)

        let image = try renderPanel(state: AppState(), suite: suite)
        XCTAssertGreaterThan(brightPixels(image), 100)
        try save(image, named: "before-agents-on")
    }

    /// The regression: `hideWhenNoSession` is on and a Claude session is still
    /// tracked, but the agents toggle is off. The notch must show the Morrow
    /// mascot, not an empty bar and not the Claude icon.
    func testAgentsDisabledShowsIdleMascotWithSessionAndHideEnabled() throws {
        let suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        suite.set(false, forKey: SettingsKey.agentsEnabled)
        suite.set(true, forKey: SettingsKey.hideWhenNoSession)

        var session = SessionSnapshot()
        session.source = "claude"
        session.status = .running
        session.lastActivity = Date()
        let state = AppState()
        state.sessions["s1"] = session
        state.activeSessionId = "s1"
        state.refreshDerivedState()

        let withSession = try renderPanel(state: state, suite: suite)
        XCTAssertGreaterThan(brightPixels(withSession), 100,
                             "idle notch must keep the Morrow mascot when agents are off")
        try save(withSession, named: "after-agents-off")

        let empty = try renderPanel(state: AppState(), suite: suite)
        XCTAssertEqual(brightPixels(withSession), brightPixels(empty),
                       "hidden agent sessions must not change the idle notch")
    }

    private func save(_ image: CGImage, named name: String) throws {
        guard let dir = ProcessInfo.processInfo.environment["MORROW_IDLE_SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try OffscreenRender.writePNG(image, to: folder.appendingPathComponent("\(name).png").path)
    }

    private func renderPanel(state: AppState, suite: UserDefaults) throws -> CGImage {
        let panel = NotchPanelView(
            appState: state,
            hasNotch: true,
            notchHeight: 32,
            notchW: 185,
            screenWidth: 1512
        )
        .environment(\.mascotAnimationsActive, false)
        .environment(\.mascotStaticTime, 5.2)
        .defaultAppStorage(suite)
        return try OffscreenRender.hosted(panel, size: CGSize(width: 400, height: 64), scale: 2)
    }

    /// Renders the 20pt idle mascot under a given `islandUITheme` value.
    private func renderTomo(theme: IslandUITheme) throws -> CGImage {
        let suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        suite.set(theme.rawValue, forKey: SettingsKey.islandUITheme)
        let mascot = MascotView(source: IdleMascotSource.morrow, status: .idle, size: 20)
            .environment(\.mascotAnimationsActive, false)
            .environment(\.mascotStaticTime, 1.0)
            .defaultAppStorage(suite)
        return try XCTUnwrap(OffscreenRender.rasterize(mascot, scale: 4))
    }

    /// Opaque coverage, porcelain/silver shell, dark screen, cyan face and corner alphas.
    private func tomoCoverage(_ image: CGImage)
        -> (opaque: Int, shell: Int, screen: Int, cyan: Int, cornerAlpha: [Int]) {
        let width = image.width, height = image.height
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return (0, 0, 0, 0, []) }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var opaque = 0, shell = 0, screen = 0, cyan = 0
        for offset in stride(from: 0, to: width * height * 4, by: 4) {
            let alpha = Int(pixels[offset + 3])
            guard alpha > 16 else { continue }
            opaque += 1
            let red = Int(pixels[offset])
            let green = Int(pixels[offset + 1])
            let blue = Int(pixels[offset + 2])
            if red > 140, green > 155, blue > 180 { shell += 1 }
            if red < 35, green < 40, blue < 60 { screen += 1 }
            if (130...200).contains(red), green > 215, blue > 235 { cyan += 1 }
        }
        let corners = [(0, 0), (width - 1, 0), (0, height - 1), (width - 1, height - 1)]
        let cornerAlpha = corners.map { x, y in Int(pixels[(y * width + x) * 4 + 3]) }
        return (opaque, shell, screen, cyan, cornerAlpha)
    }

    private func alphaAt(_ image: CGImage, x: Int, y: Int) -> Int {
        let width = image.width, height = image.height
        guard x >= 0, x < width, y >= 0, y < height,
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ), let data = context.data else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        return Int(pixels[(y * width + x) * 4 + 3])
    }

    private func cyanPixelSignature(_ image: CGImage) -> [UInt8] {
        let width = image.width, height = image.height
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var sig: [UInt8] = []
        sig.reserveCapacity(width * height)
        for offset in stride(from: 0, to: width * height * 4, by: 4) {
            let alpha = Int(pixels[offset + 3])
            let red = Int(pixels[offset])
            let green = Int(pixels[offset + 1])
            let blue = Int(pixels[offset + 2])
            let isCyan = alpha > 16 && (130...200).contains(red) && green > 215 && blue > 235
            sig.append(isCyan ? 1 : 0)
        }
        return sig
    }

    private func pixelAlphaSignature(_ image: CGImage) -> [UInt8] {
        let width = image.width, height = image.height
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        return stride(from: 3, to: width * height * 4, by: 4).map { pixels[$0] > 128 ? 1 : 0 }
    }

    /// The notch shell is black; Lumen's cyan accents read even at idle opacity.
    private func brightPixels(_ image: CGImage) -> Int {
        let width = image.width, height = image.height
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var count = 0
        for offset in stride(from: 0, to: width * height * 4, by: 4) {
            let alpha = Int(pixels[offset + 3])
            let red = Int(pixels[offset])
            let green = Int(pixels[offset + 1])
            let blue = Int(pixels[offset + 2])
            if alpha > 16, red > 90, green > 90, blue > 90 { count += 1 }
        }
        return count
    }
}
