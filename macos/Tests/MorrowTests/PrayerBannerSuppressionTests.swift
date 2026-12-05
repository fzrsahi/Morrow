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
        XCTAssertEqual(manager.upcomingPrayer?.prayer, .ashar)
        XCTAssertEqual(manager.miniPeekBannerPrayer, .dzuhur)
        XCTAssertEqual(PrayerMiniPeekBannerView(manager: manager, displayMode: .notch) {}.activePrayerType, .dzuhur)

        // No duplicate fire within the same day at item.date + 5s
        manager.dismissMiniPeekBanner()
        XCTAssertNil(manager.miniPeekBannerPrayer)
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
        XCTAssertEqual(manager.upcomingPrayer?.prayer, .maghrib)
        XCTAssertEqual(manager.miniPeekBannerPrayer, .ashar)
        XCTAssertEqual(PrayerMiniPeekBannerView(manager: manager, displayMode: .notch) {}.activePrayerType, .ashar)
    }

    func testMaghribAndIshaEntryBannersShowArrivedPrayerEvenAfterUpcomingAdvances() throws {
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
        // Use a future day so prior tests' triggeredAlerts for today cannot mask Maghrib/Isha
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = manager.timeZone
        let futureDate = try XCTUnwrap(cal.date(byAdding: .day, value: 3, to: Date()))
        manager.simulatedDate = futureDate
        manager.forceRecalculate()
        manager.dismissMiniPeekBanner()

        let maghrib = try XCTUnwrap(manager.todaySchedule?.fivePrayers.first { $0.prayer == .maghrib })
        let isya = try XCTUnwrap(manager.todaySchedule?.fivePrayers.first { $0.prayer == .isya })

        // Maghrib arrival: upcomingPrayer advances to Isha, but banner must display Maghrib
        manager.simulatedDate = maghrib.date
        manager.tick(now: maghrib.date)
        XCTAssertTrue(manager.showMiniPeekBanner)
        XCTAssertEqual(manager.upcomingPrayer?.prayer, .isya)
        XCTAssertEqual(manager.miniPeekBannerPrayer, .maghrib)
        XCTAssertEqual(PrayerMiniPeekBannerView(manager: manager, displayMode: .notch) {}.activePrayerType, .maghrib)

        manager.dismissMiniPeekBanner()

        // Isha arrival: upcomingPrayer advances to tomorrow's Fajr, but banner must display Isha
        manager.simulatedDate = isya.date
        manager.tick(now: isya.date)
        XCTAssertTrue(manager.showMiniPeekBanner)
        XCTAssertEqual(manager.upcomingPrayer?.prayer, .subuh)
        XCTAssertEqual(manager.miniPeekBannerPrayer, .isya)
        XCTAssertEqual(PrayerMiniPeekBannerView(manager: manager, displayMode: .notch) {}.activePrayerType, .isya)
    }

    func testDeferredPrayerEntryBannerPreservesArrivedPrayerWhenFlushed() throws {
        let defaults = UserDefaults.standard
        let oldEnabled = defaults.object(forKey: SettingsKey.prayerEnabled)
        let oldSound = defaults.object(forKey: SettingsKey.prayerSoundEnabled)
        let manager = PrayerTimeManager.shared
        addTeardownBlock {
            manager.simulatedDate = nil
            manager.appState = nil
            manager.dismissMiniPeekBanner()
            if let oldEnabled { defaults.set(oldEnabled, forKey: SettingsKey.prayerEnabled) } else { defaults.removeObject(forKey: SettingsKey.prayerEnabled) }
            if let oldSound { defaults.set(oldSound, forKey: SettingsKey.prayerSoundEnabled) } else { defaults.removeObject(forKey: SettingsKey.prayerSoundEnabled) }
        }

        defaults.set(true, forKey: SettingsKey.prayerEnabled)
        defaults.set(false, forKey: SettingsKey.prayerSoundEnabled)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = manager.timeZone
        let futureDate = try XCTUnwrap(cal.date(byAdding: .day, value: 4, to: Date()))
        manager.simulatedDate = futureDate
        manager.forceRecalculate()
        manager.dismissMiniPeekBanner()

        let appState = makeAppState(status: .waitingApproval)
        manager.appState = appState

        let maghrib = try XCTUnwrap(manager.todaySchedule?.fivePrayers.first { $0.prayer == .maghrib })
        manager.simulatedDate = maghrib.date
        manager.tick(now: maghrib.date)
        XCTAssertFalse(manager.showMiniPeekBanner)
        XCTAssertEqual(manager.upcomingPrayer?.prayer, .isya)

        var session = SessionSnapshot()
        session.source = "claude"
        session.status = .idle
        appState.sessions["test"] = session
        appState.refreshDerivedState()
        appState.surface = .sessionList
        manager.checkAndFlushPendingBanner(appState: appState)

        XCTAssertTrue(manager.showMiniPeekBanner)
        XCTAssertEqual(manager.miniPeekBannerPrayer, .maghrib)
        XCTAssertEqual(PrayerMiniPeekBannerView(manager: manager, displayMode: .notch) {}.activePrayerType, .maghrib)
    }

    func testResolvedActivePrayerPriorityOrder() {
        XCTAssertEqual(
            PrayerMiniPeekBannerView.resolvedActivePrayer(
                previewPrayer: .subuh,
                bannerPrayer: .maghrib,
                bannerTitle: "Isha Time Has Arrived",
                upcomingPrayer: .isya
            ),
            .subuh
        )
        XCTAssertEqual(
            PrayerMiniPeekBannerView.resolvedActivePrayer(
                previewPrayer: nil,
                bannerPrayer: .maghrib,
                bannerTitle: "Isha Time Has Arrived",
                upcomingPrayer: .isya
            ),
            .maghrib
        )
        XCTAssertEqual(
            PrayerMiniPeekBannerView.resolvedActivePrayer(
                previewPrayer: nil,
                bannerPrayer: nil,
                bannerTitle: "Maghrib Time Has Arrived",
                upcomingPrayer: .isya
            ),
            .maghrib
        )
        XCTAssertEqual(
            PrayerMiniPeekBannerView.resolvedActivePrayer(
                previewPrayer: nil,
                bannerPrayer: nil,
                bannerTitle: "Isha Time Has Arrived",
                upcomingPrayer: .subuh
            ),
            .isya
        )
        XCTAssertEqual(
            PrayerMiniPeekBannerView.resolvedActivePrayer(
                previewPrayer: nil,
                bannerPrayer: nil,
                bannerTitle: "",
                upcomingPrayer: .isya
            ),
            .isya
        )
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
