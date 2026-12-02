import Foundation
import Observation

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }
    var label: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
}

@MainActor @Observable
final class PreferencesModel {
    private let defaults: UserDefaults
    var appearance: AppearanceMode {
        didSet { defaults.set(appearance.rawValue, forKey: "appearance.mode") }
    }
    var automaticColor: Bool {
        didSet { defaults.set(automaticColor, forKey: "appearance.automaticColor") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: "appearance.mode").flatMap(AppearanceMode.init(rawValue:)) ?? .system
        automaticColor = defaults.object(forKey: "appearance.automaticColor") as? Bool ?? true
    }
}

struct AppServices: Sendable {
    let engine: TimeEngine
    let store: CountdownStore
    let photos: ImageVault
    let legacyWorkLens: Lens?

    static func open(testID: String?) async throws -> Self {
        let engine = TimeEngine()
        let directory = try FileManager.default.url(for: .applicationSupportDirectory,
                                                     in: .userDomainMask, appropriateFor: nil, create: true)
        let name = testID.map { "CountdownTests-\($0)" } ?? "Countdown"
        let location = directory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: location, withIntermediateDirectories: true)
        let store = try CountdownStore.open(at: location.appendingPathComponent("Countdown.store"))
        let photos = ImageVault(directory: location.appendingPathComponent("Media", isDirectory: true))
        try await store.prepare(zoneID: engine.deviceZone.identifier, now: engine.now)
        #if DEBUG
        if testID != nil, ProcessInfo.processInfo.environment["COUNTDOWN_UI_TEST_LIVE_LENS"] == "1" {
            let now = engine.now
            let lens = Lens(kind: .custom, title: "Live Lens", start: now.addingTimeInterval(-4),
                            end: now.addingTimeInterval(196), zoneID: engine.deviceZone.identifier,
                            createdAt: now, updatedAt: now)
            let saved = try await store.saveLens(lens, replacing: false, now: now, engine: engine)
            _ = try await store.reorderLenses([lens.id] + saved.rows.filter { $0.id != lens.id }.map(\.id))
        }
        #endif
        if let references = try? await store.referencedPhotos() {
            await photos.pruneUnreferenced(keeping: references)
        }
        let legacyWorkLens = try? await store.legacyWorkLens()
        return Self(engine: engine, store: store, photos: photos, legacyWorkLens: legacyWorkLens)
    }

    func discardUnusedPhotos(_ ids: Set<String>) async {
        guard !ids.isEmpty, let references = try? await store.referencedPhotos() else { return }
        await photos.remove(ids.subtracting(references))
    }
}

enum RepeatChoice: String, CaseIterable, Identifiable {
    case once, daily, weekdays, weekend, custom

    init(event: Event) {
        if !event.repeats {
            self = .once
        } else {
            switch event.weekdays {
            case Weekday.all: self = .daily
            case Weekday.workdays: self = .weekdays
            case Weekday.weekend: self = .weekend
            default: self = .custom
            }
        }
    }

    var id: Self { self }
    var label: String {
        switch self {
        case .once: "单次"
        case .daily: "每日"
        case .weekdays: "工作日"
        case .weekend: "周末"
        case .custom: "自定义星期"
        }
    }

    func mask(custom: Int) -> Int {
        switch self {
        case .once: 0
        case .daily: Weekday.all
        case .weekdays: Weekday.workdays
        case .weekend: Weekday.weekend
        case .custom: custom
        }
    }
}

@MainActor @Observable
final class EventViewModel {
    let kind: EventKind
    let services: AppServices
    private(set) var state = CollectionState<Event>()
    var issue: String?
    private(set) var isWriting = false
    @ObservationIgnored private var selectionWrite: Task<Void, Never>?

    init(kind: EventKind, services: AppServices) {
        self.kind = kind
        self.services = services
    }

    var selected: Event? { state.rows.first { $0.id == state.selected } ?? state.rows.first }

    func load() async {
        do { state = try await services.store.events(kind) }
        catch { issue = error.localizedDescription }
    }

    func draft() -> Event {
        let now = services.engine.now
        let zone = services.engine.deviceZone
        let anchor = kind == .countdown
            ? (try? services.engine.adjust(now, parts: TimeParts(days: 1), in: zone)) ?? now
            : now
        return Event(kind: kind, anchor: Date(timeIntervalSince1970: floor(anchor.timeIntervalSince1970)),
                     zoneID: zone.identifier, icon: .symbol(kind == .countdown ? "calendar" : "clock"),
                     createdAt: now, updatedAt: now)
    }

    func choose(_ id: UUID) {
        guard !isWriting, id != state.selected else { return }
        state.selected = id
        let earlier = selectionWrite
        selectionWrite = Task { [weak self] in
            await earlier?.value
            guard let self else { return }
            do { try await services.store.selectEvent(id, kind: kind) }
            catch {
                issue = error.localizedDescription
                if state.selected == id { await load() }
            }
        }
    }

    func save(_ event: Event, replacing: Bool) async throws {
        guard !isWriting else { return }
        isWriting = true
        defer { isWriting = false }
        await selectionWrite?.value
        let old = state.rows.first { $0.id == event.id }
        state = try await services.store.saveEvent(event, replacing: replacing, now: services.engine.now)
        await services.discardUnusedPhotos(Set([old?.backgroundID, old?.icon.photoID].compactMap { $0 }))
    }

    func delete(_ event: Event) async -> Bool {
        guard !isWriting else { return false }
        isWriting = true
        defer { isWriting = false }
        await selectionWrite?.value
        do {
            state = try await services.store.deleteEvent(event.id, kind: kind)
            await services.discardUnusedPhotos(Set([event.backgroundID, event.icon.photoID].compactMap { $0 }))
            return true
        } catch {
            issue = error.localizedDescription
            return false
        }
    }

    func reorder(_ ids: [UUID]) async {
        guard !isWriting else { return }
        isWriting = true
        defer { isWriting = false }
        await selectionWrite?.value
        do { state = try await services.store.reorderEvents(kind: kind, ids: ids) }
        catch { issue = error.localizedDescription }
    }

}

struct LensSummaryContent: Equatable {
    let state: ProgressState
    let elapsed: TimeText.Duration
    let remaining: TimeText.Duration

    init(_ progress: TimeProgress) {
        state = progress.state
        elapsed = TimeText.Duration(progress.elapsed)
        remaining = TimeText.Duration(progress.remaining)
    }
}

@MainActor @Observable
final class LensReading: Identifiable {
    let lens: Lens
    let zoneID: String
    nonisolated var id: UUID { lens.id }
    private(set) var state: ProgressState?
    private(set) var fraction: Double?
    private(set) var summary: LensSummaryContent?
    private(set) var window: TimeWindow?

    @ObservationIgnored private var cachedWindow: LensProgressWindow?
    @ObservationIgnored private var unavailableDates: Range<Date>?
    @ObservationIgnored private var percentage: (fraction: Double, locale: Locale, label: String)?

    init(lens: Lens, zoneID: String) {
        self.lens = lens
        self.zoneID = zoneID
    }

    @discardableResult
    func update(at date: Date, engine: TimeEngine, workSchedule: WorkSchedule) -> Bool {
        if unavailableDates?.contains(date) == true { return false }
        let progress = try? engine.lensProgress(lens, at: date, workSchedule: workSchedule, cachedWindow: &cachedWindow)
        if progress == nil {
            // An invalid partial lunar override may become valid at the next local date boundary.
            let zone = TimeZone(identifier: zoneID) ?? TimeEngine.utc
            if let day = try? engine.period(.day, in: zone, at: date) {
                unavailableDates = day.start..<day.end
            } else {
                unavailableDates = date..<date.addingTimeInterval(86_400)
            }
        } else if unavailableDates != nil {
            unavailableDates = nil
        }

        let wasInactive = state == .inactive
        if state != progress?.state { state = progress?.state }
        if fraction != progress?.fraction { fraction = progress?.fraction }
        if window != progress?.window { window = progress?.window }
        let nextSummary = progress.map(LensSummaryContent.init)
        if summary != nextSummary { summary = nextSummary }
        return wasInactive != (state == .inactive)
    }

    func percentageLabel(for fraction: Double, locale: Locale) -> String {
        if let percentage, percentage.fraction == fraction, percentage.locale == locale { return percentage.label }
        let label = TimeText.lensPercentage(fraction, kind: lens.kind, locale: locale)
        percentage = (fraction, locale, label)
        return label
    }
}

@MainActor @Observable
final class LensViewModel {
    let services: AppServices
    private(set) var state = CollectionState<Lens>() {
        didSet {
            if state.rows != oldValue.rows { rebuildReadings() }
        }
    }
    private(set) var visibleReadings: [LensReading] = []
    private(set) var isWriting = false
    var issue: String?
    @ObservationIgnored private var selectionWrite: Task<Void, Never>?
    @ObservationIgnored private var readings: [LensReading] = []
    @ObservationIgnored private var workSchedule: WorkSchedule?
    @ObservationIgnored private var workDeviceZoneID: String?

    init(services: AppServices) { self.services = services }

    func load() async {
        do { state = try await services.store.lenses() }
        catch { issue = error.localizedDescription }
    }

    func draft() -> Lens {
        let engine = services.engine
        let zone = engine.deviceZone
        let now = engine.now
        let beginning = engine.calendar(in: zone).dateInterval(of: .minute, for: now)?.start ?? now
        let end = (try? engine.adjust(beginning, parts: TimeParts(months: 1), in: zone))
            ?? beginning.addingTimeInterval(30 * 86_400)
        return Lens(kind: .custom, title: "", start: beginning, end: end, zoneID: zone.identifier,
                    createdAt: now, updatedAt: now)
    }

    func choose(_ id: UUID) {
        guard !isWriting, id != state.selected else { return }
        state.selected = id
        let earlier = selectionWrite
        selectionWrite = Task { [weak self] in
            await earlier?.value
            guard let self else { return }
            do { try await services.store.selectLens(id) }
            catch {
                issue = error.localizedDescription
                if state.selected == id { await load() }
            }
        }
    }

    func configureReadings(workSettings: WorkScheduleSettings) {
        let deviceZone = services.engine.deviceZone
        let zoneID = deviceZone.identifier
        guard workSchedule?.settings != workSettings || workDeviceZoneID != zoneID else { return }
        workSchedule = WorkSchedule(settings: workSettings, zone: TimeZone(identifier: zoneID) ?? deviceZone)
        workDeviceZoneID = zoneID
        rebuildReadings(workChanged: true)
    }

    func refreshReadings(at date: Date, updateVisibility: Bool = false) {
        guard let workSchedule else { return }
        let hideInactiveWork = workSchedule.settings.lensInactiveWork == .hide
        var visibilityChanged = updateVisibility
        for reading in readings {
            let inactiveChanged = reading.update(at: date, engine: services.engine, workSchedule: workSchedule)
            if inactiveChanged && hideInactiveWork && reading.lens.kind == .work { visibilityChanged = true }
        }
        if visibilityChanged {
            let visible = hideInactiveWork ? readings.filter { $0.lens.kind != .work || $0.state != .inactive } : readings
            if !visibleReadings.elementsEqual(visible, by: { $0 === $1 }) { visibleReadings = visible }
        }
    }

    private func rebuildReadings(workChanged: Bool = false) {
        guard let workSchedule else { return }
        let existing = Dictionary(uniqueKeysWithValues: readings.map { ($0.id, $0) })
        readings = state.rows.compactMap { lens in
            guard lens.isVisible else { return nil }
            if let reading = existing[lens.id], reading.lens == lens, !(workChanged && lens.kind == .work) {
                return reading
            }
            return LensReading(lens: lens, zoneID: lens.kind == .work ? workSchedule.zone.identifier : lens.zoneID)
        }
        refreshReadings(at: services.engine.now, updateVisibility: true)
    }

    func save(_ lens: Lens, replacing: Bool) async throws {
        guard !isWriting else { return }
        isWriting = true
        defer { isWriting = false }
        await selectionWrite?.value
        let old = state.rows.first { $0.id == lens.id }
        state = try await services.store.saveLens(lens, replacing: replacing, now: services.engine.now, engine: services.engine)
        await services.discardUnusedPhotos(Set([old?.icon.photoID].compactMap { $0 }))
    }

    func show(_ lens: Lens, visible: Bool) async {
        await mutate { store in
            try await store.setLensVisibility(lens.id, visible: visible, now: self.services.engine.now)
        }
    }

    func reorder(_ ids: [UUID]) async {
        await mutate { try await $0.reorderLenses(ids) }
    }

    func delete(_ lens: Lens) async {
        await mutate { try await $0.deleteLens(lens.id) }
        await services.discardUnusedPhotos(Set([lens.icon.photoID].compactMap { $0 }))
    }

    private func mutate(_ operation: (CountdownStore) async throws -> CollectionState<Lens>) async {
        guard !isWriting else { return }
        isWriting = true
        defer { isWriting = false }
        await selectionWrite?.value
        do { state = try await operation(services.store) }
        catch { issue = error.localizedDescription }
    }
}

enum Calculation {
    case difference(TimeDifference)
    case adjusted(Date)
    case invalid(String)
}

enum PartField: String, CaseIterable, Identifiable {
    case years, months, days, hours, minutes, seconds

    var id: Self { self }
    var label: String {
        switch self {
        case .years: "年"
        case .months: "月"
        case .days: "日"
        case .hours: "小时"
        case .minutes: "分钟"
        case .seconds: "秒"
        }
    }

    var path: WritableKeyPath<TimeParts, Int> {
        switch self {
        case .years: \.years
        case .months: \.months
        case .days: \.days
        case .hours: \.hours
        case .minutes: \.minutes
        case .seconds: \.seconds
        }
    }
}

@MainActor @Observable
final class CalculatorViewModel {
    let engine: TimeEngine
    private let defaults: UserDefaults
    private static let storageKey = "calculator.input.v1"
    var input: CalculatorInput {
        didSet {
            if let encoded = try? JSONEncoder().encode(input) {
                defaults.set(encoded, forKey: Self.storageKey)
            }
        }
    }
    private(set) var buffers: [PartField: String] = [:]

    init(engine: TimeEngine, defaults: UserDefaults = .standard) {
        self.engine = engine
        self.defaults = defaults
        let now = Date(timeIntervalSince1970: floor(engine.now.timeIntervalSince1970))
        let zone = engine.deviceZone
        let tomorrow = (try? engine.adjust(now, parts: TimeParts(days: 1), in: zone)) ?? now
        if let data = defaults.data(forKey: Self.storageKey),
           let last = try? JSONDecoder().decode(CalculatorInput.self, from: data), TimeZone(identifier: last.zoneID) != nil {
            input = last
        } else {
            input = CalculatorInput(first: now, second: tomorrow, base: now, zoneID: zone.identifier)
        }
    }

    var result: Calculation {
        do {
            let zone = try engine.zone(input.zoneID)
            switch input.operation {
            case .difference: return try .difference(engine.difference(from: input.first, to: input.second, in: zone))
            case .future, .past:
                return try .adjusted(engine.adjust(input.base, parts: input.parts, subtract: input.operation == .past, in: zone))
            }
        } catch {
            return .invalid(error.localizedDescription)
        }
    }

    func update(_ field: PartField, raw: String) {
        let digits = raw.prefix(64).compactMap { $0.wholeNumberValue }.filter { (0...9).contains($0) }
        let normalized = digits.prefix(9).map(String.init).joined()
        buffers[field] = normalized
        input.parts[keyPath: field.path] = Int(normalized) ?? 0
    }
}
