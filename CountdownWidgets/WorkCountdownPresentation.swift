import SwiftUI

struct WorkTimer: View {
    let from: Date
    let until: Date
    var alignment: TextAlignment = .leading

    var body: some View {
        Self.text(from: from, until: until)
            .monospacedDigit()
            .multilineTextAlignment(alignment)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
    }

    static func text(from: Date, until: Date) -> Text {
        Text(timerInterval: min(from, until)...until, pauseTime: until, countsDown: true, showsHours: true)
    }
}

struct WorkProgressBar: View {
    let shift: WorkShift
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            let intervals = shift.workingIntervals
            let gap: CGFloat = 2
            let trackWidth = max(0, geometry.size.width - gap * CGFloat(max(0, intervals.count - 1)))
            HStack(spacing: gap) {
                if intervals.isEmpty {
                    Capsule().fill(tint.opacity(0.22))
                }
                ForEach(intervals, id: \.start) { interval in
                    ProgressView(timerInterval: interval.start...interval.end, countsDown: false,
                                 label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .progressViewStyle(.linear)
                        .tint(tint)
                        .frame(width: trackWidth * CGFloat(interval.duration / shift.workingDuration))
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

struct WorkPercent: View {
    let shift: WorkShift
    let snapshot: Date

    var body: some View {
        TimelineView(.everyMinute) { context in
            let value = shift.percent(at: max(snapshot, context.date))
            Text(Double(value) / 100, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
                .accessibilityLabel("工作进度")
                .accessibilityValue(Text(Double(value) / 100, format: .percent.precision(.fractionLength(0))))
        }
    }
}

extension WorkCountdownPhase {
    var title: String {
        switch self {
        case .beforeWork: "距上班"
        case .working: "距下班"
        case .afterWork: "已下班"
        case .dayOff: "休息日"
        }
    }

    var symbol: String {
        switch self {
        case .beforeWork: "sunrise"
        case .working: "briefcase.fill"
        case .afterWork: "checkmark"
        case .dayOff: "moon.zzz"
        }
    }
}
