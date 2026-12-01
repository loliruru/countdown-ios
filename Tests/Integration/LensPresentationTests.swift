import Foundation
import XCTest
@testable import Countdown

final class LensPresentationTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")

    func testBuiltInLensPercentagesRoundHalfUpAndClamp() {
        let samples: [(kind: LensKind, halfway: Double, rounded: String, zero: String, full: String)] = [
            (.day, 0.12345, "12.35%", "0.00%", "100.00%"),
            (.week, 0.12345, "12.35%", "0.00%", "100.00%"),
            (.month, 0.123445, "12.345%", "0.000%", "100.000%"),
            (.year, 0.1234445, "12.3445%", "0.0000%", "100.0000%"),
            (.work, 0.12345, "12.35%", "0.00%", "100.00%"),
            (.lunarYear, 0.1234445, "12.3445%", "0.0000%", "100.0000%"),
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
        let samples: [(kind: LensKind, step: TimeInterval, first: String, second: String)] = [
            (.day, 8.64, "0.01%", "0.02%"),
            (.week, 60.48, "0.01%", "0.02%"),
            (.month, 26.784, "0.001%", "0.002%"),
            (.year, 31.536, "0.0001%", "0.0002%"),
            (.work, 2.88, "0.01%", "0.02%"),
            (.lunarYear, 30.5856, "0.0001%", "0.0002%"),
        ]

        for sample in samples {
            let lens = try XCTUnwrap(lenses.first { $0.kind == sample.kind })
            let window = try XCTUnwrap(engine.lensProgress(lens, at: reference, workSchedule: workSchedule).window)
            let span = sample.kind == .work
                ? try XCTUnwrap(workSchedule.shift(on: engine.civilDate(reference, in: workSchedule.zone))).workingDuration
                : window.end.timeIntervalSince(window.start)
            var previousFraction = 0.0
            var previousLabel = label(previousFraction, sample.kind)
            var changeSeconds: [Int] = []
            var changedLabels: [String] = []

            let expectedFirst = Int(ceil(sample.step / 2))
            let expectedSecond = Int(ceil(sample.step * 1.5))
            for second in 1...expectedSecond {
                let progress = try engine.lensProgress(lens, at: window.start.addingTimeInterval(Double(second)),
                                                       workSchedule: workSchedule)
                XCTAssertEqual(progress.fraction, Double(second) / span, accuracy: 1e-15, lens.title)
                XCTAssertGreaterThan(progress.fraction, previousFraction, lens.title)
                previousFraction = progress.fraction

                let formatted = label(progress.fraction, sample.kind)
                if formatted != previousLabel {
                    changeSeconds.append(second)
                    changedLabels.append(formatted)
                    previousLabel = formatted
                }
            }

            XCTAssertEqual(changeSeconds, [expectedFirst, expectedSecond], lens.title)
            XCTAssertEqual(changedLabels, [sample.first, sample.second], lens.title)
        }
    }

    func testCustomLensUsesExistingPercentageFormat() {
        for fraction in [0.0, 0.00234, 0.12345, 0.9999, 1.0] {
            XCTAssertEqual(label(fraction, .custom), TimeText.percentage(fraction))
        }
    }

    private func label(_ fraction: Double, _ kind: LensKind) -> String {
        TimeText.lensPercentage(fraction, kind: kind, locale: locale)
    }
}
