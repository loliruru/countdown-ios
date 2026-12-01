import Foundation
import XCTest
#if SWIFT_PACKAGE
@testable import CountdownCore
#else
@testable import Countdown
#endif

final class TimeEngineTests: XCTestCase {
    private let utc = TimeEngine.utc
    private let newYork = TimeZone(identifier: "America/New_York")!
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!
    private let engine = TimeEngine()

    private func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    private func difference(_ first: String, _ second: String, zone: TimeZone? = nil) throws -> TimeDifference {
        try engine.difference(from: date(first), to: date(second), in: zone ?? utc)
    }

    func testCountdownUsesInjectedClockAndCompletesAtZero() throws {
        let start = date("2026-08-30T13:00:00Z")
        let clock = TimeEngine(clock: { start })
        let frame = try clock.countdown(target: date("2026-08-30T15:36:18Z"), in: utc)
        XCTAssertEqual(frame.state, .running)
        XCTAssertEqual(frame.difference.calendar, TimeParts(hours: 2, minutes: 36, seconds: 18))
        XCTAssertEqual(try clock.countdown(target: start, in: utc), TimeSnapshot(state: .complete))
        XCTAssertEqual(try clock.countdown(target: start.addingTimeInterval(-1), in: utc).difference.elapsed, 0)
    }

    func testCalendarDayMonthYearAndLeapBoundaries() throws {
        XCTAssertEqual(try difference("2026-08-30T23:30:00Z", "2026-08-31T01:15:20Z").calendar,
                       TimeParts(hours: 1, minutes: 45, seconds: 20))
        XCTAssertEqual(try difference("2023-02-28T00:00:00Z", "2023-03-01T00:00:00Z").calendar, TimeParts(days: 1))
        XCTAssertEqual(try difference("2024-02-28T00:00:00Z", "2024-02-29T00:00:00Z").calendar, TimeParts(days: 1))
        XCTAssertEqual(try difference("2026-01-31T00:00:00Z", "2026-02-28T00:00:00Z").calendar, TimeParts(months: 1))
        XCTAssertEqual(try difference("2026-04-30T00:00:00Z", "2026-05-31T00:00:00Z").calendar,
                       TimeParts(months: 1, days: 1))
        XCTAssertEqual(try difference("2025-12-31T12:00:00Z", "2026-01-01T12:00:00Z").calendar, TimeParts(days: 1))
        XCTAssertEqual(try difference("2024-02-29T12:00:00Z", "2025-02-28T12:00:00Z").calendar, TimeParts(months: 12))
    }

    func testTotalDaysOverOneThousand() throws {
        let start = date("2026-01-01T08:00:00Z")
        let days = 1_025 * 86_400
        let remainder = 13 * 3_600 + 6 * 60 + 25
        let end = start.addingTimeInterval(Double(days + remainder))
        XCTAssertEqual(try engine.difference(from: start, to: end, in: utc).totalDays,
                       TimeParts(days: 1_025, hours: 13, minutes: 6, seconds: 25))
    }

    func testCountUpWaitsAndRecalculatesFromStart() throws {
        let now = date("2026-08-30T13:12:08Z")
        let clock = TimeEngine(clock: { now })
        XCTAssertEqual(try clock.countUp(start: now, in: utc), TimeSnapshot(state: .running))
        XCTAssertEqual(try clock.countUp(start: now.addingTimeInterval(1), in: utc), TimeSnapshot(state: .pending))
        XCTAssertEqual(try clock.countUp(start: date("2026-05-20T00:00:00Z"), in: utc).difference.totalDays,
                       TimeParts(days: 102, hours: 13, minutes: 12, seconds: 8))
    }

    func testDialUsesWallTimeAndRestartsOnlyAfterTheOccurrence() throws {
        let start = date("2026-08-31T00:00:00Z")
        let target = start.addingTimeInterval(3_600)
        var event = Event(kind: .countdown, anchor: target, zoneID: "UTC", createdAt: start, updatedAt: start)
        XCTAssertEqual(try engine.eventFrame(event, at: start.addingTimeInterval(1_800)).fraction, 0.5)
        XCTAssertEqual(try engine.eventFrame(event, at: target.addingTimeInterval(7_200)).fraction, 1)
        XCTAssertEqual(try engine.eventFrame(event, at: start.addingTimeInterval(-10)).fraction, 0)

        event.anchor = nil
        event.weekdays = Weekday.all
        event.repeatTime = LocalTime(hour: 1, minute: 0)
        let atTarget = try engine.eventFrame(event, at: target)
        XCTAssertEqual(atTarget.snapshot.state, .complete)
        XCTAssertEqual(atTarget.fraction, 1)
        let afterTarget = try engine.eventFrame(event, at: target.addingTimeInterval(1))
        XCTAssertEqual(afterTarget.timestamp, target.addingTimeInterval(86_400))
        XCTAssertEqual(try XCTUnwrap(afterTarget.fraction), 1 / 86_400, accuracy: 0.000_001)
    }

    func testRepeatDaysAndExactOccurrence() throws {
        let time = LocalTime(hour: 18, minute: 0)
        let monday = date("2026-08-31T18:00:00Z")
        XCTAssertEqual(try engine.nextOccurrence(days: Weekday.workdays, time: time, in: utc,
                                                  from: monday.addingTimeInterval(-1)), monday)
        XCTAssertEqual(try engine.nextOccurrence(days: Weekday.workdays, time: time, in: utc, from: monday), monday)
        XCTAssertEqual(try engine.nextOccurrence(days: Weekday.workdays, time: time, in: utc,
                                                  from: monday.addingTimeInterval(0.5)), date("2026-09-01T18:00:00Z"))
        XCTAssertEqual(try engine.nextOccurrence(days: Weekday.workdays, time: time, in: utc,
                                                  from: date("2026-09-04T19:00:00Z")), date("2026-09-07T18:00:00Z"))
        XCTAssertEqual(try engine.nextOccurrence(days: Weekday.weekend, time: time, in: utc, from: monday),
                       date("2026-09-05T18:00:00Z"))
        let custom = Weekday.mask(of: [.wednesday, .sunday])
        XCTAssertEqual(try engine.nextOccurrence(days: custom, time: time, in: utc, from: monday),
                       date("2026-09-02T18:00:00Z"))
        XCTAssertEqual(try engine.previousOccurrence(days: Weekday.workdays, time: time, in: utc, before: monday),
                       date("2026-08-28T18:00:00Z"))
        XCTAssertThrowsError(try engine.nextOccurrence(days: 0, time: time, in: utc, from: monday))
    }

    func testNonexistentAndRepeatedLocalTimes() throws {
        let gap = CivilDate(year: 2026, month: 3, day: 8)
        let overlap = CivilDate(year: 2026, month: 11, day: 1)
        XCTAssertEqual(try engine.wallDate(gap, LocalTime(hour: 2, minute: 30), in: newYork),
                       date("2026-03-08T07:30:00Z"))
        XCTAssertEqual(try engine.wallDate(overlap, LocalTime(hour: 1, minute: 30), in: newYork),
                       date("2026-11-01T05:30:00Z"))
        XCTAssertEqual(try engine.adjust(date("2026-11-02T06:30:00Z"), parts: TimeParts(days: 1), subtract: true,
                                         in: newYork), date("2026-11-01T06:30:00Z"))
        XCTAssertEqual(try engine.nextOccurrence(days: Weekday.sunday.bit, time: LocalTime(hour: 1, minute: 30),
                                                  in: newYork, from: date("2026-11-01T05:31:00Z")),
                       date("2026-11-08T06:30:00Z"))
    }

    func testHalfHourDSTGapAndSkippedDay() throws {
        let lordHowe = try engine.zone("Australia/Lord_Howe")
        let gap = CivilDate(year: 2026, month: 10, day: 4)
        let local = try engine.wallDate(gap, LocalTime(hour: 2, minute: 15), in: lordHowe)
        XCTAssertEqual(engine.localTime(local, in: lordHowe), LocalTime(hour: 2, minute: 45))
        let apia = try engine.zone("Pacific/Apia")
        let skipped = CivilDate(year: 2011, month: 12, day: 30)
        XCTAssertEqual(try engine.startOfDay(skipped, in: apia), date("2011-12-30T10:00:00Z"))
        XCTAssertEqual(try engine.previousOccurrence(days: Weekday.friday.bit, time: .noon, in: apia,
                                                      before: date("2011-12-30T22:00:00Z")),
                       date("2011-12-23T22:00:00Z"))
    }

    func testDayWindowUsesSavedZoneAndNextMidnight() throws {
        let noon = date("2026-08-30T04:00:00Z")
        let window = try engine.period(.day, in: shanghai, at: noon)
        XCTAssertEqual(window.start, date("2026-08-29T16:00:00Z"))
        XCTAssertEqual(engine.progress(window, at: noon).fraction, 0.5, accuracy: 0.00001)
        XCTAssertEqual(engine.progress(window, at: window.end).fraction, 1)
    }

    func testWeekStartsMondayInConfiguredZone() throws {
        let sunday = date("2026-09-06T23:59:59Z")
        let window = try engine.period(.week, in: utc, at: sunday)
        XCTAssertEqual(window.start, date("2026-08-31T00:00:00Z"))
        XCTAssertEqual(window.end, date("2026-09-07T00:00:00Z"))
        XCTAssertGreaterThan(engine.progress(window, at: sunday).fraction, 0.99999)
        XCTAssertLessThan(engine.progress(window, at: sunday).fraction, 1)
    }

    func testMonthAndYearWindowsUseRealLengths() throws {
        let leap = date("2024-02-28T00:00:00Z")
        let month = try engine.period(.month, in: utc, at: leap)
        let year = try engine.period(.year, in: utc, at: leap)
        XCTAssertEqual(month.start, date("2024-02-01T00:00:00Z"))
        XCTAssertEqual(month.end.timeIntervalSince(month.start), 29 * 86_400)
        XCTAssertEqual(year.start, date("2024-01-01T00:00:00Z"))
        XCTAssertEqual(year.end.timeIntervalSince(year.start), 366 * 86_400)
        XCTAssertEqual(try engine.period(.month, in: utc, at: date("2026-12-31T23:59:59Z")).end,
                       date("2027-01-01T00:00:00Z"))
    }

    func testCachedGregorianLensWindowsRollOverAtActualBoundaries() throws {
        let samples: [(kind: LensKind, zone: TimeZone, boundary: String, duration: TimeInterval)] = [
            (.day, newYork, "2026-03-09T04:00:00Z", 23 * 3_600),
            (.week, newYork, "2026-03-09T04:00:00Z", 7 * 86_400 - 3_600),
            (.month, utc, "2026-03-01T00:00:00Z", 28 * 86_400),
            (.month, utc, "2024-03-01T00:00:00Z", 29 * 86_400),
            (.month, utc, "2026-05-01T00:00:00Z", 30 * 86_400),
            (.month, utc, "2027-01-01T00:00:00Z", 31 * 86_400),
            (.year, utc, "2025-01-01T00:00:00Z", 366 * 86_400),
            (.year, utc, "2027-01-01T00:00:00Z", 365 * 86_400),
        ]
        for sample in samples {
            let end = date(sample.boundary)
            let before = end.addingTimeInterval(-1)
            let lens = Lens(kind: sample.kind, title: "", zoneID: sample.zone.identifier, createdAt: before, updatedAt: before)
            var cache: LensProgressWindow?
            let last = try engine.lensProgress(lens, at: before, workSchedule: nil, cachedWindow: &cache)
            XCTAssertEqual(last.window?.start, end.addingTimeInterval(-sample.duration))
            XCTAssertEqual(last.window?.end, end)
            XCTAssertEqual(last.fraction, (sample.duration - 1) / sample.duration)
            let first = try engine.lensProgress(lens, at: end, workSchedule: nil, cachedWindow: &cache)
            XCTAssertEqual(first.window?.start, end)
            XCTAssertEqual(first.fraction, 0)
            XCTAssertEqual(try engine.lensProgress(lens, at: before, workSchedule: nil, cachedWindow: &cache), last)
        }
    }

    func testProgressClampsAndReportsElapsedRemaining() throws {
        let start = date("2026-02-01T00:00:00Z")
        let end = date("2026-03-01T00:00:00Z")
        let window = try TimeWindow(start, end)
        XCTAssertEqual(engine.progress(window, at: start.addingTimeInterval(-60)).state, .beforeStart)
        XCTAssertEqual(engine.progress(window, at: start.addingTimeInterval(-60)).elapsed, 0)
        XCTAssertEqual(engine.progress(window, at: end.addingTimeInterval(60)).state, .complete)
        XCTAssertEqual(engine.progress(window, at: end.addingTimeInterval(60)).remaining, 0)
        XCTAssertThrowsError(try TimeWindow(start, start))
        XCTAssertThrowsError(try TimeWindow(end, start))
    }

    func testWorkdayBeforeAfterAndWeekend() throws {
        let schedule = WorkSchedule(settings: WorkScheduleSettings(), zone: utc)
        func work(_ instant: String) throws -> TimeProgress {
            let now = date(instant)
            return try schedule.phase(at: now).progress(at: now)
        }
        let before = try work("2026-08-31T08:00:00Z")
        XCTAssertEqual(before.state, .beforeStart)
        XCTAssertEqual(before.fraction, 0)
        let after = try work("2026-08-31T19:00:00Z")
        XCTAssertEqual(after.state, .complete)
        XCTAssertEqual(after.fraction, 1)
        let weekend = try work("2026-09-05T12:00:00Z")
        XCTAssertEqual(weekend, .inactive)
    }

    func testOvernightUsesPreviousValidShiftUntilNextStart() throws {
        let settings = WorkScheduleSettings(start: LocalTime(hour: 22, minute: 0),
                                            end: LocalTime(hour: 6, minute: 0), deductLunch: false)
        let schedule = WorkSchedule(settings: settings, zone: utc)
        func work(_ instant: String) throws -> TimeProgress {
            let now = date(instant)
            return try schedule.phase(at: now).progress(at: now)
        }
        let atStart = try work("2026-09-04T22:00:00Z")
        XCTAssertEqual(atStart.state, .active)
        XCTAssertEqual(atStart.fraction, 0)
        let overnight = try work("2026-09-05T02:00:00Z")
        XCTAssertEqual(overnight.fraction, 0.5)
        XCTAssertEqual(overnight.window?.start, date("2026-09-04T22:00:00Z"))
        XCTAssertEqual(try work("2026-09-05T06:00:00Z").state, .complete)
        XCTAssertEqual(try work("2026-09-05T06:00:00Z").fraction, 1)
        XCTAssertEqual(try work("2026-09-01T20:00:00Z").state, .complete)
        XCTAssertEqual(try work("2026-08-31T20:00:00Z").state, .beforeStart)
    }

    func testWorkDSTCanInvalidatePreviouslyWellFormedClockRange() throws {
        let settings = WorkScheduleSettings(start: LocalTime(hour: 2, minute: 30),
                                            end: LocalTime(hour: 3, minute: 0), weekdays: Weekday.all)
        let schedule = WorkSchedule(settings: settings, zone: newYork)
        let now = date("2026-03-08T07:00:00Z")
        XCTAssertNil(schedule.shift(on: engine.civilDate(now, in: newYork)))
        XCTAssertEqual(try schedule.phase(at: now).progress(at: now), .inactive)
    }

    func testLunarLeapMonthAndCorrected2027Boundary() throws {
        let provider = FoundationLunarCalendar()
        let leap = try provider.boundaries(at: date("2025-08-30T05:00:00Z"), zone: shanghai)
        XCTAssertEqual(leap.start, date("2025-01-28T16:00:00Z"))
        XCTAssertEqual(leap.end, date("2026-02-16T16:00:00Z"))
        XCTAssertEqual(leap.end.timeIntervalSince(leap.start) / 86_400, 384)
        let recent = try provider.boundaries(at: date("2026-08-30T05:00:00Z"), zone: shanghai)
        XCTAssertEqual(recent.start, leap.end)
        XCTAssertEqual(recent.end, date("2027-02-05T16:00:00Z"))
        let next = try provider.boundaries(at: recent.end, zone: shanghai)
        XCTAssertEqual(next.start, recent.end)
    }

    func testLunarManualBoundariesAndPartialOverride() throws {
        let now = date("2025-08-10T00:00:00Z")
        let provider = FakeLunar(window: try TimeWindow(date("2025-01-29T00:00:00Z"), date("2026-02-17T00:00:00Z")))
        let engine = TimeEngine(lunar: provider)
        let manualStart = CivilDate(year: 2025, month: 1, day: 30)
        let manualEnd = CivilDate(year: 2026, month: 2, day: 18)
        let manual = try engine.lunarWindow(at: now, in: utc, start: manualStart, end: manualEnd)
        XCTAssertEqual(manual.start, date("2025-01-30T00:00:00Z"))
        XCTAssertEqual(manual.end, date("2026-02-18T00:00:00Z"))
        XCTAssertEqual(try engine.lunarWindow(at: now, in: utc, start: manualStart, end: nil).end, provider.window.end)
        XCTAssertThrowsError(try engine.lunarWindow(at: now, in: utc, start: manualEnd, end: nil))
    }

    func testCachedLunarLensRefreshesAutomaticBoundaryWithManualEnd() throws {
        let boundary = date("2026-02-16T16:00:00Z")
        let before = boundary.addingTimeInterval(-1)
        var lens = Lens(kind: .lunarYear, title: "", zoneID: shanghai.identifier, createdAt: before, updatedAt: before)
        var cache: LensProgressWindow?
        let leap = try engine.lensProgress(lens, at: before, workSchedule: nil, cachedWindow: &cache)
        XCTAssertEqual(leap.window?.start, date("2025-01-28T16:00:00Z"))
        XCTAssertEqual(leap.window?.end, boundary)
        XCTAssertEqual(leap.fraction, (384 * 86_400 - 1) / (384 * 86_400))
        let next = try engine.lensProgress(lens, at: boundary, workSchedule: nil, cachedWindow: &cache)
        XCTAssertEqual(next.window?.start, boundary)
        XCTAssertEqual(next.fraction, 0)

        lens.manualLunarEnd = CivilDate(year: 2027, month: 2, day: 7)
        cache = nil
        let partial = try engine.lensProgress(lens, at: before, workSchedule: nil, cachedWindow: &cache)
        XCTAssertEqual(partial.window?.end, date("2027-02-06T16:00:00Z"))
        let rolled = try engine.lensProgress(lens, at: boundary, workSchedule: nil, cachedWindow: &cache)
        XCTAssertEqual(rolled.window?.start, boundary)
        XCTAssertEqual(rolled.window?.end, partial.window?.end)
        XCTAssertEqual(rolled.fraction, 0)
    }

    func testDifferenceDirectionAndTotalHours() throws {
        let backward = try difference("2026-08-30T13:00:00Z", "2025-08-30T13:00:00Z")
        XCTAssertEqual(backward.direction, .backward)
        XCTAssertEqual(backward.calendar, TimeParts(years: 1))
        XCTAssertEqual(try difference("2026-08-31T01:02:03Z", "2026-08-31T01:02:03Z"), TimeDifference())
        XCTAssertEqual(try difference("2026-01-01T15:00:00Z", "2026-01-02T15:00:00Z",
                                      zone: engine.zone("Asia/Tokyo")).totalDays, TimeParts(days: 1))
    }

    func testAdditionAndSubtractionUseSequentialMonthEndRules() throws {
        XCTAssertEqual(try engine.adjust(date("2024-02-29T12:00:00Z"), parts: TimeParts(years: 1, months: 1, days: 1, hours: 2),
                                         in: utc), date("2025-03-29T14:00:00Z"))
        XCTAssertEqual(try engine.adjust(date("2026-03-31T12:00:00Z"), parts: TimeParts(months: 1, days: 1, hours: 2),
                                         subtract: true, in: utc), date("2026-02-27T10:00:00Z"))
        XCTAssertEqual(try engine.adjust(date("2025-01-31T10:00:00Z"), parts: TimeParts(months: 1, days: 1),
                                         in: utc), date("2025-03-01T10:00:00Z"))
        XCTAssertThrowsError(try engine.adjust(.now, parts: TimeParts(days: -1), in: utc))
        XCTAssertThrowsError(try engine.adjust(.now, parts: TimeParts(years: 999_999_999), in: utc))
    }

    func testCalendarDayAndHourUnitsDivergeAcrossDST() throws {
        let base = date("2026-03-07T17:00:00Z")
        let next = try engine.adjust(base, parts: TimeParts(days: 1), in: newYork)
        XCTAssertEqual(next, date("2026-03-08T16:00:00Z"))
        XCTAssertEqual(try engine.adjust(base, parts: TimeParts(hours: 24), in: newYork), date("2026-03-08T17:00:00Z"))
        for (dateString, hours) in [("2026-03-08T07:00:00Z", 23), ("2026-11-01T07:00:00Z", 25)] {
            let window = try engine.period(.day, in: newYork, at: date(dateString))
            let snapshot = try engine.difference(from: window.start, to: window.end, in: newYork)
            XCTAssertEqual(snapshot.totalDays, TimeParts(days: 1))
            XCTAssertEqual(snapshot.totalHours, hours)
        }
    }

    func testDeviceZoneInjectionDoesNotChangeExplicitZone() throws {
        let now = date("2026-01-01T14:00:00Z")
        let adapted = TimeEngine(clock: { now }, zoneProvider: { TimeZone(identifier: "Asia/Singapore")! })
        XCTAssertEqual(adapted.deviceZone.identifier, "Asia/Singapore")
        XCTAssertEqual(try adapted.nextOccurrence(days: Weekday.all, time: LocalTime(hour: 8, minute: 0), in: utc),
                       date("2026-01-02T08:00:00Z"))
    }
}

private struct FakeLunar: LunarYearBoundaryProviding {
    let window: TimeWindow
    func boundaries(at date: Date, zone: TimeZone) throws -> TimeWindow { window }
}
