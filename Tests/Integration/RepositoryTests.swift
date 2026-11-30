import Foundation
import UIKit
import XCTest
@testable import Countdown

final class RepositoryTests: XCTestCase {
    private let instant = Date(timeIntervalSince1970: 1_799_000_000)
    private let zoneID = "Asia/Singapore"

    func testWidgetUsesManualScheduleAtFourteenWithoutSharedContainer() throws {
        var settings = WorkScheduleSettings()
        settings.end = LocalTime(hour: 17, minute: 45)
        settings.lunchStart = LocalTime(hour: 11, minute: 40)
        settings.activityEnabled = true
        let day = CivilDate(year: 2026, month: 11, day: 30)
        let holiday = CivilDate(year: 2026, month: 12, day: 1)
        settings.overrides[holiday] = .holiday
        let code = try XCTUnwrap(WorkWidgetScheduleCode.encode(settings))
        let missingGroup = WorkCountdownStorage(file: nil)
        let resolution = WorkWidgetSchedule.resolve(code: " \n\(code)\n", shared: missingGroup)
        guard case .available(let decoded) = resolution else { return XCTFail("Manual schedule must work independently") }
        settings.activityEnabled = false
        XCTAssertEqual(decoded, settings)

        let engine = TimeEngine()
        let zone = try engine.zone(zoneID)
        let schedule = WorkSchedule(settings: decoded, zone: zone)
        let now = try engine.wallDate(day, LocalTime(hour: 14, minute: 0), in: zone)
        guard case .working(let shift) = schedule.phase(at: now) else { return XCTFail("14:00 must be working") }
        XCTAssertEqual(shift.end.timeIntervalSince(now), 3 * 3_600 + 45 * 60)
        XCTAssertEqual(shift.percent(at: now), 49)
        XCTAssertNil(schedule.shift(on: holiday))
    }

    func testWidgetDistinguishesMissingContainerUnpublishedScheduleAndInvalidCode() throws {
        let directory = try temp()
        defer { try? FileManager.default.removeItem(at: directory) }
        let local = WorkCountdownStorage(file: directory.appendingPathComponent("local.json"))
        let sharedFile = directory.appendingPathComponent("group.json")
        let shared = WorkCountdownStorage(file: sharedFile)
        XCTAssertEqual(WorkWidgetSchedule.resolve(code: nil, shared: WorkCountdownStorage(file: nil)),
                       .unavailable(.noSharedContainer))
        XCTAssertEqual(WorkWidgetSchedule.resolve(code: nil, shared: shared), .unavailable(.notPublished))

        let persistence = WorkCountdownPersistence(local: local, shared: shared)
        XCTAssertEqual(persistence.synchronize(), .published)
        XCTAssertEqual(WorkWidgetSchedule.resolve(code: " ", shared: shared), .available(WorkScheduleSettings()))
        XCTAssertEqual(persistence.synchronize(), .unchanged)
        XCTAssertEqual(WorkWidgetSchedule.resolve(code: "CW1.invalid", shared: shared), .available(WorkScheduleSettings()))

        var manual = WorkScheduleSettings()
        manual.widgetEnabled = false
        let code = try XCTUnwrap(WorkWidgetScheduleCode.encode(manual))
        XCTAssertEqual(WorkWidgetSchedule.resolve(code: code, shared: shared), .available(WorkScheduleSettings()))
        try Data("broken".utf8).write(to: sharedFile)
        XCTAssertEqual(WorkWidgetSchedule.resolve(code: nil, shared: shared), .unavailable(.readFailed))
        XCTAssertEqual(WorkWidgetSchedule.resolve(code: code, shared: shared), .available(manual))
        XCTAssertEqual(WorkWidgetSchedule.resolve(code: "CW1.invalid", shared: shared), .unavailable(.invalidCode))
    }

    func testWidgetAutomaticallyUsesRevisedAppScheduleOverPreviouslyPastedCode() throws {
        let directory = try temp()
        defer { try? FileManager.default.removeItem(at: directory) }
        let local = WorkCountdownStorage(file: directory.appendingPathComponent("local.json"))
        let shared = WorkCountdownStorage(file: directory.appendingPathComponent("group.json"))
        let app = WorkCountdownPersistence(local: local, shared: shared)
        let oldSchedule = WorkScheduleSettings()
        let oldCode = try XCTUnwrap(WorkWidgetScheduleCode.encode(oldSchedule))
        let engine = TimeEngine()
        let zone = try engine.zone(zoneID)
        let day = CivilDate(year: 2026, month: 11, day: 30)
        let now = try engine.wallDate(day, LocalTime(hour: 14, minute: 0), in: zone)
        var updated = oldSchedule
        updated.end = LocalTime(hour: 16, minute: 30)
        try local.save(updated)
        XCTAssertEqual(app.synchronize(), .published)
        guard case .available(let published) = WorkWidgetSchedule.resolve(code: oldCode, shared: shared) else {
            return XCTFail("Widget must read the App Group publication")
        }
        XCTAssertEqual(published, updated)
        let countdownEnd = try XCTUnwrap(WorkSchedule(settings: published, zone: zone).phase(at: now).countdownEnd)
        XCTAssertEqual(countdownEnd.timeIntervalSince(now), 9_000)

        updated.widgetEnabled = false
        try local.save(updated)
        XCTAssertEqual(app.synchronize(), .published)
        XCTAssertEqual(WorkWidgetSchedule.resolve(code: oldCode, shared: shared), .available(updated))
    }

    func testWorkSettingsRecoverFromUnavailableSharedContainer() throws {
        let directory = try temp()
        defer { try? FileManager.default.removeItem(at: directory) }
        let local = WorkCountdownStorage(file: directory.appendingPathComponent("local/work-schedule.json"))
        let shared = WorkCountdownStorage(file: directory.appendingPathComponent("group/work-schedule.json"))
        let unavailable = WorkCountdownPersistence(local: local, shared: WorkCountdownStorage(file: nil))
        var updated = WorkScheduleSettings()
        updated.lunchStart = LocalTime(hour: 11, minute: 40)
        try local.save(updated)
        XCTAssertEqual(unavailable.synchronize(), .unavailable)
        XCTAssertEqual(unavailable.load(), updated)

        try shared.save(WorkScheduleSettings())
        let recovered = WorkCountdownPersistence(local: local, shared: shared)
        XCTAssertEqual(recovered.load(), updated)
        XCTAssertEqual(recovered.synchronize(), .published)
        XCTAssertEqual(try shared.read(), updated)
        XCTAssertEqual(recovered.synchronize(), .unchanged)
    }

    func testWorkSettingsMigrateFromSharedContainer() throws {
        let directory = try temp()
        defer { try? FileManager.default.removeItem(at: directory) }
        let local = WorkCountdownStorage(file: directory.appendingPathComponent("local.json"))
        let shared = WorkCountdownStorage(file: directory.appendingPathComponent("group.json"))
        let persistence = WorkCountdownPersistence(local: local, shared: shared)
        var legacy = WorkScheduleSettings()
        legacy.overrides[CivilDate(year: 2026, month: 12, day: 25)] = .holiday
        try shared.save(legacy)

        XCTAssertEqual(persistence.load(), legacy)
        XCTAssertEqual(persistence.synchronize(), .unchanged)
        XCTAssertEqual(try local.read(), legacy)
        XCTAssertEqual(try shared.read(), legacy)
    }

    func testWorkSettingsRemainSavedAfterSharedWriteFailure() throws {
        let directory = try temp()
        defer { try? FileManager.default.removeItem(at: directory) }
        let local = WorkCountdownStorage(file: directory.appendingPathComponent("local.json"))
        let blockedDirectory = directory.appendingPathComponent("group")
        try Data([1]).write(to: blockedDirectory)
        let shared = WorkCountdownStorage(file: blockedDirectory.appendingPathComponent("work-schedule.json"))
        let persistence = WorkCountdownPersistence(local: local, shared: shared)
        var updated = WorkScheduleSettings()
        updated.deductLunch = false
        try local.save(updated)

        XCTAssertEqual(persistence.synchronize(), .failed)
        XCTAssertEqual(persistence.load(), updated)
    }

    func testEventsRoundTripAcrossContainerReopenWithOrderAndSelection() async throws {
        let directory = try temp()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("test.store")
        let first = event("最早")
        var weekly = event("每周")
        weekly.anchor = nil
        weekly.repeatTime = LocalTime(hour: 9, minute: 30)
        weekly.weekdays = Weekday.mask(of: [.monday, .friday])
        weekly.icon = .emoji("🌱")
        weekly.backgroundID = UUID().uuidString
        weekly.display = .totalDays
        weekly.color = .sea
        var up = event("正数时")
        up.kind = .countUp

        do {
            let store = try CountdownStore.open(at: url)
            try await store.prepare(zoneID: zoneID, now: instant)
            _ = try await store.saveEvent(first, replacing: false, now: instant)
            _ = try await store.saveEvent(weekly, replacing: false, now: instant)
            _ = try await store.saveEvent(up, replacing: false, now: instant)
            _ = try await store.reorderEvents(kind: .countdown, ids: [weekly.id, first.id])
            try await store.selectEvent(first.id, kind: .countdown)
        }

        let reopened = try CountdownStore.open(at: url)
        try await reopened.prepare(zoneID: "Europe/Paris", now: instant.addingTimeInterval(120))
        let state = try await reopened.events(.countdown)
        XCTAssertEqual(state.rows.map(\.id), [weekly.id, first.id])
        XCTAssertEqual(state.selected, first.id)
        XCTAssertNil(state.rows.first?.anchor)
        XCTAssertEqual(state.rows.first?.weekdays, weekly.weekdays)
        XCTAssertEqual(state.rows.first?.repeatTime, weekly.repeatTime)
        XCTAssertEqual(state.rows.first?.zoneID, zoneID)
        XCTAssertEqual(state.rows.first?.backgroundID, weekly.backgroundID)
        XCTAssertEqual(state.rows.first?.icon, .emoji("🌱"))
        XCTAssertEqual(state.rows.first?.display, .totalDays)
        XCTAssertEqual(state.rows.first?.color, .sea)
        let upRows = try await reopened.events(.countUp)
        XCTAssertEqual(upRows.rows.map(\.id), [up.id])
        XCTAssertEqual(upRows.selected, up.id)
    }

    func testEditingAndDeletionPreserveIdentityAndChooseNextBeforePrevious() async throws {
        let store = try CountdownStore.open(inMemory: true)
        try await store.prepare(zoneID: zoneID, now: instant)
        let first = event("第一")
        var middle = event("第二")
        let third = event("第三")
        for value in [first, middle, third] { _ = try await store.saveEvent(value, replacing: false, now: instant) }
        middle.title = " 第二（编辑） "
        middle.createdAt = .distantFuture
        middle.sortOrder = 99
        let update = try await store.saveEvent(middle, replacing: true, now: instant.addingTimeInterval(10))
        XCTAssertEqual(update.selected, middle.id)
        XCTAssertEqual(update.rows[1].id, middle.id)
        XCTAssertEqual(update.rows[1].title, "第二（编辑）")
        XCTAssertEqual(update.rows[1].createdAt, instant)
        XCTAssertEqual(update.rows[1].updatedAt, instant.addingTimeInterval(10))
        let afterMiddle = try await store.deleteEvent(middle.id, kind: .countdown)
        XCTAssertEqual(afterMiddle.selected, third.id)
        let afterThird = try await store.deleteEvent(third.id, kind: .countdown)
        XCTAssertEqual(afterThird.selected, first.id)
        let afterFirst = try await store.deleteEvent(first.id, kind: .countdown)
        XCTAssertNil(afterFirst.selected)
        XCTAssertTrue(afterFirst.rows.isEmpty)
    }

    func testOneHundredEventsAndFailedReorderKeepLastCommittedState() async throws {
        let store = try CountdownStore.open(inMemory: true)
        try await store.prepare(zoneID: zoneID, now: instant)
        for index in 0..<100 {
            _ = try await store.saveEvent(event("第\(index)项"), replacing: false, now: instant)
            var countUp = event("正数时第\(index)项")
            countUp.kind = .countUp
            _ = try await store.saveEvent(countUp, replacing: false, now: instant)
        }
        let initial = try await store.events(.countdown)
        let countUp = try await store.events(.countUp)
        XCTAssertEqual(initial.rows.count, 100)
        XCTAssertEqual(countUp.rows.count, 100)
        XCTAssertEqual(initial.selected, initial.rows.last?.id)
        let reversed = try await store.reorderEvents(kind: .countdown, ids: initial.rows.reversed().map(\.id))
        XCTAssertEqual(reversed.rows.first?.id, initial.rows.last?.id)
        do {
            _ = try await store.reorderEvents(kind: .countdown, ids: Array(repeating: initial.rows[0].id, count: 100))
            XCTFail("Duplicate identifiers must fail before mutating sort order")
        } catch {
            let unchanged = try await store.events(.countdown)
            XCTAssertEqual(unchanged.rows, reversed.rows)
        }
    }

    func testLensesSeedOnceAndKeepHiddenSelectionAcrossReopen() async throws {
        let directory = try temp()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("lenses.store")
        let custom = Lens(kind: .custom, title: "项目周期", start: instant, end: instant.addingTimeInterval(3600),
                          zoneID: zoneID, createdAt: instant, updatedAt: instant)
        do {
            let store = try CountdownStore.open(at: url)
            try await store.prepare(zoneID: zoneID, now: instant)
            try await store.prepare(zoneID: "UTC", now: instant)
            let seeded = try await store.lenses()
            XCTAssertEqual(seeded.rows.map(\.kind), LensKind.builtIns)
            XCTAssertTrue(seeded.rows.allSatisfy { $0.zoneID == zoneID })
            _ = try await store.saveLens(custom, replacing: false, now: instant, engine: TimeEngine())
            let hidden = try await store.setLensVisibility(custom.id, visible: false, now: instant)
            XCTAssertEqual(hidden.selected, custom.id)
            _ = try await store.reorderLenses([custom.id] + seeded.rows.map(\.id))
            do {
                _ = try await store.deleteLens(seeded.rows[0].id)
                XCTFail("A built-in lens must be protected")
            } catch StoreError.protectedLens {}
        }

        let reopened = try CountdownStore.open(at: url)
        try await reopened.prepare(zoneID: "Europe/Paris", now: instant)
        let recovered = try await reopened.lenses()
        XCTAssertEqual(recovered.selected, custom.id)
        XCTAssertEqual(recovered.rows.count, 7)
        XCTAssertEqual(recovered.rows.first?.id, custom.id)
        XCTAssertFalse(try XCTUnwrap(recovered.rows.first).isVisible)
        XCTAssertEqual(recovered.rows.first?.end, custom.end)
        let restored = try await reopened.setLensVisibility(custom.id, visible: true, now: instant)
        XCTAssertTrue(try XCTUnwrap(restored.rows.first).isVisible)
        let removed = try await reopened.deleteLens(custom.id)
        XCTAssertEqual(removed.selected, removed.rows.first?.id)
        XCTAssertEqual(removed.rows.map(\.kind), LensKind.builtIns)
    }

    @MainActor
    func testPhotoFilesAreIndependentOfPickerAndReopenWithEvent() async throws {
        let directory = try temp()
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("picked.png")
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 96))
        let png = renderer.pngData { canvas in
            UIColor.systemIndigo.setFill()
            canvas.fill(CGRect(x: 0, y: 0, width: 128, height: 96))
        }
        try png.write(to: input)
        let location = directory.appendingPathComponent("Images")
        let vault = ImageVault(directory: location)
        let id = try await vault.importImage(from: input, purpose: .background)
        let iconID = try await vault.importImage(from: input, purpose: .icon)
        try FileManager.default.removeItem(at: input)
        let url = directory.appendingPathComponent("media.store")
        var model = event("照片事件")
        model.backgroundID = id
        model.icon = .photo(iconID)
        do {
            let store = try CountdownStore.open(at: url)
            try await store.prepare(zoneID: zoneID, now: instant)
            _ = try await store.saveEvent(model, replacing: false, now: instant)
        }

        let reopened = try CountdownStore.open(at: url)
        try await reopened.prepare(zoneID: zoneID, now: instant)
        let records = try await reopened.events(.countdown)
        let persistedID = try XCTUnwrap(records.rows.first?.backgroundID)
        let newVault = ImageVault(directory: location)
        let data = await newVault.imageData(id: persistedID, pixels: 64)
        let restored = try XCTUnwrap(data.flatMap { UIImage(data: $0) })
        XCTAssertEqual(restored.size.width, 64)
        let references = try await reopened.referencedPhotos()
        XCTAssertTrue(references.contains(id))
        XCTAssertTrue(references.contains(iconID))
        _ = try await reopened.deleteEvent(model.id, kind: .countdown)
        let remaining = try await reopened.referencedPhotos()
        await newVault.pruneUnreferenced(keeping: remaining)
        let deleted = await newVault.imageData(id: id, pixels: 64)
        XCTAssertNil(deleted)
        let deletedIcon = await newVault.imageData(id: iconID, pixels: 64)
        XCTAssertNil(deletedIcon)
    }

    @MainActor
    func testPreferencesAndCalculatorRestoreDataAndOperation() throws {
        let key = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let preferences = PreferencesModel(defaults: defaults)
        preferences.appearance = .dark
        preferences.automaticColor = false
        XCTAssertEqual(PreferencesModel(defaults: defaults).appearance, .dark)
        XCTAssertFalse(PreferencesModel(defaults: defaults).automaticColor)

        let clock = instant
        let engine = TimeEngine(clock: { clock }, zoneProvider: { TimeZone(identifier: "Asia/Singapore")! })
        let calculator = CalculatorViewModel(engine: engine, defaults: defaults)
        calculator.input.operation = .past
        calculator.update(.days, raw: "１２a3")
        calculator.update(.hours, raw: "7")
        let reopened = CalculatorViewModel(engine: engine, defaults: defaults)
        XCTAssertEqual(reopened.input.operation, .past)
        XCTAssertEqual(reopened.input.parts.days, 123)
        XCTAssertEqual(reopened.input.parts.hours, 7)
        XCTAssertEqual(reopened.input.zoneID, zoneID)
        if case .adjusted(let result) = reopened.result {
            let elapsed: Int = 123 * 86_400 + 7 * 3_600
            XCTAssertEqual(result, instant.addingTimeInterval(-Double(elapsed)))
        } else {
            XCTFail("Restored input must calculate immediately")
        }
    }

    private func event(_ title: String) -> Event {
        Event(kind: .countdown, title: title, anchor: instant.addingTimeInterval(3600), zoneID: zoneID,
              createdAt: instant, updatedAt: instant)
    }

    private func temp() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
