import Foundation
import SwiftData

struct CollectionState<Value: Sendable>: Sendable {
    var rows: [Value] = []
    var selected: UUID?
}

enum StoreError: LocalizedError {
    case emptyTitle, emptyIcon, missingRecord, protectedLens

    var errorDescription: String? {
        switch self {
        case .emptyTitle: "请输入名称。"
        case .emptyIcon: "请选择图标或输入自定义图标。"
        case .missingRecord: "找不到这个项目。"
        case .protectedLens: "内置透镜可以隐藏。"
        }
    }
}

@ModelActor
actor CountdownStore {
    static func open(at url: URL? = nil, inMemory: Bool = false) throws -> CountdownStore {
        let schema = Schema(versionedSchema: CountdownSchema.self)
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration("Countdown", schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration("Countdown", schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        }
        let container = try ModelContainer(for: schema, migrationPlan: CountdownMigrationPlan.self, configurations: [configuration])
        return CountdownStore(modelContainer: container)
    }

    func prepare(zoneID: String, now: Date) throws {
        modelContext.autosaveEnabled = false
        let selection = try preferences()
        let stored = try lensRows()
        let existing = Set(stored.map(\.kindRaw))
        let defaults = Lens.defaults(zoneID: zoneID, now: now,
                                     inactiveWork: InactiveWork(rawValue: selection.inactiveWorkRaw) ?? .show)
        var sequence = (stored.map(\.sequence).max() ?? -1) + 1
        for lens in defaults where !existing.contains(lens.kind.rawValue) {
            modelContext.insert(LensRecord(lens, sequence: sequence))
            sequence += 1
        }
        try commit()
    }

    func events(_ kind: EventKind) throws -> CollectionState<Event> {
        let records = try eventRows(kind)
        let settings = try preferences()
        let stored = settings.event(kind)
        let selected = records.contains { $0.id == stored } ? stored : records.first?.id
        if selected != stored {
            settings.select(selected, for: kind)
            try commit()
        }
        return CollectionState(rows: records.map(\.value), selected: selected)
    }

    func saveEvent(_ candidate: Event, replacing: Bool, now: Date) throws -> CollectionState<Event> {
        var event = candidate
        event.title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !event.title.isEmpty else { throw StoreError.emptyTitle }
        guard event.icon.isValid else { throw StoreError.emptyIcon }
        guard TimeZone(identifier: event.zoneID) != nil else { throw TimeError.invalidZone }
        if event.repeats {
            guard event.kind == .countdown, event.weekdays & Weekday.all != 0 else { throw TimeError.invalidSchedule }
            event.anchor = nil
        } else {
            guard event.anchor != nil else { throw TimeError.invalidDate }
            event.weekdays = 0
        }

        let records = try eventRows(event.kind)
        let settings = try preferences()
        event.updatedAt = now
        if replacing {
            guard let stored = records.first(where: { $0.id == event.id }) else { throw StoreError.missingRecord }
            stored.update(event)
        } else {
            guard !records.contains(where: { $0.id == event.id }) else { throw StoreError.missingRecord }
            event.createdAt = now
            event.sortOrder = (records.map(\.sortOrder).max() ?? -1) + 1
            modelContext.insert(EventRecord(event, sequence: (records.map(\.sequence).max() ?? -1) + 1))
        }
        settings.select(event.id, for: event.kind)
        try commit()
        return try events(event.kind)
    }

    func selectEvent(_ id: UUID, kind: EventKind) throws {
        guard try eventRows(kind).contains(where: { $0.id == id }) else { throw StoreError.missingRecord }
        let settings = try preferences()
        if settings.event(kind) != id {
            settings.select(id, for: kind)
            try commit()
        }
    }

    func deleteEvent(_ id: UUID, kind: EventKind) throws -> CollectionState<Event> {
        let records = try eventRows(kind)
        guard let index = records.firstIndex(where: { $0.id == id }) else { throw StoreError.missingRecord }
        let settings = try preferences()
        if settings.event(kind) == id {
            let fallback = index + 1 < records.count ? records[index + 1].id : records.prefix(index).last?.id
            settings.select(fallback, for: kind)
        }
        modelContext.delete(records[index])
        try commit()
        return try events(kind)
    }

    func reorderEvents(kind: EventKind, ids: [UUID]) throws -> CollectionState<Event> {
        let records = try eventRows(kind)
        let positions = try positions(ids, existing: records.map(\.id))
        for record in records {
            if let index = positions[record.id] { record.sortOrder = index }
        }
        try commit()
        return try events(kind)
    }

    func lenses() throws -> CollectionState<Lens> {
        let records = try lensRows()
        let settings = try preferences()
        let stored = settings.lens
        let selected = records.contains { $0.id == stored } ? stored : records.first { $0.isVisible }?.id
        if selected != stored {
            settings.lens = selected
            try commit()
        }
        return CollectionState(rows: records.map(\.value), selected: selected)
    }

    func saveLens(_ candidate: Lens, replacing: Bool, now: Date, engine: TimeEngine) throws -> CollectionState<Lens> {
        var lens = candidate
        lens.title = lens.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lens.title.isEmpty else { throw StoreError.emptyTitle }
        guard lens.icon.isValid else { throw StoreError.emptyIcon }
        let zone = try engine.zone(lens.zoneID)
        switch lens.kind {
        case .custom:
            guard let start = lens.start, let end = lens.end else { throw TimeError.invalidRange }
            _ = try TimeWindow(start, end)
        case .work:
            guard lens.workdays & Weekday.all != 0, lens.workStart != lens.workEnd else { throw TimeError.invalidSchedule }
        case .lunarYear:
            if lens.manualLunarStart != nil || lens.manualLunarEnd != nil {
                _ = try engine.lunarWindow(at: now, in: zone, start: lens.manualLunarStart, end: lens.manualLunarEnd)
            }
        default: break
        }

        let records = try lensRows()
        let settings = try preferences()
        lens.updatedAt = now
        if replacing {
            guard let stored = records.first(where: { $0.id == lens.id && $0.kindRaw == lens.kind.rawValue }) else {
                throw StoreError.missingRecord
            }
            stored.update(lens)
        } else {
            guard lens.kind == .custom else { throw StoreError.protectedLens }
            guard !records.contains(where: { $0.id == lens.id }) else { throw StoreError.missingRecord }
            lens.createdAt = now
            lens.sortOrder = (records.map(\.sortOrder).max() ?? -1) + 1
            modelContext.insert(LensRecord(lens, sequence: (records.map(\.sequence).max() ?? -1) + 1))
        }
        if lens.kind == .work { settings.inactiveWorkRaw = lens.inactiveWork.rawValue }
        settings.lens = lens.id
        try commit()
        return try lenses()
    }

    func selectLens(_ id: UUID) throws {
        guard try lensRows().contains(where: { $0.id == id }) else { throw StoreError.missingRecord }
        let settings = try preferences()
        if settings.lens != id {
            settings.lens = id
            try commit()
        }
    }

    func setLensVisibility(_ id: UUID, visible: Bool, now: Date) throws -> CollectionState<Lens> {
        guard let target = try lensRows().first(where: { $0.id == id }) else { throw StoreError.missingRecord }
        target.isVisible = visible
        target.updatedAt = now
        try commit()
        return try lenses()
    }

    func deleteLens(_ id: UUID) throws -> CollectionState<Lens> {
        let records = try lensRows()
        guard let index = records.firstIndex(where: { $0.id == id }) else { throw StoreError.missingRecord }
        let lens = records[index]
        guard lens.kindRaw == LensKind.custom.rawValue else { throw StoreError.protectedLens }
        let settings = try preferences()
        if settings.lens == id {
            let fallback = records.dropFirst(index + 1).first { $0.isVisible }
                ?? records.prefix(index).last { $0.isVisible }
            settings.lens = fallback?.id
        }
        modelContext.delete(lens)
        try commit()
        return try lenses()
    }

    func reorderLenses(_ ids: [UUID]) throws -> CollectionState<Lens> {
        let rows = try lensRows()
        let positions = try positions(ids, existing: rows.map(\.id))
        for row in rows {
            if let index = positions[row.id] { row.sortOrder = index }
        }
        try commit()
        return try lenses()
    }

    func referencedPhotos() throws -> Set<String> {
        let events = try modelContext.fetch(FetchDescriptor<EventRecord>())
        let lenses = try lensRows()
        var ids = Set(events.compactMap(\.backgroundID))
        ids.formUnion(events.filter { $0.iconKind == "photo" }.map(\.iconValue))
        ids.formUnion(lenses.filter { $0.iconKind == "photo" }.map(\.iconValue))
        return ids
    }

    private func eventRows(_ kind: EventKind) throws -> [EventRecord] {
        let raw = kind.rawValue
        return try modelContext.fetch(FetchDescriptor<EventRecord>(
            predicate: #Predicate { $0.kindRaw == raw },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.sequence)]
        ))
    }

    private func lensRows() throws -> [LensRecord] {
        try modelContext.fetch(FetchDescriptor<LensRecord>(
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.sequence)]
        ))
    }

    private func preferences() throws -> SelectionRecord {
        if let stored = try modelContext.fetch(FetchDescriptor<SelectionRecord>()).first { return stored }
        let created = SelectionRecord()
        modelContext.insert(created)
        return created
    }

    private func positions(_ ids: [UUID], existing: [UUID]) throws -> [UUID: Int] {
        guard ids.count == existing.count, Set(ids).count == ids.count, Set(ids) == Set(existing) else {
            throw StoreError.missingRecord
        }
        return Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
    }

    private func commit() throws {
        guard modelContext.hasChanges else { return }
        do { try modelContext.save() }
        catch {
            modelContext.rollback()
            throw error
        }
    }
}
