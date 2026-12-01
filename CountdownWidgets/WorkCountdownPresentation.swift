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
        guard from < until else { return Text(verbatim: "0:00") }
        return Text(.currentDate, format: .timer(countingDownIn: from..<until, maxPrecision: .seconds(1)))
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
    @Environment(\.locale) private var locale

    var body: some View {
        let label = WorkShift.percentage(shift.fraction(at: snapshot), locale: locale)
        Text(label)
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityLabel("工作进度")
            .accessibilityValue(Text(label))
    }
}

extension WorkCountdownPhase {
    var title: String {
        switch self {
        case .beforeWork: "未上班"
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
