import XCTest
@testable import Morrow
import MorrowCore

@MainActor
final class PrayerTimeManagerTests: XCTestCase {

    func testDayPhaseProperties() {
        XCTAssertEqual(DayPhase.pagi.displayName, "MORNING")
        XCTAssertEqual(DayPhase.siang.displayName, "AFTERNOON")
        XCTAssertEqual(DayPhase.sore.displayName, "EVENING")
        XCTAssertEqual(DayPhase.malam.displayName, "NIGHT")

        XCTAssertFalse(DayPhase.pagi.systemImage.isEmpty)
        XCTAssertEqual(DayPhase.pagi.skyGradientColors.count, 2)
        XCTAssertEqual(DayPhase.sore.skyGradientColors.count, 3)
    }

    func testPriorityShiftNearPrayerTime() {
        let manager = PrayerTimeManager.shared

        // When prayer is disabled, never prioritize
        UserDefaults.standard.set(false, forKey: SettingsKey.prayerEnabled)
        XCTAssertFalse(manager.isPrayerPrioritized)
    }

    func testManagerRecalculatesAccuratelyWhenEnabled() {
        UserDefaults.standard.set(true, forKey: SettingsKey.prayerEnabled)
        UserDefaults.standard.set("kemenag", forKey: SettingsKey.prayerCalculationMethod)

        let manager = PrayerTimeManager.shared
        manager.forceRecalculate()

        XCTAssertNotNil(manager.todaySchedule)
        XCTAssertFalse(manager.currentTimeString.isEmpty)
        XCTAssertTrue((0.0...1.0).contains(manager.solarProgress))
        XCTAssertGreaterThan(manager.sunsetHour, manager.sunriseHour)
        XCTAssertTrue((4.0...7.0).contains(manager.sunriseHour))
        XCTAssertTrue((17.0...19.5).contains(manager.sunsetHour))

        // When disabled, timer and active schedule are cleanly torn down
        UserDefaults.standard.set(false, forKey: SettingsKey.prayerEnabled)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        XCTAssertFalse(manager.isEnabled)
    }

    func testSettingsSnapshotIncludesPreciseLocation() {
        let suiteName = "PrayerTimeManagerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }

        defaults.set(true, forKey: SettingsKey.prayerUsePreciseLocation)
        let enabledSnapshot = PrayerTimeManager.settingsSnapshot(defaults: defaults)

        defaults.set(false, forKey: SettingsKey.prayerUsePreciseLocation)
        let disabledSnapshot = PrayerTimeManager.settingsSnapshot(defaults: defaults)

        XCTAssertNotEqual(enabledSnapshot, disabledSnapshot)
        XCTAssertTrue(enabledSnapshot.contains { $0.hasPrefix("\(SettingsKey.prayerUsePreciseLocation)=") })
    }

    func testChangingCalculationMethodAndHijriOffsetRecalculatesImmediatelyOnSameDay() async throws {
        let defaults = UserDefaults.standard
        let oldEnabled = defaults.object(forKey: SettingsKey.prayerEnabled)
        let oldMethod = defaults.object(forKey: SettingsKey.prayerCalculationMethod)
        let oldOffset = defaults.object(forKey: SettingsKey.prayerHijriDayOffset)
        addTeardownBlock {
            if let oldEnabled { defaults.set(oldEnabled, forKey: SettingsKey.prayerEnabled) } else { defaults.removeObject(forKey: SettingsKey.prayerEnabled) }
            if let oldMethod { defaults.set(oldMethod, forKey: SettingsKey.prayerCalculationMethod) } else { defaults.removeObject(forKey: SettingsKey.prayerCalculationMethod) }
            if let oldOffset { defaults.set(oldOffset, forKey: SettingsKey.prayerHijriDayOffset) } else { defaults.removeObject(forKey: SettingsKey.prayerHijriDayOffset) }
            PrayerTimeManager.shared.forceRecalculate()
        }

        defaults.set(true, forKey: SettingsKey.prayerEnabled)
        defaults.set(PrayerCalculationMethod.kemenag.rawValue, forKey: SettingsKey.prayerCalculationMethod)
        defaults.set(0, forKey: SettingsKey.prayerHijriDayOffset)

        let manager = PrayerTimeManager.shared
        manager.forceRecalculate()
        let initialSubuh = try XCTUnwrap(manager.todaySchedule?.subuh)
        let initialHijriString = manager.hijriDateString

        defaults.set(PrayerCalculationMethod.muhammadiyah.rawValue, forKey: SettingsKey.prayerCalculationMethod)
        defaults.set(1, forKey: SettingsKey.prayerHijriDayOffset)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)

        // Wait past the 200ms debounce on RunLoop.main
        try await Task.sleep(nanoseconds: 400_000_000)

        XCTAssertNotEqual(manager.todaySchedule?.subuh, initialSubuh)
        XCTAssertNotEqual(manager.hijriDateString, initialHijriString)
    }
}
