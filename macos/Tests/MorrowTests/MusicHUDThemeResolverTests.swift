import AppKit
import SwiftUI
import XCTest
@testable import Morrow

@MainActor
final class MusicHUDThemeResolverTests: XCTestCase {
    private let suiteName = "MusicHUDThemeResolverTests"
    private var suite: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        suite.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() async throws {
        suite.removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    func testDedicatedThemeWinsAndUnsetFallsBackToIslandTheme() {
        let cases: [(String?, String?, Bool)] = [
            (MusicHUDTheme.modernClean.rawValue, IslandUITheme.pixel.rawValue, true),
            (MusicHUDTheme.retroCyber.rawValue, IslandUITheme.modern.rawValue, false),
            (nil, IslandUITheme.modern.rawValue, true),
            (nil, IslandUITheme.pixel.rawValue, false),
            ("", IslandUITheme.modern.rawValue, true),
            ("unknown", IslandUITheme.pixel.rawValue, false),
            (nil, nil, false), // shipped island default is Pixel
        ]
        for (music, island, expectedModern) in cases {
            XCTAssertEqual(
                MusicHUDThemeResolver.isModern(musicHUDTheme: music, islandUITheme: island),
                expectedModern,
                "music=\(music ?? "nil") island=\(island ?? "nil")"
            )
            XCTAssertEqual(
                MusicHUDThemeResolver.isRetro(musicHUDTheme: music, islandUITheme: island),
                !expectedModern
            )
        }
    }

    func testDefaultMusicThemeFollowsModernAndPixelIsland() throws {
        suite.set(IslandUITheme.modern.rawValue, forKey: SettingsKey.islandUITheme)
        XCTAssertTrue(try isModernHUD())

        suite.set(IslandUITheme.pixel.rawValue, forKey: SettingsKey.islandUITheme)
        XCTAssertFalse(try isModernHUD())
    }

    func testDedicatedPickerOverridesIslandTheme() throws {
        suite.set(IslandUITheme.modern.rawValue, forKey: SettingsKey.islandUITheme)
        suite.set(MusicHUDTheme.retroCyber.rawValue, forKey: SettingsKey.musicHUDTheme)
        XCTAssertFalse(try isModernHUD())

        suite.set(IslandUITheme.pixel.rawValue, forKey: SettingsKey.islandUITheme)
        suite.set(MusicHUDTheme.modernClean.rawValue, forKey: SettingsKey.musicHUDTheme)
        XCTAssertTrue(try isModernHUD())
    }

    func testSwitchingDedicatedPickerUpdatesRenderedHUDWithoutAppRestart() throws {
        suite.set(IslandUITheme.pixel.rawValue, forKey: SettingsKey.islandUITheme)
        suite.set(MusicHUDTheme.modernClean.rawValue, forKey: SettingsKey.musicHUDTheme)

        let view = hudView()
        let before = try OffscreenRender.hosted(view, size: CGSize(width: 680, height: 134), scale: 1)
        XCTAssertLessThan(try dividerBrightness(in: before, y: 20), 20)

        suite.set(MusicHUDTheme.retroCyber.rawValue, forKey: SettingsKey.musicHUDTheme)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: suite)

        let after = try OffscreenRender.hosted(view, size: CGSize(width: 680, height: 134), scale: 1)
        XCTAssertGreaterThanOrEqual(try dividerBrightness(in: after, y: 20), 20)
    }

    private func hudView() -> some View {
        CyberMusicHUDView(nowPlaying: NowPlayingManager(), appState: AppState())
            .frame(width: 680)
            .background(Color.black)
            .defaultAppStorage(suite)
    }

    /// The Modern divider's gradient is still clear above its 20pt fade-in;
    /// the Retro phosphor line is solid from y=15 through y=100.
    private func isModernHUD() throws -> Bool {
        let image = try OffscreenRender.hosted(hudView(), size: CGSize(width: 680, height: 134), scale: 1)
        return try dividerBrightness(in: image, y: 20) < 20
    }

    private func dividerBrightness(in image: CGImage, y: Int) throws -> Int {
        let data = try XCTUnwrap(image.dataProvider?.data)
        let ptr = try XCTUnwrap(CFDataGetBytePtr(data))
        let bytesPerPixel = image.bitsPerPixel / 8
        var bestX = 283
        var bestBrightness = -1
        for x in 283...293 {
            let offset = 61 * image.bytesPerRow + x * bytesPerPixel
            let brightness = Int(max(ptr[offset], max(ptr[offset + 1], ptr[offset + 2])))
            if brightness > bestBrightness {
                bestBrightness = brightness
                bestX = x
            }
        }
        let offset = y * image.bytesPerRow + bestX * bytesPerPixel
        return Int(max(ptr[offset], max(ptr[offset + 1], ptr[offset + 2])))
    }
}
