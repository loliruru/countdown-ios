import ActivityKit
import Foundation
import Observation
import WidgetKit

@MainActor @Observable
final class WorkCountdownModel {
    enum WidgetPlacement {
        case unknown, missing, legacy, automatic
    }

    private(set) var settings: WorkScheduleSettings
    private(set) var activityMessage: String?
    private(set) var sharingStatus: WorkCountdownPersistence.SharingResult?
    private(set) var widgetPlacement: WidgetPlacement = .unknown
    private(set) var widgetReceipt: WorkWidgetTimelineReceipt?

    @ObservationIgnored private var persistence: WorkCountdownPersistence
    private let defaults: UserDefaults
    private let isTest: Bool
    private var isActive = false
    private var hasRefreshedSharedWidget = false
    private var syncTask: Task<Void, Never>?
    private var lastZone = TimeZone.current.identifier
    private static let lastShiftKey = "workCountdown.lastActivityShift"

    init(defaults: UserDefaults, testID: String?, legacyWorkLens: Lens?) {
        isTest = testID != nil
        if let testID {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("work-schedule-\(testID).json")
            persistence = WorkCountdownPersistence(local: WorkCountdownStorage(file: file),
                                                    shared: WorkCountdownStorage(file: nil))
        } else {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            let file = directory?.appendingPathComponent("work-schedule.json")
            persistence = WorkCountdownPersistence(local: WorkCountdownStorage(file: file), shared: .shared)
        }
        self.defaults = defaults
        settings = persistence.load().mergingLegacyLens(legacyWorkLens)
    }

    func save(_ updated: WorkScheduleSettings) async throws {
        guard updated != settings else {
            synchronizeWidgetSettings(refresh: true)
            return
        }
        try persistence.local.save(updated)
        let old = settings
        settings = updated
        if old.activityEnabled != updated.activityEnabled {
            defaults.removeObject(forKey: Self.lastShiftKey)
        }
        synchronizeWidgetSettings(refresh: true)
        syncActivity()
        await syncTask?.value
    }

    func setActive(_ active: Bool) {
        isActive = active
        guard active else { return }
        synchronizeWidgetSettings()
        clockChanged(onlyIfZoneChanged: true)
    }

    func checkWidgetSync(refresh: Bool = false) async {
        guard !isTest else { return }
        if refresh { synchronizeWidgetSettings(refresh: true) }
        if let configurations = try? await WidgetCenter.shared.currentConfigurations() {
            if configurations.contains(where: { $0.kind == WorkCountdownStorage.widgetKind }) {
                widgetPlacement = .automatic
            } else if configurations.contains(where: { $0.kind == WorkCountdownStorage.legacyWidgetKind }) {
                widgetPlacement = .legacy
            } else {
                widgetPlacement = .missing
            }
        } else {
            widgetPlacement = .unknown
        }
        widgetReceipt = persistence.shared.readWidgetTimelineReceipt()
    }

    func clockChanged(onlyIfZoneChanged: Bool = false) {
        let zone = TimeZone.current.identifier
        if !onlyIfZoneChanged || lastZone != zone { reloadWidget() }
        lastZone = zone
        syncActivity()
    }

    private func reloadWidget() {
        guard !isTest else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: WorkCountdownStorage.widgetKind)
    }

    private func synchronizeWidgetSettings(refresh: Bool = false) {
        if !isTest {
            persistence = WorkCountdownPersistence(local: persistence.local, shared: .shared)
        }
        let result = persistence.synchronize(settings: settings)
        sharingStatus = result
        switch result {
        case .published, .unchanged:
            if result == .published || refresh || !hasRefreshedSharedWidget {
                reloadWidget()
                hasRefreshedSharedWidget = true
            }
        case .unavailable, .failed:
            hasRefreshedSharedWidget = false
        }
    }

    private func syncActivity() {
        guard !isTest, isActive else { return }
        let previous = syncTask
        // ActivityKit operations suspend. Serialize them and always read the latest settings.
        syncTask = Task { [weak self] in
            await previous?.value
            guard let self, isActive else { return }
            await reconcileActivity(at: .now)
        }
    }

    private func reconcileActivity(at now: Date) async {
        typealias WorkActivity = Activity<WorkActivityAttributes>
        let activities = WorkActivity.activities
        guard settings.activityEnabled else {
            for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
            activityMessage = nil
            return
        }

        let schedule = WorkSchedule(settings: settings)
        let current: WorkShift?
        if case .working(let shift) = schedule.phase(at: now) {
            current = shift
        } else {
            current = nil
        }
        let target = current ?? schedule.nextShift(after: now)
        var retained = false

        for activity in activities {
            let original = activity.content.state.shift
            switch activity.activityState {
            case .pending, .active, .stale: break
            default: continue
            }
            if !retained, let target, target.day == original.day {
                let canKeep = activity.activityState == .pending
                    ? current == nil && activity.attributes.activatedAt == target.start
                    : current != nil && now < target.activityStaleDate(activatedAt: activity.attributes.activatedAt)
                if canKeep {
                    let content = activityContent(for: target, activatedAt: activity.attributes.activatedAt)
                    if content.state != activity.content.state || content.staleDate != activity.content.staleDate {
                        await activity.update(content)
                    }
                    defaults.set(target.start, forKey: Self.lastShiftKey)
                    retained = true
                    continue
                }
            }
            if activity.activityState != .pending,
               let finished = schedule.shift(on: original.day), finished.end <= now {
                let content = ActivityContent(
                    state: WorkActivityAttributes.ContentState(shift: finished, finished: true), staleDate: nil)
                let removeAt = finished.end.addingTimeInterval(30 * 60)
                await activity.end(content, dismissalPolicy: removeAt > now ? .after(removeAt) : .immediate)
            } else {
                if activity.activityState == .pending,
                   defaults.object(forKey: Self.lastShiftKey) as? Date == original.start {
                    defaults.removeObject(forKey: Self.lastShiftKey)
                }
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }

        guard settings == schedule.settings, isActive else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            activityMessage = "请在 iOS 设置中允许此 App 使用实时活动。"
            return
        }
        guard let target else {
            activityMessage = "没有计划中的工作日。"
            return
        }
        if !retained && defaults.object(forKey: Self.lastShiftKey) as? Date == target.start {
            activityMessage = "本班次的实时活动已结束。"
            return
        }

        let activatedAt = current == nil ? target.start : now
        do {
            if !retained {
                let attributes = WorkActivityAttributes(activatedAt: activatedAt)
                let content = activityContent(for: target, activatedAt: activatedAt)
                if current != nil {
                    _ = try WorkActivity.request(attributes: attributes, content: content, pushType: nil)
                } else {
                    _ = try WorkActivity.request(
                        attributes: attributes, content: content, pushType: nil, style: .standard,
                        alertConfiguration: AlertConfiguration(
                            title: "工作倒计时已开始", body: "查看下班倒计时和工作进度。", sound: .default),
                        start: target.start)
                }
                defaults.set(target.start, forKey: Self.lastShiftKey)
            }
            activityMessage = current == nil ? "已安排下一个班次的实时活动。" : "本班次的实时活动正在显示。"
        } catch {
            activityMessage = "iOS 暂时无法开启实时活动。"
        }
    }

    private func activityContent(for shift: WorkShift, activatedAt: Date) -> ActivityContent<WorkActivityAttributes.ContentState> {
        ActivityContent(state: WorkActivityAttributes.ContentState(shift: shift),
                        staleDate: shift.activityStaleDate(activatedAt: activatedAt))
    }
}
