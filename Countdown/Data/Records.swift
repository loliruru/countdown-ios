import Foundation
import SwiftData

@Model
final class EventRecord {
    @Attribute(.unique) var id: UUID
    var kindRaw: String
    var title: String
    var anchor: Date?
    var zoneID: String
    var weekdays: Int
    var repeatNanos: Int64?
    var displayRaw: String
    var iconKind: String
    var iconValue: String
    var backgroundID: String?
    var colorRaw: String
    var sortOrder: Int
    var sequence: Int
    var createdAt: Date
    var updatedAt: Date

    init(_ event: Event, sequence: Int) {
        id = event.id
        kindRaw = event.kind.rawValue
        title = event.title
        anchor = event.anchor
        zoneID = event.zoneID
        weekdays = event.weekdays
        repeatNanos = event.repeatTime?.nanos
        displayRaw = event.display.rawValue
        let icon = StoredFields.encode(event.icon)
        iconKind = icon.0
        iconValue = icon.1
        backgroundID = event.backgroundID
        colorRaw = event.color.rawValue
        sortOrder = event.sortOrder
        self.sequence = sequence
        createdAt = event.createdAt
        updatedAt = event.updatedAt
    }

    func update(_ event: Event) {
        title = event.title
        anchor = event.anchor
        zoneID = event.zoneID
        weekdays = event.weekdays
        repeatNanos = event.repeatTime?.nanos
        displayRaw = event.display.rawValue
        let icon = StoredFields.encode(event.icon)
        iconKind = icon.0
        iconValue = icon.1
        backgroundID = event.backgroundID
        colorRaw = event.color.rawValue
        updatedAt = event.updatedAt
    }

    var value: Event {
        Event(id: id, kind: EventKind(rawValue: kindRaw) ?? .countdown, title: title, anchor: anchor,
              zoneID: zoneID, weekdays: weekdays, repeatTime: repeatNanos.flatMap(LocalTime.init(nanos:)),
              display: DisplayStyle(rawValue: displayRaw) ?? .calendar,
              icon: StoredFields.decode(iconKind, iconValue), backgroundID: backgroundID,
              color: EventColor(rawValue: colorRaw) ?? .inherited, sortOrder: sortOrder,
              createdAt: createdAt, updatedAt: updatedAt)
    }
}

@Model
final class LensRecord {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var stableKey: String
    var kindRaw: String
    var title: String
    var start: Date?
    var end: Date?
    var zoneID: String
    var workdays: Int
    var workStartNanos: Int64
    var workEndNanos: Int64
    var inactiveWorkRaw: String
    var lunarStart: String?
    var lunarEnd: String?
    var iconKind: String
    var iconValue: String
    var isVisible: Bool
    var sortOrder: Int
    var sequence: Int
    var createdAt: Date
    var updatedAt: Date

    init(_ lens: Lens, sequence: Int) {
        id = lens.id
        stableKey = lens.kind == .custom ? lens.id.uuidString : lens.kind.rawValue
        kindRaw = lens.kind.rawValue
        title = lens.title
        start = lens.start
        end = lens.end
        zoneID = lens.zoneID
        workdays = lens.workdays
        workStartNanos = lens.workStart.nanos
        workEndNanos = lens.workEnd.nanos
        inactiveWorkRaw = lens.inactiveWork.rawValue
        lunarStart = lens.manualLunarStart.map(StoredFields.encode)
        lunarEnd = lens.manualLunarEnd.map(StoredFields.encode)
        let icon = StoredFields.encode(lens.icon)
        iconKind = icon.0
        iconValue = icon.1
        isVisible = lens.isVisible
        sortOrder = lens.sortOrder
        self.sequence = sequence
        createdAt = lens.createdAt
        updatedAt = lens.updatedAt
    }

    func update(_ lens: Lens) {
        title = lens.title
        start = lens.start
        end = lens.end
        zoneID = lens.zoneID
        workdays = lens.workdays
        workStartNanos = lens.workStart.nanos
        workEndNanos = lens.workEnd.nanos
        inactiveWorkRaw = lens.inactiveWork.rawValue
        lunarStart = lens.manualLunarStart.map(StoredFields.encode)
        lunarEnd = lens.manualLunarEnd.map(StoredFields.encode)
        let icon = StoredFields.encode(lens.icon)
        iconKind = icon.0
        iconValue = icon.1
        isVisible = lens.isVisible
        updatedAt = lens.updatedAt
    }

    var value: Lens {
        Lens(id: id, kind: LensKind(rawValue: kindRaw) ?? .custom, title: title, start: start, end: end,
             zoneID: zoneID, workdays: workdays, workStart: LocalTime(nanos: workStartNanos) ?? .noon,
             workEnd: LocalTime(nanos: workEndNanos) ?? .midnight,
             inactiveWork: InactiveWork(rawValue: inactiveWorkRaw) ?? .show,
             manualLunarStart: lunarStart.flatMap(StoredFields.decode), manualLunarEnd: lunarEnd.flatMap(StoredFields.decode),
             icon: StoredFields.decode(iconKind, iconValue), isVisible: isVisible, sortOrder: sortOrder,
             createdAt: createdAt, updatedAt: updatedAt)
    }
}

@Model
final class SelectionRecord {
    @Attribute(.unique) var key = "default"
    var countdown: UUID?
    var countUp: UUID?
    var lens: UUID?
    var inactiveWorkRaw = InactiveWork.show.rawValue

    init() {}

    func event(_ kind: EventKind) -> UUID? { kind == .countdown ? countdown : countUp }

    func select(_ id: UUID?, for kind: EventKind) {
        switch kind {
        case .countdown: countdown = id
        case .countUp: countUp = id
        }
    }
}

enum CountdownSchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [EventRecord.self, LensRecord.self, SelectionRecord.self] }
}

enum CountdownMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [CountdownSchema.self] }
    static var stages: [MigrationStage] { [] }
}

private enum StoredFields {
    static func encode(_ icon: EventIcon) -> (String, String) {
        switch icon {
        case .symbol(let key): ("symbol", key)
        case .emoji(let value): ("emoji", value)
        case .photo(let id): ("photo", id)
        }
    }

    static func decode(_ kind: String, _ value: String) -> EventIcon {
        switch kind {
        case "emoji": .emoji(value)
        case "photo": .photo(value)
        default: .symbol(value)
        }
    }

    static func encode(_ date: CivilDate) -> String { "\(date.year)/\(date.month)/\(date.day)" }

    static func decode(_ value: String) -> CivilDate? {
        let parts = value.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return CivilDate(year: parts[0], month: parts[1], day: parts[2])
    }
}
