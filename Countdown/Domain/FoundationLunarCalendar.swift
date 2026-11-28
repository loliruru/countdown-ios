import Foundation

final class FoundationLunarCalendar: LunarYearBoundaryProviding, @unchecked Sendable {
    private struct Key: Hashable {
        let zoneID: String
        let year: Int
    }

    // This boundary is explicitly normalized by Android against the Hong Kong Observatory.
    // Keep it as an authoritative product fixture independently of Foundation's ICU version.
    private static let verifiedDates = [2027: CivilDate(year: 2027, month: 2, day: 6)]
    private let useVerifiedDates: Bool
    private let lock = NSLock()
    private var cached: [Key: Date] = [:]

    init(useVerifiedDates: Bool = true) {
        self.useVerifiedDates = useVerifiedDates
    }

    func boundaries(at date: Date, zone: TimeZone) throws -> TimeWindow {
        let calendar = gregorian(in: zone)
        let year = calendar.component(.year, from: date)
        let dates = try ((year - 1)...(year + 1)).map { try newYear($0, zone: zone) }
        guard let start = dates.last(where: { $0 <= date }), let end = dates.first(where: { $0 > date }) else {
            throw TimeError.unsupportedLunarYear
        }
        return try TimeWindow(start, end)
    }

    private func newYear(_ year: Int, zone: TimeZone) throws -> Date {
        guard (1...9_999).contains(year) else { throw TimeError.unsupportedLunarYear }
        let key = Key(zoneID: zone.identifier, year: year)
        if let value = lock.withLock({ cached[key] }) { return value }
        let calendar = gregorian(in: zone)
        if useVerifiedDates, let civil = Self.verifiedDates[year],
           let date = calendar.date(from: DateComponents(year: civil.year, month: civil.month, day: civil.day, hour: 12)) {
            let boundary = calendar.startOfDay(for: date)
            lock.withLock { cached[key] = boundary }
            return boundary
        }

        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = zone
        guard let firstNoon = calendar.date(from: DateComponents(year: year, month: 1, day: 20, hour: 12)) else {
            throw TimeError.unsupportedLunarYear
        }
        for offset in 0...32 {
            guard let noon = calendar.date(byAdding: .day, value: offset, to: firstNoon),
                  isNewYear(noon, calendar: chinese),
                  let previous = calendar.date(byAdding: .day, value: -1, to: noon) else { continue }

            var low = previous
            var high = noon
            while high.timeIntervalSince(low) > 0.5 {
                let middle = low.addingTimeInterval(high.timeIntervalSince(low) / 2)
                if isNewYear(middle, calendar: chinese) { high = middle } else { low = middle }
            }
            let boundary = calendar.startOfDay(for: high)
            lock.withLock { cached[key] = boundary }
            return boundary
        }
        throw TimeError.unsupportedLunarYear
    }

    private func isNewYear(_ date: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.month, .day, .isLeapMonth], from: date)
        return parts.month == 1 && parts.day == 1 && parts.isLeapMonth == false
    }

    private func gregorian(in zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}
