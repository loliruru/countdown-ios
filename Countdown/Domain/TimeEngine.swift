import Foundation

struct TimeParts: Equatable, Codable, Sendable {
    var years = 0
    var months = 0
    var days = 0
    var hours = 0
    var minutes = 0
    var seconds = 0

    var nonnegative: Bool {
        [years, months, days, hours, minutes, seconds].allSatisfy { $0 >= 0 }
    }
}

enum TimeError: LocalizedError, Equatable {
    case invalidDate, invalidZone, invalidRange, invalidSchedule, noOccurrence, unsupportedLunarYear

    var errorDescription: String? {
        switch self {
        case .invalidDate: "日期超出可计算范围。"
        case .invalidZone: "无法读取此项目保存的时区。"
        case .invalidRange: "结束时间必须晚于开始时间。"
        case .invalidSchedule: "请选择至少一个星期，且开始与结束时间须不同。"
        case .noOccurrence: "无法找到符合规则的发生时间。"
        case .unsupportedLunarYear: "无法确定这一年的农历边界。"
        }
    }
}

enum DifferenceDirection: Equatable, Sendable { case forward, backward, zero }
enum TimerState: Equatable, Sendable { case pending, running, complete }

struct TimeDifference: Equatable, Sendable {
    var direction: DifferenceDirection = .zero
    var calendar = TimeParts()
    var totalDays = TimeParts()
    var elapsed: TimeInterval = 0
    var totalHours: Int { Int(elapsed / 3_600) }
}

struct TimeSnapshot: Equatable, Sendable {
    let state: TimerState
    var difference = TimeDifference()
}

struct EventFrame: Equatable, Sendable {
    let timestamp: Date
    let snapshot: TimeSnapshot
    let fraction: Double?
    let cycleEnds: Date?
}

struct TimeWindow: Equatable, Sendable {
    let start: Date
    let end: Date

    init(_ start: Date, _ end: Date) throws {
        guard start < end, end.timeIntervalSince(start).isFinite else { throw TimeError.invalidRange }
        self.start = start
        self.end = end
    }
}

enum ProgressState: Equatable, Sendable { case beforeStart, active, complete, inactive }

struct TimeProgress: Equatable, Sendable {
    let state: ProgressState
    let window: TimeWindow?
    let fraction: Double
    let elapsed: TimeInterval
    let remaining: TimeInterval

    static let inactive = Self(state: .inactive, window: nil, fraction: 0, elapsed: 0, remaining: 0)
}

struct LensProgressWindow {
    let window: TimeWindow?
    // Fixed intervals have no expiration. Rolling periods are valid up to, but not including, the next boundary.
    let validDates: Range<Date>?
}

protocol LunarYearBoundaryProviding: Sendable {
    func boundaries(at date: Date, zone: TimeZone) throws -> TimeWindow
}

struct TimeEngine: Sendable {
    static let utc = TimeZone(secondsFromGMT: 0)!
    private let clock: @Sendable () -> Date
    private let gregorian: Calendar
    private let zoneProvider: @Sendable () -> TimeZone
    private let lunar: any LunarYearBoundaryProviding

    init(
        clock: @escaping @Sendable () -> Date = { Date() },
        calendar: Calendar = Calendar(identifier: .gregorian),
        zoneProvider: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
        lunar: any LunarYearBoundaryProviding = FoundationLunarCalendar()
    ) {
        self.clock = clock
        gregorian = calendar
        self.zoneProvider = zoneProvider
        self.lunar = lunar
    }

    var now: Date { clock() }
    var deviceZone: TimeZone { zoneProvider() }

    func zone(_ id: String) throws -> TimeZone {
        guard let zone = TimeZone(identifier: id) else { throw TimeError.invalidZone }
        return zone
    }

    func calendar(in zone: TimeZone) -> Calendar {
        var calendar = gregorian
        calendar.timeZone = zone
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    func civilDate(_ date: Date, in zone: TimeZone) -> CivilDate {
        let parts = calendar(in: zone).dateComponents([.era, .year, .month, .day], from: date)
        let year = parts.year ?? 1
        return CivilDate(year: parts.era == 0 ? 1 - year : year, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    func localTime(_ date: Date, in zone: TimeZone) -> LocalTime {
        let parts = calendar(in: zone).dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        return LocalTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0, second: parts.second ?? 0,
                         nanosecond: max(0, min(parts.nanosecond ?? 0, 999_999_999)))
    }

    func wallDate(_ day: CivilDate, _ time: LocalTime, in zone: TimeZone, preferredOffset: Int? = nil) throws -> Date {
        guard (0..<LocalTime.nanosPerDay).contains(time.nanos) else { throw TimeError.invalidDate }
        let wall = try civilMidnight(day).addingTimeInterval(time.seconds)
        // Interpret the civil fields on a UTC timeline, then try the offsets on either side
        // of the local day. Comparing the actual offsets identifies repeats and gaps.
        let offsets = Set([-2, -1, 0, 1, 2].map {
            zone.secondsFromGMT(for: wall.addingTimeInterval(Double($0) * 86_400))
        })
        var exact: [(Date, Int)] = []
        var later: [(Date, Int)] = []
        for offset in offsets {
            let candidate = wall.addingTimeInterval(-Double(offset))
            let adjustment = zone.secondsFromGMT(for: candidate) - offset
            if adjustment == 0 {
                exact.append((candidate, offset))
            } else if adjustment > 0 {
                later.append((candidate, adjustment))
            }
        }

        if let preferredOffset, let match = exact.first(where: { $0.1 == preferredOffset }) {
            return match.0
        }
        if let match = exact.min(by: { $0.0 < $1.0 }) { return match.0 }
        if let match = later.min(by: { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }) { return match.0 }
        throw TimeError.invalidDate
    }

    func startOfDay(_ day: CivilDate, in zone: TimeZone) throws -> Date {
        let first = try wallDate(day, .midnight, in: zone)
        return calendar(in: zone).startOfDay(for: first)
    }

    func addCivilDays(_ value: Int, to day: CivilDate) throws -> CivilDate {
        let midnight = try civilMidnight(day)
        guard let result = calendar(in: Self.utc).date(byAdding: .day, value: value, to: midnight) else {
            throw TimeError.invalidDate
        }
        let resolved = civilDate(result, in: Self.utc)
        _ = try civilMidnight(resolved)
        return resolved
    }

    func countdown(target: Date, in zone: TimeZone, at date: Date? = nil) throws -> TimeSnapshot {
        let date = date ?? now
        guard date < target else { return TimeSnapshot(state: .complete) }
        return try TimeSnapshot(state: .running, difference: difference(from: date, to: target, in: zone))
    }

    func countUp(start: Date, in zone: TimeZone, at date: Date? = nil) throws -> TimeSnapshot {
        let date = date ?? now
        guard date >= start else { return TimeSnapshot(state: .pending) }
        return try TimeSnapshot(state: .running, difference: difference(from: start, to: date, in: zone))
    }

    func eventFrame(_ event: Event, at date: Date? = nil) throws -> EventFrame {
        let date = date ?? now
        let zone = try zone(event.zoneID)
        if let time = event.repeatTime {
            let target = try nextOccurrence(days: event.weekdays, time: time, in: zone, from: date)
            let previous = try previousOccurrence(days: event.weekdays, time: time, in: zone, before: target)
            let fraction = try progress(TimeWindow(previous, target), at: date).fraction
            let snapshot = try countdown(target: target, in: zone, at: date)
            return EventFrame(timestamp: target, snapshot: snapshot, fraction: fraction, cycleEnds: target)
        }

        guard let anchor = event.anchor else { throw TimeError.invalidDate }
        if event.kind == .countUp {
            let snapshot = try countUp(start: anchor, in: zone, at: date)
            return EventFrame(timestamp: anchor, snapshot: snapshot, fraction: nil, cycleEnds: nil)
        }

        let snapshot = try countdown(target: anchor, in: zone, at: date)
        let fraction = if snapshot.state == .complete {
            1.0
        } else if let window = try? TimeWindow(event.createdAt, anchor) {
            progress(window, at: date).fraction
        } else {
            0.0
        }
        return EventFrame(timestamp: anchor, snapshot: snapshot, fraction: fraction, cycleEnds: anchor)
    }

    func difference(from: Date, to: Date, in zone: TimeZone) throws -> TimeDifference {
        guard from != to else { return TimeDifference() }
        let start = min(from, to)
        let end = max(from, to)
        let startDay = civilDate(start, in: zone)
        let endDay = civilDate(end, in: zone)
        var cursor = start

        // java.time ChronoUnit.YEARS on LocalDate truncates incomplete anniversaries
        // before the clock-time check. Months start from the two year/month pairs.
        let yearsByDate = endDay.year - startDay.year
        let anniversaryPassed = (endDay.month, endDay.day) >= (startDay.month, startDay.day)
        let years = try fitting(.year, estimate: yearsByDate - (anniversaryPassed ? 0 : 1),
                                from: cursor, to: end, in: zone).count
        cursor = try addingCalendar(.year, years, to: cursor, in: zone)
        let afterYears = civilDate(cursor, in: zone)
        let monthsByDate = (endDay.year - afterYears.year) * 12 + endDay.month - afterYears.month
        let months = try fitting(.month, estimate: monthsByDate, from: cursor, to: end, in: zone)
        cursor = months.date
        let daysByDate = try civilDayDistance(civilDate(cursor, in: zone), endDay)
        let calendarDays = try fitting(.day, estimate: daysByDate, from: cursor, to: end, in: zone)
        var calendarParts = clockParts(end.timeIntervalSince(calendarDays.date))
        calendarParts.years = years
        calendarParts.months = months.count
        calendarParts.days = calendarDays.count

        let totalByDate = try civilDayDistance(startDay, endDay)
        var total = try fitting(.day, estimate: totalByDate, from: start, to: end, in: zone)
        while let next = try? addingCalendar(.day, total.count + 1, to: start, in: zone), next <= end {
            total = (total.count + 1, next)
        }
        var totalParts = clockParts(end.timeIntervalSince(total.date))
        totalParts.days = total.count
        return TimeDifference(direction: to > from ? .forward : .backward, calendar: calendarParts,
                              totalDays: totalParts, elapsed: end.timeIntervalSince(start))
    }

    func nextOccurrence(days: Int, time: LocalTime, in zone: TimeZone, from date: Date? = nil) throws -> Date {
        try occurrence(days: days, time: time, in: zone, from: date ?? now, upcoming: true)
    }

    func previousOccurrence(days: Int, time: LocalTime, in zone: TimeZone, before date: Date) throws -> Date {
        try occurrence(days: days, time: time, in: zone, from: date, upcoming: false)
    }

    func adjust(_ base: Date, parts: TimeParts, subtract: Bool = false, in zone: TimeZone) throws -> Date {
        guard parts.nonnegative else { throw TimeError.invalidDate }
        let sign = subtract ? -1 : 1
        var date = base
        for (unit, value) in [(Calendar.Component.year, parts.years), (.month, parts.months), (.day, parts.days)] {
            date = try addingCalendar(unit, sign * value, to: date, in: zone)
        }
        for (value, seconds) in [(parts.hours, 3_600.0), (parts.minutes, 60.0), (parts.seconds, 1.0)] {
            date = date.addingTimeInterval(Double(value) * seconds * Double(sign))
            guard date.timeIntervalSinceReferenceDate.isFinite else { throw TimeError.invalidDate }
            _ = try civilMidnight(civilDate(date, in: zone))
        }
        return date
    }

    func period(_ kind: LensKind, in zone: TimeZone, at date: Date) throws -> TimeWindow {
        let today = civilDate(date, in: zone)
        let start: CivilDate
        let end: CivilDate
        switch kind {
        case .day:
            start = today
            end = try addCivilDays(1, to: today)
        case .week:
            let day = try weekday(today)
            start = try addCivilDays(1 - day.rawValue, to: today)
            end = try addCivilDays(7, to: start)
        case .month:
            start = CivilDate(year: today.year, month: today.month, day: 1)
            end = CivilDate(year: today.year + (today.month == 12 ? 1 : 0), month: today.month % 12 + 1, day: 1)
        case .year:
            start = CivilDate(year: today.year, month: 1, day: 1)
            end = CivilDate(year: today.year + 1, month: 1, day: 1)
        default: throw TimeError.invalidRange
        }
        return try TimeWindow(startOfDay(start, in: zone), startOfDay(end, in: zone))
    }

    func progress(_ window: TimeWindow, at date: Date) -> TimeProgress {
        let span = window.end.timeIntervalSince(window.start)
        let elapsed = min(span, max(0, date.timeIntervalSince(window.start)))
        let state: ProgressState = date < window.start ? .beforeStart : date >= window.end ? .complete : .active
        return TimeProgress(state: state, window: window, fraction: elapsed / span, elapsed: elapsed,
                            remaining: span - elapsed)
    }

    func lensProgress(_ lens: Lens, at date: Date? = nil, workSchedule: WorkSchedule? = nil) throws -> TimeProgress {
        var cachedWindow: LensProgressWindow?
        return try lensProgress(lens, at: date ?? now, workSchedule: workSchedule, cachedWindow: &cachedWindow)
    }

    func lensProgress(_ lens: Lens, at date: Date, workSchedule: WorkSchedule?,
                      cachedWindow: inout LensProgressWindow?) throws -> TimeProgress {
        if cachedWindow == nil || cachedWindow?.validDates?.contains(date) == false {
            cachedWindow = try lensProgressWindow(lens, at: date, workSchedule: workSchedule)
        }
        return cachedWindow?.window.map { progress($0, at: date) } ?? .inactive
    }

    private func lensProgressWindow(_ lens: Lens, at date: Date, workSchedule: WorkSchedule?) throws -> LensProgressWindow {
        switch lens.kind {
        case .day, .week, .month, .year:
            let zone = try zone(lens.zoneID)
            let window = try period(lens.kind, in: zone, at: date)
            return LensProgressWindow(window: window, validDates: window.start..<window.end)
        case .custom:
            _ = try zone(lens.zoneID)
            guard let start = lens.start, let end = lens.end else { throw TimeError.invalidRange }
            return LensProgressWindow(window: try TimeWindow(start, end), validDates: nil)
        case .work:
            guard let workSchedule else { throw TimeError.invalidSchedule }
            let day = try period(.day, in: workSchedule.zone, at: date)
            let shift: WorkShift?
            var nextBoundary = day.end
            switch workSchedule.phase(at: date) {
            case .beforeWork(let current):
                shift = current
                nextBoundary = min(nextBoundary, current.start)
            case .working(let current):
                shift = current
                nextBoundary = min(nextBoundary, current.end)
            case .afterWork(let current, _):
                shift = current
            case .dayOff:
                shift = nil
            }
            // Today's shift takes precedence once it begins, even after an overnight shift.
            if let shift, shift.start < day.start,
               let today = workSchedule.shift(on: civilDate(date, in: workSchedule.zone)), date < today.start {
                nextBoundary = min(nextBoundary, today.start)
            }
            let window = try shift.map { try TimeWindow($0.start, $0.end) }
            return LensProgressWindow(window: window, validDates: date..<nextBoundary)
        case .lunarYear:
            let zone = try zone(lens.zoneID)
            let bounds = try lunarProgressWindow(at: date, in: zone, start: lens.manualLunarStart, end: lens.manualLunarEnd)
            return LensProgressWindow(window: bounds.window, validDates: bounds.validDates)
        }
    }

    func lunarWindow(at date: Date, in zone: TimeZone, start: CivilDate?, end: CivilDate?) throws -> TimeWindow {
        try lunarProgressWindow(at: date, in: zone, start: start, end: end).window
    }

    private func lunarProgressWindow(at date: Date, in zone: TimeZone, start: CivilDate?, end: CivilDate?) throws
        -> (window: TimeWindow, validDates: Range<Date>?) {
        if let start, let end {
            return (try TimeWindow(startOfDay(start, in: zone), startOfDay(end, in: zone)), nil)
        }
        let automatic = try lunar.boundaries(at: date, zone: zone)
        let window = try TimeWindow(start.map { try startOfDay($0, in: zone) } ?? automatic.start,
                                    end.map { try startOfDay($0, in: zone) } ?? automatic.end)
        return (window, automatic.start..<automatic.end)
    }

    private func occurrence(days: Int, time: LocalTime, in zone: TimeZone, from date: Date, upcoming: Bool) throws -> Date {
        guard days & Weekday.all != 0 else { throw TimeError.invalidSchedule }
        let today = civilDate(date, in: zone)
        // A skipped civil day can shift the target into the next date, making
        // its previous weekly occurrence eight local date boundaries away.
        for index in 0...(upcoming ? 7 : 8) {
            let day = try addCivilDays(upcoming ? index : -index, to: today)
            guard try days & weekday(day).bit != 0 else { continue }
            let candidate = try wallDate(day, time, in: zone)
            if upcoming ? candidate >= date : candidate < date { return candidate }
        }
        throw TimeError.noOccurrence
    }

    func weekday(_ day: CivilDate) throws -> Weekday {
        guard let weekday = try Weekday.fromFoundation(calendar(in: Self.utc).component(.weekday, from: civilMidnight(day))) else {
            throw TimeError.invalidDate
        }
        return weekday
    }

    private func civilMidnight(_ day: CivilDate) throws -> Date {
        // This is the fidelity limit checked by the application's date pickers and calculator.
        // A modern iPhone cannot reliably format the full java.time billion-year domain.
        guard (-9_999...9_999).contains(day.year), (1...12).contains(day.month), (1...31).contains(day.day) else {
            throw TimeError.invalidDate
        }
        let parts = DateComponents(era: day.year < 1 ? 0 : 1,
                                   year: day.year < 1 ? 1 - day.year : day.year, month: day.month, day: day.day)
        guard let date = calendar(in: Self.utc).date(from: parts), civilDate(date, in: Self.utc) == day else {
            throw TimeError.invalidDate
        }
        return date
    }

    private func civilDayDistance(_ start: CivilDate, _ end: CivilDate) throws -> Int {
        let first = try civilMidnight(start)
        let last = try civilMidnight(end)
        return Int(last.timeIntervalSince(first) / 86_400)
    }

    private func addingCalendar(_ unit: Calendar.Component, _ value: Int, to date: Date, in zone: TimeZone) throws -> Date {
        guard value != 0 else { return date }
        let day = civilDate(date, in: zone)
        let localDate: CivilDate
        switch unit {
        case .year, .month:
            let base = day.year * 12 + day.month - 1
            let (delta, deltaOverflow) = value.multipliedReportingOverflow(by: unit == .year ? 12 : 1)
            let (index, indexOverflow) = base.addingReportingOverflow(delta)
            guard !deltaOverflow, !indexOverflow, (-120_000...120_000).contains(index) else { throw TimeError.invalidDate }
            let month = (index % 12 + 12) % 12 + 1
            let year = (index - (month - 1)) / 12
            let first = CivilDate(year: year, month: month, day: 1)
            guard let range = try calendar(in: Self.utc).range(of: .day, in: .month, for: civilMidnight(first)) else {
                throw TimeError.invalidDate
            }
            localDate = CivilDate(year: year, month: month, day: min(day.day, range.count))
        case .day:
            guard (-7_400_000...7_400_000).contains(value) else { throw TimeError.invalidDate }
            localDate = try addCivilDays(value, to: day)
        default: throw TimeError.invalidDate
        }
        return try wallDate(localDate, localTime(date, in: zone), in: zone,
                            preferredOffset: zone.secondsFromGMT(for: date))
    }

    private func fitting(_ unit: Calendar.Component, estimate: Int, from: Date, to: Date, in zone: TimeZone) throws -> (count: Int, date: Date) {
        var count = max(0, estimate)
        var candidate = try addingCalendar(unit, count, to: from, in: zone)
        while candidate > to, count > 0 {
            count -= 1
            candidate = try addingCalendar(unit, count, to: from, in: zone)
        }
        return (count, candidate)
    }

    private func clockParts(_ elapsed: TimeInterval) -> TimeParts {
        let value = Int(max(0, elapsed))
        return TimeParts(hours: value / 3_600, minutes: value / 60 % 60, seconds: value % 60)
    }
}
