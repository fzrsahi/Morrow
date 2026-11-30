import AppKit
import SwiftUI
import XCTest
@testable import Morrow
import MorrowCore

@MainActor
final class StatusItemControllerTests: XCTestCase {
    private var sandbox: DefaultsSandbox!

    private let macBook = DisplayDescriptor(
        id: "builtin",
        index: 0,
        name: "Built-in Retina Display",
        width: 1512,
        height: 982,
        hasNotch: true,
        isBuiltin: true,
        isPrimary: true
    )

    private let external27 = DisplayDescriptor(
        id: "EXT-27",
        index: 1,
        name: "Studio Display",
        width: 2560,
        height: 1440,
        hasNotch: false,
        isBuiltin: false,
        isPrimary: false
    )

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        sandbox = DefaultsSandbox(keys: DefaultsSandbox.panelKeys)
        UserDefaults.standard.removeObject(forKey: SettingsKey.islandEnabled)
        UserDefaults.standard.removeObject(forKey: SettingsKey.displayConfigurations)
        UserDefaults.standard.removeObject(forKey: SettingsKey.displayChoice)
        UserDefaults.standard.removeObject(forKey: SettingsKey.islandDisplayMode)
        UserDefaults.standard.removeObject(forKey: SettingsKey.dynamicIslandTopOffset)
        UserDefaults.standard.removeObject(forKey: SettingsKey.islandUITheme)
        UserDefaults.standard.removeObject(forKey: SettingsKey.soundEnabled)
        L10n.shared.language = "en"
    }

    override func tearDown() async throws {
        StatusItemController.shared.displaysProvider = { ScreenDetector.descriptors() }
        StatusItemController.shared.appState = nil
        sandbox?.restore()
        L10n.shared.language = "system"
        try await super.tearDown()
    }

    func testStatusMenuStructureAndShortcuts() throws {
        let controller = StatusItemController.shared
        let display = self.macBook
        controller.displaysProvider = { [display] }
        let menu = controller.statusMenuForTesting
        controller.menuNeedsUpdate(menu)

        let header = try XCTUnwrap(menu.items.first)
        XCTAssertFalse(header.isEnabled)
        XCTAssertTrue(header.title.hasPrefix("Morrow v"))

        let settingsItem = menu.items.first { $0.title == L10n.shared["settings_ellipsis"] }
        XCTAssertEqual(settingsItem?.keyEquivalent, ",")

        let updatesItem = menu.items.first { $0.title == L10n.shared["check_for_updates"] }
        XCTAssertNotNil(updatesItem)

        let quitItem = menu.items.first { $0.title == L10n.shared["quit"] }
        XCTAssertEqual(quitItem?.keyEquivalent, "q")
    }

    func testDisplaysSubmenuVisibilityAndPerDisplayToggle() throws {
        let controller = StatusItemController.shared
        let menu = controller.statusMenuForTesting

        let display = self.macBook
        controller.displaysProvider = { [display] }
        controller.menuNeedsUpdate(menu)
        let displaysItem = try XCTUnwrap(menu.items.first { $0.title == L10n.shared["displays_section"] })
        XCTAssertTrue(displaysItem.isHidden)

        let twoDisplays = [macBook, external27]
        controller.displaysProvider = { twoDisplays }
        SettingsManager.shared.islandEnabled = false
        SettingsManager.shared.setDisplayConfigurations([
            "builtin": DisplayConfiguration(enabled: true, displayMode: .notch, dynamicIslandTopOffset: 10),
            "EXT-27": DisplayConfiguration(enabled: false, displayMode: .dynamicIsland, dynamicIslandTopOffset: 10),
        ], displays: twoDisplays)
        controller.menuNeedsUpdate(menu)

        XCTAssertFalse(displaysItem.isHidden)
        XCTAssertEqual(displaysItem.submenu?.items.count, 2)
        XCTAssertEqual(displaysItem.submenu?.items[0].state, .on)
        XCTAssertEqual(displaysItem.submenu?.items[1].state, .off)

        // Enabling a display while islandEnabled is false should turn islandEnabled back on.
        controller.performToggleDisplay(id: "EXT-27")
        XCTAssertTrue(SettingsManager.shared.islandEnabled)
        XCTAssertEqual(SettingsManager.shared.displayConfigurations(for: twoDisplays)["EXT-27"]?.enabled, true)

        controller.menuNeedsUpdate(menu)
        XCTAssertEqual(displaysItem.submenu?.items[1].state, .on)
    }

    func testAppearanceSubmenuAndSoundToggle() throws {
        let controller = StatusItemController.shared
        let display = self.macBook
        controller.displaysProvider = { [display] }
        let menu = controller.statusMenuForTesting

        controller.performSelectUITheme(.modern)
        XCTAssertEqual(UserDefaults.standard.string(forKey: SettingsKey.islandUITheme), IslandUITheme.modern.rawValue)
        controller.menuNeedsUpdate(menu)

        let appearanceItem = try XCTUnwrap(menu.items.first { $0.title == L10n.shared["appearance"] })
        let modernItem = try XCTUnwrap(appearanceItem.submenu?.items.first { ($0.representedObject as? String) == IslandUITheme.modern.rawValue })
        let pixelItem = try XCTUnwrap(appearanceItem.submenu?.items.first { ($0.representedObject as? String) == IslandUITheme.pixel.rawValue })
        XCTAssertEqual(modernItem.state, .on)
        XCTAssertEqual(pixelItem.state, .off)

        controller.performSelectUITheme(.pixel)
        XCTAssertEqual(UserDefaults.standard.string(forKey: SettingsKey.islandUITheme), IslandUITheme.pixel.rawValue)
        controller.menuNeedsUpdate(menu)
        let updatedModernItem = try XCTUnwrap(appearanceItem.submenu?.items.first { ($0.representedObject as? String) == IslandUITheme.modern.rawValue })
        let updatedPixelItem = try XCTUnwrap(appearanceItem.submenu?.items.first { ($0.representedObject as? String) == IslandUITheme.pixel.rawValue })
        XCTAssertEqual(updatedModernItem.state, .off)
        XCTAssertEqual(updatedPixelItem.state, .on)

        XCTAssertFalse(UserDefaults.standard.bool(forKey: SettingsKey.soundEnabled))
        controller.performToggleSoundEnabled()
        XCTAssertTrue(UserDefaults.standard.bool(forKey: SettingsKey.soundEnabled))
        controller.menuNeedsUpdate(menu)

        let soundItem = try XCTUnwrap(menu.items.first { $0.title == L10n.shared["sound"] })
        XCTAssertEqual(soundItem.state, .on)
    }

    func testStatusHeaderSummaryReflectsIslandState() {
        let controller = StatusItemController.shared
        let displays = [macBook, external27]
        SettingsManager.shared.islandEnabled = true
        SettingsManager.shared.setDisplayConfigurations([
            "builtin": DisplayConfiguration(enabled: true, displayMode: .notch, dynamicIslandTopOffset: 10),
            "EXT-27": DisplayConfiguration(enabled: true, displayMode: .dynamicIsland, dynamicIslandTopOffset: 14),
        ], displays: displays)

        let activeHeader = controller.statusHeaderText(displays: displays)
        XCTAssertTrue(activeHeader.contains("2 Displays"))

        SettingsManager.shared.islandEnabled = false
        let hiddenHeader = controller.statusHeaderText(displays: displays)
        XCTAssertTrue(hiddenHeader.contains(L10n.shared["island_hidden_summary"]))
    }

    func testStatusMenuPopoverViewHostsCleanly() {
        let singleDisplays = [macBook]
        SettingsManager.shared.islandEnabled = true
        SettingsManager.shared.setDisplayConfigurations([
            "builtin": DisplayConfiguration(enabled: true, displayMode: .notch, dynamicIslandTopOffset: 10),
        ], displays: singleDisplays)

        let singleView = StatusMenuPopoverView(
            appState: nil,
            displaysOverride: singleDisplays,
            onToggleIsland: {},
            onToggleDisplay: { _ in },
            onOpenSettings: { _ in },
            onCheckForUpdates: {},
            onQuit: {}
        )
        let height1 = StatusItemController.measurePopoverHeight(for: singleView)
        XCTAssertGreaterThan(height1, 200)

        let twoDisplays = [macBook, external27]
        SettingsManager.shared.setDisplayConfigurations([
            "builtin": DisplayConfiguration(enabled: true, displayMode: .notch, dynamicIslandTopOffset: 10),
            "EXT-27": DisplayConfiguration(enabled: true, displayMode: .dynamicIsland, dynamicIslandTopOffset: 10),
        ], displays: twoDisplays)

        let twoView = StatusMenuPopoverView(
            appState: nil,
            displaysOverride: twoDisplays,
            onToggleIsland: {},
            onToggleDisplay: { _ in },
            onOpenSettings: { _ in },
            onCheckForUpdates: {},
            onQuit: {}
        )
        let height2 = StatusItemController.measurePopoverHeight(for: twoView)
        XCTAssertGreaterThan(height2, height1 + 30)

        // Toggling islandEnabled OFF keeps the exact same height (no ON/OFF jump/flicker).
        SettingsManager.shared.islandEnabled = false
        let height2Hidden = StatusItemController.measurePopoverHeight(for: twoView)
        XCTAssertEqual(height2Hidden, height2)
    }

    func testPopoverFrameAnchorsBelowButtonAndClampsToScreen() {
        let visibleFrame = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let panelSize = NSSize(width: StatusItemController.popoverWidth, height: 250)

        // Centered button
        let centeredButton = NSRect(x: 700, y: 876, width: 30, height: 24)
        let centeredFrame = StatusItemController.popoverFrame(
            buttonRect: centeredButton,
            panelSize: panelSize,
            visibleFrame: visibleFrame
        )
        XCTAssertEqual(centeredFrame.maxY, centeredButton.minY - 6)
        XCTAssertEqual(centeredFrame.midX, centeredButton.midX)
        XCTAssertEqual(centeredFrame.size, panelSize)

        // Right-edge button clamps inside visibleFrame - edgePadding (8)
        let rightButton = NSRect(x: 1410, y: 876, width: 24, height: 24)
        let rightFrame = StatusItemController.popoverFrame(
            buttonRect: rightButton,
            panelSize: panelSize,
            visibleFrame: visibleFrame
        )
        XCTAssertEqual(rightFrame.maxX, visibleFrame.maxX - 8)

        // Left-edge button clamps inside visibleFrame + edgePadding (8)
        let leftButton = NSRect(x: 2, y: 876, width: 24, height: 24)
        let leftFrame = StatusItemController.popoverFrame(
            buttonRect: leftButton,
            panelSize: panelSize,
            visibleFrame: visibleFrame
        )
        XCTAssertEqual(leftFrame.minX, visibleFrame.minX + 8)
    }

    func testSecondOpenDuringClosingAnimationDoesNotCreateSecondPanel() async throws {
        let controller = StatusItemController.shared
        let baselineWindowCount = NSApp.windows.count
        controller.closePopover(animated: false)

        controller.openPopoverForTesting()
        let firstPanel = try XCTUnwrap(controller.popoverPanelForTesting)
        XCTAssertTrue(firstPanel.isVisible)
        XCTAssertEqual(NSApp.windows.count, baselineWindowCount + 1)
        let windowIDsAfterFirstOpen = Set(NSApp.windows.map { ObjectIdentifier($0) })

        controller.closePopover()
        XCTAssertTrue(controller.isClosingPopoverForTesting)
        try await Task.sleep(nanoseconds: 30_000_000)

        controller.openPopoverForTesting()
        XCTAssertNil(controller.popoverPanelForTesting)
        XCTAssertEqual(Set(NSApp.windows.map { ObjectIdentifier($0) }), windowIDsAfterFirstOpen)
        XCTAssertTrue(firstPanel.isVisible)

        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertFalse(controller.isClosingPopoverForTesting)
        XCTAssertFalse(firstPanel.isVisible)

        controller.openPopoverForTesting()
        XCTAssertNotNil(controller.popoverPanelForTesting)
        controller.closePopover(animated: false)
        XCTAssertNil(controller.popoverPanelForTesting)
    }

    func testAppearanceThemeBadgeRendersDistinctPixelAndModernArtwork() throws {
        let pixelImage = try XCTUnwrap(renderBadgeCGImage(for: .pixel))
        let modernImage = try XCTUnwrap(renderBadgeCGImage(for: .modern))

        XCTAssertGreaterThanOrEqual(pixelImage.width, 52)
        XCTAssertGreaterThanOrEqual(pixelImage.height, 52)
        XCTAssertEqual(pixelImage.width, modernImage.width)
        XCTAssertEqual(pixelImage.height, modernImage.height)

        let pixelBytes = try XCTUnwrap(rgbaBytes(from: pixelImage))
        let modernBytes = try XCTUnwrap(rgbaBytes(from: modernImage))
        XCTAssertTrue(pixelBytes.enumerated().contains { $0.offset % 4 == 3 && $0.element > 0 })
        XCTAssertTrue(modernBytes.enumerated().contains { $0.offset % 4 == 3 && $0.element > 0 })
        XCTAssertNotEqual(pixelBytes, modernBytes)
    }

    func testStatusMenuPopoverHeightStableAcrossUIThemes() {
        let displays = [macBook]
        SettingsManager.shared.islandEnabled = true
        SettingsManager.shared.setDisplayConfigurations([
            "builtin": DisplayConfiguration(enabled: true, displayMode: .notch, dynamicIslandTopOffset: 10),
        ], displays: displays)

        let makeView = {
            StatusMenuPopoverView(
                appState: nil,
                displaysOverride: displays,
                onToggleIsland: {},
                onToggleDisplay: { _ in },
                onOpenSettings: { _ in },
                onCheckForUpdates: {},
                onQuit: {}
            )
        }

        UserDefaults.standard.set(IslandUITheme.pixel.rawValue, forKey: SettingsKey.islandUITheme)
        let pixelHeight = StatusItemController.measurePopoverHeight(for: makeView())

        UserDefaults.standard.set(IslandUITheme.modern.rawValue, forKey: SettingsKey.islandUITheme)
        let modernHeight = StatusItemController.measurePopoverHeight(for: makeView())

        XCTAssertGreaterThan(pixelHeight, 200)
        XCTAssertEqual(pixelHeight, modernHeight)
    }

    private func renderBadgeCGImage(for theme: IslandUITheme) -> CGImage? {
        let view = AppearanceThemeBadge(theme: theme)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        if let cgImage = renderer.cgImage {
            return cgImage
        }

        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: 26, height: 26)
        hosting.layoutSubtreeIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        rep.size = NSSize(width: 26, height: 26)
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        return rep.cgImage
    }

    private func rgbaBytes(from image: CGImage) -> [UInt8]? {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes
    }
}
