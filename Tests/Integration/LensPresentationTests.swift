import Foundation
import Observation
import Synchronization
import XCTest
@testable import Countdown

final class LensPresentationTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")

    func testBuiltInLensPercentagesRoundHalfUpAndClamp() {
        let samples: [(kind: LensKind, halfway: Double, rounded: String, zero: String, full: String)] = [
            (.day, 0.123445, "12.345%", "0.000%", "100.000%"),
            (.week, 0.1234445, "12.3445%", "0.0000%", "100.0000%"),
            (.month, 0.1234445, "12.3445%", "0.0000%", "100.0000%"),
            (.year, 0.12344445, "12.34445%", "0.00000%", "100.00000%"),
            (.work, 0.12345, "12.35%", "0.00%", "100.00%"),
            (.lunarYear, 0.12344445, "12.34445%", "0.00000%", "100.00000%"),
        ]

        for sample in samples {
            let kind = sample.kind
            XCTAssertEqual(label(sample.halfway, kind), sample.rounded, kind.rawValue)
            XCTAssertEqual(label(-0.01, kind), sample.zero, kind.rawValue)
            XCTAssertEqual(label(1.01, kind), sample.full, kind.rawValue)
        }
    }

    func testDisplayStepsAtOneSecondSamplesForEachWindow() throws {
        let engine = TimeEngine()
        let reference = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-01T11:30:00+08:00"))
        let lenses = Lens.defaults(zoneID: "Asia/Shanghai", now: reference, inactiveWork: .show)
        let workSchedule = WorkSchedule(settings: WorkScheduleSettings(), zone: try engine.zone("Asia/Shanghai"))
        let samples: [(kind: LensKind, step: TimeInterval, digits: Int)] = [
            (.day, 0.864, 3),
            (.week, 0.6048, 4),
            (.month, 2.6784, 4),
            (.year, 3.1536, 5),
            (.work, 3.24, 2),
            (.lunarYear, 3.05856, 5),
        ]

        for sample in samples {
            let lens = try XCTUnwrap(lenses.first { $0.kind == sample.kind })
            let window = try XCTUnwrap(engine.lensProgress(lens, at: reference, workSchedule: workSchedule).window)
            let span = window.end.timeIntervalSince(window.start)
            XCTAssertEqual(span / pow(10, Double(sample.digits + 2)), sample.step, accuracy: 1e-10, lens.title)

            var cache: LensProgressWindow?
            for seconds in 0...12 {
                let elapsed = Double(seconds)
                let progress = try engine.lensProgress(lens, at: window.start.addingTimeInterval(elapsed),
                                                       workSchedule: workSchedule, cachedWindow: &cache)
                XCTAssertEqual(progress.fraction, elapsed / span, accuracy: 1e-15, lens.title)
                let units = Int((elapsed / sample.step).rounded())
                let digits = String(units)
                let decimals = String(repeating: "0", count: sample.digits - digits.count) + digits
                XCTAssertEqual(label(progress.fraction, sample.kind), "0.\(decimals)%", "\(lens.title) at \(seconds)s")
            }
        }
    }

    func testCustomLensUsesExistingPercentageFormat() {
        for fraction in [0.0, 0.00234, 0.12345, 0.9999, 1.0] {
            XCTAssertEqual(label(fraction, .custom), TimeText.percentage(fraction))
        }
    }

    @MainActor
    func testLiveReadingPublishesFractionBeforeTheSummaryMinuteChanges() throws {
        let reference = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let end = reference.addingTimeInterval(600)
        let lens = Lens(kind: .custom, title: "Live Lens", start: reference, end: end,
                        zoneID: "UTC", createdAt: reference, updatedAt: reference)
        let reading = LensReading(lens: lens, zoneID: lens.zoneID)
        let engine = TimeEngine()
        let schedule = WorkSchedule(settings: WorkScheduleSettings(), zone: TimeEngine.utc)

        reading.update(at: reference.addingTimeInterval(20), engine: engine, workSchedule: schedule)
        let summaryChanged = Mutex(false)
        withObservationTracking {
            _ = reading.summary
        } onChange: {
            summaryChanged.withLock { $0 = true }
        }

        reading.update(at: reference.addingTimeInterval(21), engine: engine, workSchedule: schedule)
        XCTAssertEqual(try XCTUnwrap(reading.fraction), 21.0 / 600, accuracy: 1e-15)
        XCTAssertFalse(summaryChanged.withLock { $0 })
        XCTAssertEqual(reading.summary?.elapsed.text, "不足1分钟")
        reading.update(at: reference.addingTimeInterval(60), engine: engine, workSchedule: schedule)
        XCTAssertTrue(summaryChanged.withLock { $0 })
        XCTAssertEqual(reading.summary?.elapsed.text, "1分钟")
        XCTAssertEqual(reading.summary?.remaining.text, "9分钟")
        XCTAssertEqual(reading.window, try TimeWindow(reference, end))
    }

    func testDurationRetainsZeroAndTheExistingTwoLargestUnits() {
        XCTAssertEqual(TimeText.Duration(0.99).text, "0分钟")
        XCTAssertEqual(TimeText.Duration(59.99).text, "不足1分钟")
        XCTAssertEqual(TimeText.Duration(86_460).text, "1天 1分钟")
        XCTAssertEqual(TimeText.Duration(90_060).text, "1天 1小时")
        XCTAssertEqual(TimeText.Duration(90_060), TimeText.Duration(90_120))
    }

    private func label(_ fraction: Double, _ kind: LensKind) -> String {
        TimeText.lensPercentage(fraction, kind: kind, locale: locale)
    }
}
