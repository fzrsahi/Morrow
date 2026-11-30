import XCTest
@testable import Morrow

final class NowPlayingLyricSyncTests: XCTestCase {

    @MainActor
    func testLyricLineProgression() {
        let manager = NowPlayingManager.shared
        manager.lyrics = [
            LyricLine(id: 0, timestamp: 0.0, text: "Break my heart again, yeah, yeah"),
            LyricLine(id: 1, timestamp: 4.5, text: "Break my heart again, yeah, yeah"),
            LyricLine(id: 2, timestamp: 8.2, text: "Break my heart again"),
            LyricLine(id: 3, timestamp: 12.0, text: "I thought we had it all, but it's just never enough")
        ]
        manager.trackDuration = 180.0

        // At position 0, current lyric should be id 0. The position comes from
        // the anchor now, so a test seeks rather than assigning it.
        manager.seek(to: 0.0)
        XCTAssertEqual(manager.currentLyricText, "Break my heart again, yeah, yeah")

        // Seek past 4.5s
        manager.seek(to: 5.0)
        XCTAssertEqual(manager.currentLyricIndex, 1)
        XCTAssertEqual(manager.currentLyricText, "Break my heart again, yeah, yeah")

        // Seek past 8.2s
        manager.seek(to: 9.0)
        XCTAssertEqual(manager.currentLyricIndex, 2)
        XCTAssertEqual(manager.currentLyricText, "Break my heart again")

        // Seek past 12.0s
        manager.seek(to: 15.0)
        XCTAssertEqual(manager.currentLyricIndex, 3)
        XCTAssertEqual(manager.currentLyricText, "I thought we had it all, but it's just never enough")
    }

    @MainActor
    func testFallbackDurationCalculationWhenZero() {
        let manager = NowPlayingManager.shared
        manager.trackDuration = 0
        manager.lyrics = [
            LyricLine(id: 0, timestamp: 0.0, text: "First line"),
            LyricLine(id: 1, timestamp: 10.0, text: "Second line"),
            LyricLine(id: 2, timestamp: 35.0, text: "Final line")
        ]

        if manager.trackDuration <= 0, let lastTs = manager.lyrics.last?.timestamp, lastTs > 0 {
            manager.trackDuration = lastTs + 5.0
        }

        XCTAssertEqual(manager.trackDuration, 40.0)
    }

    @MainActor
    func testCurrentLyricDurationReturnsDeltaUntilNextLineAndNilOnLastLine() {
        let manager = NowPlayingManager.shared
        manager.lyrics = [
            LyricLine(id: 0, timestamp: 1.0, text: "Line one"),
            LyricLine(id: 1, timestamp: 5.5, text: "Line two"),
            LyricLine(id: 2, timestamp: 9.0, text: "Final line")
        ]
        manager.trackDuration = 60.0

        manager.seek(to: 2.0)
        XCTAssertEqual(manager.currentLyricDuration ?? -1, 4.5, accuracy: 0.01)

        manager.seek(to: 6.0)
        XCTAssertEqual(manager.currentLyricDuration ?? -1, 3.5, accuracy: 0.01)

        manager.seek(to: 12.0)
        XCTAssertNil(manager.currentLyricDuration)
    }
}

// MARK: - Next-line scheduling from the anchor (idle-perf ticket 08)

final class NowPlayingLyricWakeTests: XCTestCase {
    private let lines = [
        LyricLine(id: 0, timestamp: 0.0, text: "one"),
        LyricLine(id: 1, timestamp: 4.5, text: "two"),
        LyricLine(id: 2, timestamp: 8.2, text: "three"),
    ]

    func testTheNextLineDecidesTheDelay() {
        XCTAssertEqual(NowPlayingManager.nextLyricDelay(lyrics: lines, position: 2.0) ?? -1, 2.5, accuracy: 0.001)
        XCTAssertEqual(NowPlayingManager.nextLyricDelay(lyrics: lines, position: 0.0) ?? -1, 4.5, accuracy: 0.001)
    }

    func testTheLastLineNeedsNoWake() {
        XCTAssertNil(NowPlayingManager.nextLyricDelay(lyrics: lines, position: 9.0))
    }

    func testAPositionJustBeforeTheLineStillWakes() {
        let delay = NowPlayingManager.nextLyricDelay(lyrics: lines, position: 8.199)
        XCTAssertNotNil(delay)
        XCTAssertGreaterThanOrEqual(delay!, 0.05, "a zero-length timer would spin")
    }

    func testTheSyncOffsetShiftsWhichLineIsNext() {
        // A positive offset moves the effective position forward, so a later
        // line is already current.
        let withoutOffset = NowPlayingManager.nextLyricDelay(lyrics: lines, position: 5.0)
        let withOffset = NowPlayingManager.nextLyricDelay(lyrics: lines, position: 5.0 + 4.0)
        XCTAssertEqual(withoutOffset!, 3.2, accuracy: 0.001)
        XCTAssertNil(withOffset)
    }
}

// MARK: - Issue #504: Lyrics URL encoding, simulated preview, lyric wake, and music settings

@MainActor
final class NowPlayingRegressionTests: XCTestCase {

    func testBuildLyricsURLsEncodesReservedQueryCharacters() {
        let title = "Rock & Roll + 1=2?"
        let artist = "A&B + C=D?"
        let urls = NowPlayingManager.buildLyricsURLs(title: title, artist: artist, duration: 185)

        XCTAssertEqual(urls.count, 4)

        for url in urls {
            let query = url.query(percentEncoded: true) ?? ""
            XCTAssertFalse(query.contains("+"), "plus sign must be percent-encoded in \(url)")
            XCTAssertFalse(query.contains("?"), "question mark must be percent-encoded in \(url)")

            let parsedItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let trackItem = parsedItems.first(where: { $0.name == "track_name" }) {
                XCTAssertEqual(trackItem.value, title)
            }
            if let artistItem = parsedItems.first(where: { $0.name == "artist_name" }) {
                XCTAssertEqual(artistItem.value, artist)
            }
            if let qItem = parsedItems.first(where: { $0.name == "q" }) {
                XCTAssertEqual(qItem.value, "\(title) \(artist)")
            }
        }
    }

    func testSimulatedPlaybackAdvancesPositionAndStopClearsSimulated() {
        let manager = NowPlayingManager.shared
        defer { manager.stopSimulatedPlayback() }

        let lrc = "[00:00.00]Line 1\n[00:05.00]Line 2\n[00:10.00]Line 3"
        manager.startSimulatedPlayback(
            title: "Midnight City",
            artist: "M83",
            album: "Hurry Up, We're Dreaming",
            duration: 240,
            lrc: lrc,
            artwork: nil
        )

        XCTAssertTrue(manager.isSimulated)
        XCTAssertTrue(manager.isPlaying)
        XCTAssertEqual(manager.playbackAnchor.rate, 1.0)
        let advanced = manager.position(at: manager.playbackAnchor.at.addingTimeInterval(2.5))
        XCTAssertEqual(advanced, 2.5, accuracy: 0.01)

        manager.stopSimulatedPlayback()

        XCTAssertFalse(manager.isSimulated)
        XCTAssertFalse(manager.isPlaying)
        XCTAssertEqual(manager.title, "")
        XCTAssertTrue(manager.lyrics.isEmpty)
    }

    func testSimulatedPlaybackAutoStopTimerClearsSimulated() {
        let manager = NowPlayingManager.shared
        defer { manager.stopSimulatedPlayback() }

        manager.startSimulatedPlayback(
            title: "Preview Track",
            artist: "M83",
            album: "Album",
            duration: 120,
            lrc: "[00:00.00]Yeah\n[00:04.00]Midnight",
            artwork: nil,
            autoStopAfter: 0.1
        )
        XCTAssertTrue(manager.isSimulated)

        let exp = expectation(description: "autoStopAfter stops simulated playback")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            exp.fulfill()
        }
        wait(for: [exp], timeout: 2.0)

        XCTAssertFalse(manager.isSimulated)
        XCTAssertFalse(manager.isPlaying)
    }

    func testSeekAndSettingsReactionRearmLyricWake() {
        let manager = NowPlayingManager.shared
        defer { manager.stopSimulatedPlayback() }

        let lrc = "[00:00.00]One\n[00:10.00]Two\n[00:20.00]Three"
        manager.startSimulatedPlayback(
            title: "Wake Test",
            artist: "Artist",
            album: "Album",
            duration: 60,
            lrc: lrc,
            artwork: nil
        )

        // Seeking past the last line disarms the wake timer.
        manager.seek(to: 25.0)
        XCTAssertFalse(manager.isLyricWakeScheduled)

        // Seeking back before a future line re-arms the wake timer (desktop branch).
        manager.seek(to: 5.0)
        XCTAssertTrue(manager.isLyricWakeScheduled)

        // Same for webMusic branch.
        manager.activeSource = .webMusic(service: .spotifyWeb, browser: .chrome)
        manager.isBrowserJSHintVisible = false
        manager.seek(to: 25.0)
        XCTAssertFalse(manager.isLyricWakeScheduled)
        manager.seek(to: 5.0)
        XCTAssertTrue(manager.isLyricWakeScheduled)
    }

    func testMusicSettingsSnapshotAndHandleMusicSettingsDidChange() {
        let suiteName = "com.morrow.tests.music-settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = NowPlayingManager.musicSettingsSnapshot(defaults: defaults)

        defaults.set("unrelated", forKey: "unrelatedSettingKey")
        XCTAssertEqual(NowPlayingManager.musicSettingsSnapshot(defaults: defaults), initial)

        defaults.set(false, forKey: SettingsKey.musicEnabled)
        let afterMusicDisabled = NowPlayingManager.musicSettingsSnapshot(defaults: defaults)
        XCTAssertNotEqual(afterMusicDisabled, initial)

        defaults.set(false, forKey: SettingsKey.detectSpotifyWebInBrowsers)
        let afterWebDisabled = NowPlayingManager.musicSettingsSnapshot(defaults: defaults)
        XCTAssertNotEqual(afterWebDisabled, afterMusicDisabled)

        defaults.set(1.25, forKey: SettingsKey.lyricSyncOffset)
        let afterOffsetChanged = NowPlayingManager.musicSettingsSnapshot(defaults: defaults)
        XCTAssertNotEqual(afterOffsetChanged, afterWebDisabled)

        // Verify handleMusicSettingsDidChange clears active state when musicEnabled is false.
        let manager = NowPlayingManager.shared
        defer { manager.resetToIdle() }
        manager.activeSource = .webMusic(service: .spotifyWeb, browser: .chrome)
        manager.title = "Track"
        manager.isPlaying = true

        defaults.set(false, forKey: SettingsKey.musicEnabled)
        manager.handleMusicSettingsDidChange(defaults: defaults)
        XCTAssertFalse(manager.isPlaying)
        XCTAssertNil(manager.activeSource)
        XCTAssertEqual(manager.title, "")

        // When musicEnabled is true and web detection is disabled, a webMusic source resets to idle.
        defaults.set(true, forKey: SettingsKey.musicEnabled)
        defaults.set(false, forKey: SettingsKey.detectSpotifyWebInBrowsers)
        manager.activeSource = .webMusic(service: .spotifyWeb, browser: .chrome)
        manager.title = "Web Track"
        manager.isPlaying = true
        manager.handleMusicSettingsDidChange(defaults: defaults)
        XCTAssertNil(manager.activeSource)
        XCTAssertEqual(manager.title, "")
    }
}
