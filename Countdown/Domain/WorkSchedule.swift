import Foundation

enum WorkdayOverride: String, Codable, Sendable {
    case holiday, working
}

struct WorkScheduleSettings: Codable, Equatable, Sendable {
    var start = LocalTime(hour: 9, minute: 0)
    var end = LocalTime(hour: 18, minute: 0)
    var weekdays = Weekday.workdays
    var lunchStart = LocalTime.noon
    var lunchEnd = LocalTime(hour: 13, minute: 0)
    var deductLunch = true
    var overrides: [CivilDate: WorkdayOverride] = [:]
    var widgetEnabled = true
    var activityEnabled = false

    var validationIssue: String? {
        if [start, end, lunchStart, lunchEnd].contains(where: { LocalTime(nanos: $0.nanos) == nil }) {
            return "请选择有效的工作和午休时间。"
        }
        guard start != end else { return "上班和下班时间必须不同。" }
        if deductLunch && lunchStart == lunchEnd { return "午休开始和结束时间必须不同。" }
        return nil
    }
}

struct WorkShift: Codable, Hashable, Sendable {
    let day: CivilDate
    let start: Date
    let end: Date
    let workingIntervals: [DateInterval]

    var workingDuration: TimeInterval { workingIntervals.reduce(0) { $0 + $1.duration } }

    func fraction(at date: Date) -> Double {
        guard date < end else { return 1 }
        let duration = workingDuration
        guard duration > 0 else { return 0 }
        let elapsed = workingIntervals.reduce(0) { total, interval in
            total + min(interval.duration, max(0, date.timeIntervalSince(interval.start)))
        }
        return elapsed / duration
    }

    func percent(at date: Date) -> Int {
        Int((fraction(at: date) * 100).rounded(.down))
    }

    func circularProgressRange(at date: Date) -> ClosedRange<Date>? {
        let duration = workingDuration
        var prior: TimeInterval = 0
        for interval in workingIntervals {
            if interval.start <= date && date < interval.end {
                let effectiveStart = interval.start.addingTimeInterval(-prior)
                return effectiveStart...effectiveStart.addingTimeInterval(duration)
            }
            prior += interval.duration
        }
        return nil
    }

    static let activityLimit: TimeInterval = 8 * 3_600

    func activityStaleDate(activatedAt: Date) -> Date {
        min(end, activatedAt.addingTimeInterval(Self.activityLimit))
    }
}

enum WorkCountdownPhase: Equatable, Sendable {
    case beforeWork(WorkShift)
    case working(WorkShift)
    case afterWork(next: WorkShift?)
    case dayOff(next: WorkShift?)

    var countdownEnd: Date? {
        if case .working(let shift) = self { return shift.end }
        return nil
    }

    var nextStart: Date? {
        switch self {
        case .beforeWork(let shift): shift.start
        case .afterWork(let next), .dayOff(let next): next?.start
        case .working: nil
        }
    }
}

struct WorkSchedule: Sendable {
    let settings: WorkScheduleSettings
    var zone: TimeZone = .current
    private let engine = TimeEngine()

    func shift(on day: CivilDate) -> WorkShift? {
        guard settings.validationIssue == nil, works(on: day),
              let start = try? engine.wallDate(day, settings.start, in: zone),
              engine.civilDate(start, in: zone) == day else { return nil }
        let overnight = settings.end < settings.start
        guard let nextDay = try? engine.addCivilDays(1, to: day),
              let end = try? engine.wallDate(overnight ? nextDay : day, settings.end, in: zone),
              end > start else { return nil }

        var breaks: [DateInterval] = []
        if settings.deductLunch {
            // Check both sides of midnight so a break can overlap either edge of a shift.
            let previousDay = try? engine.addCivilDays(-1, to: day)
            breaks = [previousDay, day, overnight ? nextDay : nil].compactMap { lunchDay in
                lunchDay.flatMap { lunchOverlap(on: $0, from: start, until: end) }
            }
        }
        var cursor = start
        var intervals: [DateInterval] = []
        for interval in breaks.sorted(by: { $0.start < $1.start }) {
            if cursor < interval.start { intervals.append(DateInterval(start: cursor, end: interval.start)) }
            cursor = max(cursor, interval.end)
        }
        if cursor < end { intervals.append(DateInterval(start: cursor, end: end)) }
        return WorkShift(day: day, start: start, end: end, workingIntervals: intervals)
    }

    func phase(at date: Date) -> WorkCountdownPhase {
        let day = engine.civilDate(date, in: zone)
        let today = shift(on: day)
        let previous = (try? engine.addCivilDays(-1, to: day)).flatMap { shift(on: $0) }

        for shift in [today, previous].compactMap({ $0 }) where shift.start <= date && date < shift.end {
            return .working(shift)
        }
        if today.map({ date >= $0.end }) == true ||
            previous.map({ date >= $0.end && engine.civilDate($0.end, in: zone) == day }) == true {
            return .afterWork(next: nextShift(after: date))
        }
        if let today, date < today.start { return .beforeWork(today) }
        return .dayOff(next: nextShift(after: date))
    }

    func nextShift(after date: Date) -> WorkShift? {
        let first = engine.civilDate(date, in: zone)
        let special = settings.overrides.compactMap { day, kind -> WorkShift? in
            guard kind == .working, let shift = shift(on: day), shift.start > date else { return nil }
            return shift
        }.min(by: { $0.start < $1.start })
        guard settings.weekdays & Weekday.all != 0, settings.validationIssue == nil else { return special }

        // Each holiday can block at most one recurring shift. Allow a skipped civil day as well.
        let searchDays = (settings.overrides.count + 2) * 7
        for offset in 0...searchDays {
            guard let day = try? engine.addCivilDays(offset, to: first),
                  let shift = shift(on: day), shift.start > date else { continue }
            if let special, special.start < shift.start { return special }
            return shift
        }
        return special
    }

    func timeline(from now: Date, until limit: Date, includesProgressSamples: Bool) -> [(date: Date, phase: WorkCountdownPhase)] {
        guard limit > now else { return [(now, phase(at: now))] }
        var transitions: Set<Date> = [now]
        var progressBoundaries: Set<Date> = []
        var progressSamples: Set<Date> = []
        var day = engine.civilDate(now, in: zone)
        day = (try? engine.addCivilDays(-1, to: day)) ?? day

        while let midnight = try? engine.startOfDay(day, in: zone), midnight < limit {
            transitions.insert(midnight)
            if let shift = shift(on: day) {
                transitions.insert(shift.start)
                transitions.insert(shift.end)
                if includesProgressSamples {
                    for interval in shift.workingIntervals {
                        progressBoundaries.insert(interval.start)
                        progressBoundaries.insert(interval.end)
                        for elapsed in stride(from: 1_800.0, to: interval.duration - 300, by: 1_800) {
                            progressSamples.insert(interval.start.addingTimeInterval(elapsed))
                        }
                    }
                }
            }
            guard let tomorrow = try? engine.addCivilDays(1, to: day) else { break }
            day = tomorrow
        }

        var entries: [(date: Date, phase: WorkCountdownPhase)] = []
        for date in transitions.union(progressBoundaries).union(progressSamples).sorted() where date >= now && date < limit {
            let phase = phase(at: date)
            if phase != entries.last?.phase ||
                progressBoundaries.contains(date) ||
                (progressSamples.contains(date) && date.timeIntervalSince(entries.last?.date ?? now) >= 300) {
                entries.append((date, phase))
            }
        }
        return entries
    }

    private func works(on day: CivilDate) -> Bool {
        if let override = settings.overrides[day] { return override == .working }
        guard let weekday = try? engine.weekday(day) else { return false }
        return settings.weekdays & weekday.bit != 0
    }

    private func lunchOverlap(on day: CivilDate, from shiftStart: Date, until shiftEnd: Date) -> DateInterval? {
        let endDay = settings.lunchEnd < settings.lunchStart ? try? engine.addCivilDays(1, to: day) : day
        guard let endDay,
              let start = try? engine.wallDate(day, settings.lunchStart, in: zone),
              let end = try? engine.wallDate(endDay, settings.lunchEnd, in: zone) else { return nil }
        let lower = max(start, shiftStart)
        let upper = min(end, shiftEnd)
        return lower < upper ? DateInterval(start: lower, end: upper) : nil
    }
}
