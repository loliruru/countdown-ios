import Foundation

enum TimeText {
    private static let gregorian = Calendar(identifier: .gregorian)

    enum Duration: Equatable {
        case zero, underMinute, minutes(Int)

        init(_ value: TimeInterval) {
            let seconds = Int(max(0, value))
            switch seconds {
            case 0: self = .zero
            case 1..<60: self = .underMinute
            default:
                let minutes = seconds / 60
                // When days and hours are both shown, minutes cannot change the label.
                self = .minutes(minutes >= 1_440 && minutes % 1_440 >= 60 ? minutes / 60 * 60 : minutes)
            }
        }

        var text: String {
            switch self {
            case .zero: "0分钟"
            case .underMinute: "不足1分钟"
            case .minutes(let minutes):
                [(minutes / 1_440, "天"), (minutes % 1_440 / 60, "小时"), (minutes % 60, "分钟")]
                    .filter { $0.0 > 0 }.map { "\($0.0)\($0.1)" }.joined(separator: " ")
            }
        }
    }

    private static let lensPercentStyles: [LensKind: FloatingPointFormatStyle<Double>.Percent] = [
        .day: lensPercentStyle(digits: 3),
        .week: lensPercentStyle(digits: 4),
        .month: lensPercentStyle(digits: 4),
        .year: lensPercentStyle(digits: 5),
        .work: lensPercentStyle(digits: 2),
        .lunarYear: lensPercentStyle(digits: 5),
    ]

    private static func lensPercentStyle(digits: Int) -> FloatingPointFormatStyle<Double>.Percent {
        .percent.precision(.fractionLength(digits)).rounded(rule: .toNearestOrAwayFromZero)
    }

    static func date(_ date: Date, zoneID: String, seconds: Bool = false) -> String {
        let zone = TimeZone(identifier: zoneID) ?? .current
        return date.formatted(Date.FormatStyle(
            date: .abbreviated, time: seconds ? .standard : .shortened,
            locale: .autoupdatingCurrent, calendar: gregorian, timeZone: zone
        ))
    }

    static func weekday(_ day: Weekday) -> String {
        switch day {
        case .monday: "一"
        case .tuesday: "二"
        case .wednesday: "三"
        case .thursday: "四"
        case .friday: "五"
        case .saturday: "六"
        case .sunday: "日"
        }
    }

    static func clock(_ time: LocalTime) -> String {
        "\(two(time.hour)):\(two(time.minute))"
    }

    static func two(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    static func rule(_ event: Event) -> String {
        guard let time = event.repeatTime else { return "单次" }
        let choice = RepeatChoice(event: event)
        let label = choice == .custom
            ? Weekday.allCases.filter { event.weekdays & $0.bit != 0 }.map { "周" + weekday($0) }.joined(separator: "、")
            : choice.label
        return label + " · " + clock(time)
    }

    static func percentage(_ value: Double) -> String {
        let fraction = min(1, max(0, value))
        if fraction == 0 { return "0%" }
        if fraction == 1 { return "100%" }
        return fraction.formatted(.percent.precision(.fractionLength(fraction < 0.01 ? 2 : 1)))
    }

    static func lensPercentage(_ value: Double, kind: LensKind, locale: Locale) -> String {
        guard let style = lensPercentStyles[kind] else { return percentage(value) }
        let fraction = min(1, max(0, value))
        return fraction.formatted(style.locale(locale))
    }

    static func parts(_ parts: TimeParts, style: DisplayStyle) -> String {
        let clock = "\(parts.hours)小时 \(parts.minutes)分钟 \(parts.seconds)秒"
        switch style {
        case .calendar: return "\(parts.years)年 \(parts.months)月 \(parts.days)天 " + clock
        case .totalDays: return "\(parts.days)天 " + clock
        }
    }

    static func eventKind(_ kind: EventKind) -> String {
        kind == .countdown ? "倒计时" : "正数时"
    }

    static func lensKind(_ kind: LensKind) -> String {
        switch kind {
        case .day: "本日"
        case .week: "本周"
        case .month: "本月"
        case .year: "本年"
        case .work: "今日工作"
        case .lunarYear: "中国农历年度"
        case .custom: "自定义区间"
        }
    }

    static func operation(_ operation: CalculatorOperation) -> String {
        switch operation {
        case .difference: "日期差"
        case .future: "未来推算"
        case .past: "过去推算"
        }
    }
}
