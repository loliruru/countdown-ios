import Foundation
import XCTest

#if SWIFT_PACKAGE
@testable import CountdownCore
#else
@testable import Countdown
#endif

final class WorkScheduleTests: XCTestCase {
    private let singapore = TimeZone(identifier: "Asia/Singapore")!
    private let monday = CivilDate(year: 2026, month: 11, day: 30)
    private let engine = TimeEngine()

    func testPhasesIncludeExactBoundariesAndMidnight() throws {
        let schedule = WorkSchedule(settings: WorkScheduleSettings(), zone: singapore)
        let tuesday = try engine.addCivilDays(1, to: monday)
        let mon = try XCTUnwrap(schedule.shift(on: monday))
        let tue = try XCTUnwrap(schedule.shift(on: tuesday))

        XCTAssertEqual(schedule.phase(at: mon.start.addingTimeInterval(-1)), .beforeWork(mon))
        XCTAssertEqual(schedule.phase(at: mon.start), .working(mon))
        XCTAssertEqual(schedule.phase(at: mon.end.addingTimeInterval(-1)), .working(mon))
        XCTAssertEqual(schedule.phase(at: mon.end), .afterWork(mon, next: tue))
        XCTAssertEqual(schedule.phase(at: try engine.startOfDay(tuesday, in: singapore)), .beforeWork(tue))
    }

    func testHolidayAndWeekendOverridesAndNextWorkday() throws {
        var settings = WorkScheduleSettings()
        let saturday = try engine.addCivilDays(-2, to: monday)
        let sunday = try engine.addCivilDays(-1, to: monday)
        let tuesday = try engine.addCivilDays(1, to: monday)
        settings.overrides = [monday: .holiday, saturday: .working]
        let schedule = WorkSchedule(settings: settings, zone: singapore)
        let special = try XCTUnwrap(schedule.shift(on: saturday))
        let tue = try XCTUnwrap(schedule.shift(on: tuesday))

        XCTAssertEqual(schedule.phase(at: special.start), .working(special))
        XCTAssertEqual(schedule.phase(at: try engine.startOfDay(sunday, in: singapore)), .dayOff(next: tue))
        XCTAssertEqual(schedule.phase(at: try engine.startOfDay(monday, in: singapore)), .dayOff(next: tue))
        XCTAssertNil(schedule.shift(on: monday))
        XCTAssertNil(schedule.shift(on: sunday))
    }

    func testZeroWeeklyDaysAllowsDistantSpecialWorkday() throws {
        var settings = WorkScheduleSettings()
        settings.weekdays = 0
        let now = try engine.startOfDay(monday, in: singapore)
        var schedule = WorkSchedule(settings: settings, zone: singapore)
        XCTAssertEqual(schedule.phase(at: now), .dayOff(next: nil))

        let special = try engine.addCivilDays(100, to: monday)
        settings.overrides[special] = .working
        schedule = WorkSchedule(settings: settings, zone: singapore)
        XCTAssertEqual(schedule.nextShift(after: now)?.day, special)
    }

    func testOvernightShiftContinuesIntoHoliday() throws {
        var settings = WorkScheduleSettings()
        settings.start = LocalTime(hour: 22, minute: 0)
        settings.end = LocalTime(hour: 6, minute: 0)
        settings.lunchStart = LocalTime(hour: 1, minute: 0)
        settings.lunchEnd = LocalTime(hour: 2, minute: 0)
        let tuesday = try engine.addCivilDays(1, to: monday)
        let wednesday = try engine.addCivilDays(2, to: monday)
        settings.overrides[tuesday] = .holiday
        let schedule = WorkSchedule(settings: settings, zone: singapore)
        let shift = try XCTUnwrap(schedule.shift(on: monday))
        let next = try XCTUnwrap(schedule.shift(on: wednesday))
        let midnight = try engine.startOfDay(tuesday, in: singapore)

        XCTAssertEqual(schedule.phase(at: midnight), .working(shift))
        XCTAssertEqual(schedule.phase(at: shift.end), .afterWork(shift, next: next))
        XCTAssertEqual(shift.workingDuration, 7 * 3_600)
        XCTAssertEqual(shift.fraction(at: midnight.addingTimeInterval(1.5 * 3_600)), 3.0 / 7, accuracy: 0.00001)
    }

    func testLunchStopsProgressWhileCountdownKeepsItsEndDate() throws {
        var settings = WorkScheduleSettings()
        var schedule = WorkSchedule(settings: settings, zone: singapore)
        let lunchStart = try engine.wallDate(monday, settings.lunchStart, in: singapore)
        let lunchEnd = try engine.wallDate(monday, settings.lunchEnd, in: singapore)
        let shift = try XCTUnwrap(schedule.shift(on: monday))
        XCTAssertEqual(shift.workingDuration, 8 * 3_600)
        XCTAssertEqual(shift.fraction(at: lunchStart), 0.375)
        XCTAssertEqual(shift.fraction(at: lunchStart.addingTimeInterval(1_800)), 0.375)
        XCTAssertEqual(shift.fraction(at: lunchEnd), 0.375)
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(WorkShift.percentage(shift.fraction(at: lunchEnd), locale: locale), "37.50%")
        XCTAssertEqual(WorkShift.percentage(shift.fraction(at: shift.end), locale: locale), "100.00%")
        XCTAssertEqual(schedule.phase(at: lunchStart).countdownEnd, shift.end)
        XCTAssertNil(shift.circularProgressRange(at: lunchStart))
        let resumed = try XCTUnwrap(shift.circularProgressRange(at: lunchEnd))
        XCTAssertEqual(lunchEnd.timeIntervalSince(resumed.lowerBound) / resumed.upperBound.timeIntervalSince(resumed.lowerBound), 0.375)

        settings.deductLunch = false
        schedule = WorkSchedule(settings: settings, zone: singapore)
        let uninterrupted = try XCTUnwrap(schedule.shift(on: monday))
        XCTAssertEqual(uninterrupted.workingDuration, 9 * 3_600)
        XCTAssertEqual(uninterrupted.fraction(at: lunchEnd), 4.0 / 9, accuracy: 0.00001)
    }

    func testProgressUsesElapsedTimeAcrossSpringForward() throws {
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let day = CivilDate(year: 2026, month: 3, day: 8)
        var settings = WorkScheduleSettings()
        settings.weekdays = Weekday.all
        settings.start = LocalTime(hour: 1, minute: 0)
        settings.end = LocalTime(hour: 5, minute: 0)
        settings.lunchStart = LocalTime(hour: 1, minute: 30)
        settings.lunchEnd = LocalTime(hour: 3, minute: 30)
        let shift = try XCTUnwrap(WorkSchedule(settings: settings, zone: newYork).shift(on: day))
        XCTAssertEqual(shift.end.timeIntervalSince(shift.start), 3 * 3_600)
        XCTAssertEqual(shift.workingDuration, 2 * 3_600)
        XCTAssertEqual(shift.fraction(at: shift.start.addingTimeInterval(3_600)), 0.25)
    }

    func testTimelineContainsUpcomingTransitionsAndLunchBoundaries() throws {
        let schedule = WorkSchedule(settings: WorkScheduleSettings(), zone: singapore)
        let shift = try XCTUnwrap(schedule.shift(on: monday))
        let now = try engine.startOfDay(monday, in: singapore)
        let tuesday = try engine.addCivilDays(1, to: monday)
        let midnight = try engine.startOfDay(tuesday, in: singapore)
        let limit = midnight.addingTimeInterval(1)
        let timeline = schedule.timeline(from: now, until: limit, includesProgressSamples: true)
        let dates = timeline.map(\.date)

        XCTAssertEqual(dates.first, now)
        XCTAssertEqual(dates.last, midnight)
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertEqual(Set(dates).count, dates.count)
        XCTAssertTrue(dates.contains(shift.start))
        XCTAssertTrue(dates.contains(shift.end))
        XCTAssertTrue(dates.contains(shift.workingIntervals[0].end))
        XCTAssertTrue(dates.contains(shift.workingIntervals[1].start))
        XCTAssertTrue(dates.contains(shift.start.addingTimeInterval(300)))
        XCTAssertTrue(dates.contains(shift.start.addingTimeInterval(600)))
        XCTAssertEqual(schedule.timeline(from: now, until: limit, includesProgressSamples: false).count, 4)
    }

    func testActivityLimitDoesNotChangeWidgetCountdownOrCompleteTheShift() throws {
        let schedule = WorkSchedule(settings: WorkScheduleSettings(), zone: singapore)
        let shift = try XCTUnwrap(schedule.shift(on: monday))
        let cutoff = shift.activityStaleDate(activatedAt: shift.start)
        XCTAssertEqual(cutoff.timeIntervalSince(shift.start), 8 * 3_600)
        XCTAssertEqual(schedule.phase(at: cutoff), .working(shift))
        XCTAssertEqual(schedule.phase(at: cutoff).countdownEnd, shift.end)
        XCTAssertLessThan(shift.fraction(at: cutoff), 1)
        XCTAssertEqual(shift.activityStaleDate(activatedAt: shift.start.addingTimeInterval(3_600)), shift.end)
    }

    func testWidgetOnlyCountsDownDuringWork() throws {
        let schedule = WorkSchedule(settings: WorkScheduleSettings(), zone: singapore)
        let shift = try XCTUnwrap(schedule.shift(on: monday))
        let before = schedule.phase(at: shift.start.addingTimeInterval(-1))
        let after = schedule.phase(at: shift.end)
        let sunday = try engine.addCivilDays(-1, to: monday)
        let rest = schedule.phase(at: try engine.startOfDay(sunday, in: singapore))

        XCTAssertNil(before.countdownEnd)
        XCTAssertNil(after.countdownEnd)
        XCTAssertNil(rest.countdownEnd)
        XCTAssertEqual(before.nextStart, shift.start)
        XCTAssertEqual(rest.nextStart, shift.start)
        XCTAssertEqual(schedule.phase(at: shift.start).countdownEnd, shift.end)
    }

    func testSettingsRoundTripPreservesOverridesAndOptions() throws {
        var settings = WorkScheduleSettings()
        settings.overrides[monday] = .holiday
        settings.activityEnabled = true
        settings.widgetEnabled = false
        settings.weekdays = Weekday.saturday.bit
        settings.lensInactiveWork = .hide
        settings.zoneID = singapore.identifier
        XCTAssertEqual(try JSONDecoder().decode(WorkScheduleSettings.self, from: JSONEncoder().encode(settings)), settings)
    }

    func testWorkLensUsesWidgetShiftAndCountsDownDuringLunch() throws {
        var settings = WorkScheduleSettings()
        settings.weekdays = 0
        settings.overrides[monday] = .working
        let schedule = WorkSchedule(settings: settings, zone: singapore)
        let lunch = try engine.wallDate(monday, settings.lunchStart, in: singapore)
        let lens = try XCTUnwrap(Lens.defaults(zoneID: "UTC", now: lunch, inactiveWork: .show).first { $0.kind == .work })
        let phase = schedule.phase(at: lunch)
        guard case .working(let shift) = phase else { return XCTFail("Special working day should have a shift") }
        let duringLunch = lunch.addingTimeInterval(1_800)
        let reading = try engine.lensProgress(lens, at: duringLunch, workSchedule: schedule)
        XCTAssertEqual(reading.state, .active)
        XCTAssertEqual(reading.window?.end, phase.countdownEnd)
        XCTAssertEqual(reading.fraction, 3.5 / 9)
        XCTAssertEqual(reading.elapsed, 3.5 * 3_600)
        XCTAssertEqual(reading.remaining, shift.end.timeIntervalSince(duringLunch))
        let widget = try phase.progress(at: duringLunch)
        XCTAssertEqual(widget.fraction, 3.0 / 8)
        XCTAssertEqual(widget.elapsed, 3 * 3_600)
        let complete = try engine.lensProgress(lens, at: shift.end, workSchedule: schedule)
        XCTAssertEqual(complete.fraction, 1)
        XCTAssertEqual(complete.elapsed, 9 * 3_600)
        XCTAssertEqual(complete.remaining, 0)
    }

    func testCachedWorkLensSwitchesOvernightShiftAndResetsOnDayOff() throws {
        let settings = WorkScheduleSettings(start: LocalTime(hour: 22, minute: 0), end: LocalTime(hour: 6, minute: 0),
                                            deductLunch: false)
        let schedule = WorkSchedule(settings: settings, zone: singapore)
        let tuesday = try engine.addCivilDays(1, to: monday)
        let mondayStart = try engine.wallDate(monday, settings.start, in: singapore)
        let tuesdayStart = try engine.wallDate(tuesday, settings.start, in: singapore)
        let lens = try XCTUnwrap(Lens.defaults(zoneID: "UTC", now: mondayStart, inactiveWork: .show)
            .first { $0.kind == .work })
        var cache: LensProgressWindow?
        func sample(_ date: Date) throws -> TimeProgress {
            try engine.lensProgress(lens, at: date, workSchedule: schedule, cachedWindow: &cache)
        }

        XCTAssertEqual(try sample(mondayStart.addingTimeInterval(-1)).state, .beforeStart)
        XCTAssertEqual(try sample(mondayStart).state, .active)
        XCTAssertEqual(try sample(mondayStart.addingTimeInterval(4 * 3_600)).fraction, 0.5)
        XCTAssertEqual(try sample(tuesdayStart.addingTimeInterval(-1)).state, .complete)
        let next = try sample(tuesdayStart)
        XCTAssertEqual(next.window?.start, tuesdayStart)
        XCTAssertEqual(next.fraction, 0)
        let sunday = try engine.addCivilDays(6, to: monday)
        XCTAssertEqual(try sample(engine.startOfDay(sunday, in: singapore)), .inactive)
    }

    func testMergeLegacyWorkLensPreservesCustomizedWidgetSchedule() throws {
        let now = try engine.startOfDay(monday, in: singapore)
        var lens = try XCTUnwrap(Lens.defaults(zoneID: singapore.identifier, now: now, inactiveWork: .hide)
            .first { $0.kind == .work })
        lens.workStart = LocalTime(hour: 22, minute: 0)
        lens.workEnd = LocalTime(hour: 6, minute: 0)
        lens.workdays = Weekday.weekend

        let legacy = WorkScheduleSettings().mergingLegacyLens(lens)
        XCTAssertEqual(legacy.start, lens.workStart)
        XCTAssertEqual(legacy.end, lens.workEnd)
        XCTAssertEqual(legacy.weekdays, lens.workdays)
        XCTAssertEqual(legacy.zoneID, singapore.identifier)
        XCTAssertFalse(legacy.deductLunch)
        XCTAssertEqual(legacy.lensInactiveWork, .hide)

        var configured = WorkScheduleSettings()
        configured.overrides[monday] = .holiday
        var expected = configured
        expected.lensInactiveWork = .hide
        let migrated = configured.mergingLegacyLens(lens)
        XCTAssertEqual(migrated, expected)
        XCTAssertEqual(migrated.mergingLegacyLens(nil), migrated)
    }
}
