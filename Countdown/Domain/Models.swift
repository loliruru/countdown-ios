import Foundation

enum EventKind: String, CaseIterable, Codable, Sendable {
    case countdown, countUp
}

enum DisplayStyle: String, CaseIterable, Codable, Sendable {
    case calendar, totalDays
}

enum Weekday: Int, CaseIterable, Codable, Identifiable, Sendable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    var id: Int { rawValue }
    var bit: Int { 1 << (rawValue - 1) }
    static let all = mask(of: allCases)
    static let workdays = mask(of: [.monday, .tuesday, .wednesday, .thursday, .friday])
    static let weekend = mask(of: [.saturday, .sunday])

    static func mask(of days: [Self]) -> Int {
        days.reduce(0) { $0 | $1.bit }
    }

    static func fromFoundation(_ value: Int) -> Self? {
        Self(rawValue: (value + 5) % 7 + 1)
    }
}

struct CivilDate: Codable, Hashable, Sendable {
    let year: Int
    let month: Int
    let day: Int
}

struct LocalTime: Codable, Hashable, Comparable, Sendable {
    static let midnight = LocalTime(hour: 0, minute: 0)
    static let noon = LocalTime(hour: 12, minute: 0)
    static let nanosPerSecond: Int64 = 1_000_000_000
    static let nanosPerDay: Int64 = 86_400 * nanosPerSecond

    let nanos: Int64

    init(hour: Int, minute: Int, second: Int = 0, nanosecond: Int = 0) {
        nanos = Int64(hour * 3_600 + minute * 60 + second) * Self.nanosPerSecond + Int64(nanosecond)
    }

    init?(nanos: Int64) {
        guard (0..<Self.nanosPerDay).contains(nanos) else { return nil }
        self.nanos = nanos
    }

    private var wholeSeconds: Int { Int(nanos / Self.nanosPerSecond) }
    var hour: Int { wholeSeconds / 3_600 }
    var minute: Int { wholeSeconds / 60 % 60 }
    var second: Int { wholeSeconds % 60 }
    var seconds: TimeInterval { Double(nanos) / Double(Self.nanosPerSecond) }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.nanos < rhs.nanos }
}

enum EventIcon: Codable, Equatable, Sendable {
    case symbol(String)
    case emoji(String)
    case photo(String)

    var isValid: Bool {
        switch self {
        case .symbol(let value), .emoji(let value), .photo(let value):
            !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var photoID: String? {
        if case .photo(let value) = self { value } else { nil }
    }
}

enum EventColor: String, CaseIterable, Codable, Sendable {
    case inherited, iris, sea, dusk, rose, slate
}

struct Event: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var kind: EventKind
    var title = ""
    var anchor: Date?
    var zoneID: String
    var weekdays = 0
    var repeatTime: LocalTime?
    var display: DisplayStyle = .calendar
    var icon: EventIcon = .symbol("calendar")
    var backgroundID: String?
    var color: EventColor = .inherited
    var sortOrder = 0
    var createdAt: Date
    var updatedAt: Date

    var repeats: Bool { repeatTime != nil }
}

enum LensKind: String, CaseIterable, Codable, Sendable {
    case day, week, month, year, work, lunarYear, custom

    static let builtIns: [Self] = [.day, .week, .month, .year, .work, .lunarYear]
}

enum InactiveWork: String, CaseIterable, Codable, Sendable {
    case show, hide
}

struct Lens: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var kind: LensKind
    var title: String
    var start: Date?
    var end: Date?
    var zoneID: String
    var workdays = Weekday.workdays
    var workStart = LocalTime(hour: 9, minute: 0)
    var workEnd = LocalTime(hour: 18, minute: 0)
    var inactiveWork: InactiveWork = .show
    var manualLunarStart: CivilDate?
    var manualLunarEnd: CivilDate?
    var icon: EventIcon = .symbol("calendar")
    var isVisible = true
    var sortOrder = 0
    var createdAt: Date
    var updatedAt: Date

    static func defaults(zoneID: String, now: Date, inactiveWork: InactiveWork) -> [Self] {
        let names = ["本日", "本周", "本月", "本年", "今日工作", "中国农历年度"]
        let icons = ["clock", "calendar", "calendar", "star", "work", "holiday"]
        return LensKind.builtIns.enumerated().map { index, kind in
            Lens(kind: kind, title: names[index], zoneID: zoneID, inactiveWork: inactiveWork,
                 icon: .symbol(icons[index]), sortOrder: index, createdAt: now, updatedAt: now)
        }
    }
}

enum CalculatorOperation: String, CaseIterable, Codable, Sendable {
    case difference, future, past
}

struct CalculatorInput: Codable, Equatable, Sendable {
    var operation: CalculatorOperation = .difference
    var first: Date
    var second: Date
    var base: Date
    var zoneID: String
    var parts = TimeParts()
}
