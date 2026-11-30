import XCTest
@testable import Morrow
import MorrowCore

@MainActor
final class PrayerBannerSuppressionTests: XCTestCase {

    private func makeAppState(status: AgentStatus = .idle, surface: IslandSurface = .sessionList) -> AppState {
        let appState = AppState()
        var session = SessionSnapshot()
        session.source = "claude"
        session.status = status
        appState.sessions["test"] = session
        appState.activeSessionId = "test"
        appState.refreshDerivedState()
        appState.surface = surface
        return appState
    }

    func testBannerSuppressedWhenAgentWaitingApproval() {
        let manager = PrayerTimeManager.shared
        manager.dismissMiniPeekBanner()

        let appState = makeAppState(status: .waitingApproval)

        // Queue a test banner
        manager.queueBannerForTesting(title: "10 Menit Menuju Ashar", subtitle: "15:20", appState: appState)

        // Banner should NOT be presented while waiting approval
        XCTAssertFalse(manager.showMiniPeekBanner, "Banner must be suppressed during agent approval")

        // Once agent finishes approval flow:
        var session = SessionSnapshot()
        session.source = "claude"
        session.status = .idle
        appState.sessions["test"] = session
        appState.refreshDerivedState()
        appState.surface = .sessionList
        manager.checkAndFlushPendingBanner(appState: appState)

        // Now banner should be presented
        XCTAssertTrue(manager.showMiniPeekBanner, "Banner should flush and show after approval completes")
    }

    func testBannerPresentsImmediatelyWhenAgentIdle() {
        let manager = PrayerTimeManager.shared
        manager.dismissMiniPeekBanner()

        let appState = makeAppState(status: .idle, surface: .sessionList)

        manager.queueBannerForTesting(title: "Waktu Dzuhur Telah Masuk", subtitle: "12:05", appState: appState)

        XCTAssertTrue(manager.showMiniPeekBanner, "Banner should show immediately when agent is idle")
    }

    func testLivePrayerEntryBannerFiresAtEntryAndWithinWindowWithoutDuplicates() throws {
        let defaults = UserDefaults.standard
        let oldEnabled = defaults.object(forKey: SettingsKey.prayerEnabled)
        let oldSound = defaults.object(forKey: SettingsKey.prayerSoundEnabled)
        let manager = PrayerTimeManager.shared
        addTeardownBlock {
            manager.simulatedDate = nil
            manager.dismissMiniPeekBanner()
            if let oldEnabled { defaults.set(oldEnabled, forKey: SettingsKey.prayerEnabled) } else { defaults.removeObject(forKey: SettingsKey.prayerEnabled) }
            if let oldSound { defaults.set(oldSound, forKey: SettingsKey.prayerSoundEnabled) } else { defaults.removeObject(forKey: SettingsKey.prayerSoundEnabled) }
        }

        defaults.set(true, forKey: SettingsKey.prayerEnabled)
        defaults.set(false, forKey: SettingsKey.prayerSoundEnabled)
        manager.simulatedDate = nil
        manager.forceRecalculate()
        manager.dismissMiniPeekBanner()

        let dzuhur = try XCTUnwrap(manager.todaySchedule?.fivePrayers.first { $0.prayer == .dzuhur })
        let ashar = try XCTUnwrap(manager.todaySchedule?.fivePrayers.first { $0.prayer == .ashar })

        // Exact entry (item.date)
        manager.simulatedDate = dzuhur.date
        manager.tick(now: dzuhur.date)
        XCTAssertTrue(manager.showMiniPeekBanner)
        XCTAssertEqual(manager.miniPeekBannerTitle, "Dhuhr Time Has Arrived")

        // No duplicate fire within the same day at item.date + 5s
        manager.dismissMiniPeekBanner()
        let dzuhurPlus5 = dzuhur.date.addingTimeInterval(5)
        manager.simulatedDate = dzuhurPlus5
        manager.tick(now: dzuhurPlus5)
        XCTAssertFalse(manager.showMiniPeekBanner)

        // Entry within 60s window (item.date + 5s) for another prayer
        let asharPlus5 = ashar.date.addingTimeInterval(5)
        manager.simulatedDate = asharPlus5
        manager.tick(now: asharPlus5)
        XCTAssertTrue(manager.showMiniPeekBanner)
        XCTAssertEqual(manager.miniPeekBannerTitle, "Asr Time Has Arrived")
    }

    func testDayRolloverAllowsSamePrayerToFireAgain() throws {
        let defaults = UserDefaults.standard
        let oldEnabled = defaults.object(forKey: SettingsKey.prayerEnabled)
        let oldSound = defaults.object(forKey: SettingsKey.prayerSoundEnabled)
        let manager = PrayerTimeManager.shared
        addTeardownBlock {
            manager.simulatedDate = nil
            manager.dismissMiniPeekBanner()
            if let oldEnabled { defaults.set(oldEnabled, forKey: SettingsKey.prayerEnabled) } else { defaults.removeObject(forKey: SettingsKey.prayerEnabled) }
            if let oldSound { defaults.set(oldSound, forKey: SettingsKey.prayerSoundEnabled) } else { defaults.removeObject(forKey: SettingsKey.prayerSoundEnabled) }
        }

        defaults.set(true, forKey: SettingsKey.prayerEnabled)
        defaults.set(false, forKey: SettingsKey.prayerSoundEnabled)
        manager.simulatedDate = nil
        manager.forceRecalculate()
        manager.dismissMiniPeekBanner()

        let subuhDay1 = try XCTUnwrap(manager.todaySchedule?.fivePrayers.first { $0.prayer == .subuh })
        manager.simulatedDate = subuhDay1.date
        manager.tick(now: subuhDay1.date)
        XCTAssertTrue(manager.showMiniPeekBanner)
        XCTAssertEqual(manager.miniPeekBannerTitle, "Fajr Time Has Arrived")

        // Roll over to next calendar day
        manager.dismissMiniPeekBanner()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = manager.timeZone
        let day2Approx = try XCTUnwrap(cal.date(byAdding: .day, value: 1, to: subuhDay1.date))
        manager.simulatedDate = day2Approx
        manager.tick(now: day2Approx)

        let subuhDay2 = try XCTUnwrap(manager.todaySchedule?.fivePrayers.first { $0.prayer == .subuh })
        if !manager.showMiniPeekBanner {
            manager.simulatedDate = subuhDay2.date
            manager.tick(now: subuhDay2.date)
        }
        XCTAssertTrue(manager.showMiniPeekBanner)
        XCTAssertEqual(manager.miniPeekBannerTitle, "Fajr Time Has Arrived")
    }
}
