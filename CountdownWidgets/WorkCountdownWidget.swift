import SwiftUI
import WidgetKit

@main
struct CountdownWidgets: WidgetBundle {
    var body: some Widget {
        WorkCountdownWidget()
        WorkCountdownLiveActivity()
    }
}

private struct WorkCountdownWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: WorkCountdownStorage.widgetKind,
            provider: WorkCountdownProvider()
        ) { entry in
            WorkCountdownWidgetView(entry: entry)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
                .widgetURL(WorkCountdownStorage.settingsURL)
        }
        .configurationDisplayName("上下班倒计时（自动）")
        .description("查看下班倒计时和扣除午休后的工作进度。")
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

private struct WorkCountdownEntry: TimelineEntry {
    enum Content {
        case placeholder
        case schedule(WorkCountdownPhase)
        case disabled
        case needsSchedule(WorkWidgetScheduleIssue)
    }

    let date: Date
    let content: Content
    var zone: TimeZone = .autoupdatingCurrent
}

private struct WorkCountdownProvider: TimelineProvider {
    func placeholder(in context: Context) -> WorkCountdownEntry {
        WorkCountdownEntry(date: .now, content: .placeholder)
    }

    private func galleryPreview() -> WorkCountdownEntry {
        let now = Date.now
        let start = now.addingTimeInterval(-3 * 3_600)
        let end = start.addingTimeInterval(9 * 3_600)
        let day = TimeEngine().civilDate(start, in: .current)
        let morning = DateInterval(start: start, end: now)
        let afternoon = DateInterval(start: now.addingTimeInterval(3_600), end: end)
        let shift = WorkShift(day: day, start: start, end: end, workingIntervals: [morning, afternoon])
        return WorkCountdownEntry(date: now, content: .schedule(.working(shift)))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (WorkCountdownEntry) -> Void) {
        if context.isPreview {
            completion(galleryPreview())
        } else {
            completion(entry(at: .now, resolution: WorkWidgetSchedule.resolve(shared: .shared)))
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<WorkCountdownEntry>) -> Void) {
        let now = Date.now
        let storage = WorkCountdownStorage.shared
        let resolution = WorkWidgetSchedule.resolve(shared: storage)
        guard case .available(let settings) = resolution else {
            let retry = now.addingTimeInterval(30 * 60)
            completion(Timeline(entries: [entry(at: now, resolution: resolution)], policy: .after(retry)))
            return
        }
        let timeline: Timeline<WorkCountdownEntry>
        if settings.widgetEnabled {
            let limit = Calendar.current.date(byAdding: .day, value: 8, to: now) ?? now.addingTimeInterval(8 * 86_400)
            let showsPercentage = context.family != .accessoryInline
            let schedule = WorkSchedule(settings: settings)
            let entries = schedule
                .timeline(from: now, until: limit, includesProgressSamples: showsPercentage)
                .map { WorkCountdownEntry(date: $0.date, content: .schedule($0.phase), zone: schedule.zone) }
            let reload = now.addingTimeInterval(showsPercentage ? 86_400 : 7 * 86_400)
            timeline = Timeline(entries: entries, policy: .after(reload))
        } else {
            timeline = Timeline(entries: [WorkCountdownEntry(date: now, content: .disabled)], policy: .never)
        }

        if let buildNumber = WorkCountdownStorage.buildNumber {
            let receipt = WorkWidgetTimelineReceipt(settings: settings, generatedAt: now, buildNumber: buildNumber)
            try? storage.recordWidgetTimeline(receipt)
        }
        completion(timeline)
    }

    private func entry(at date: Date, resolution: WorkWidgetSchedule) -> WorkCountdownEntry {
        switch resolution {
        case .available(let settings):
            let schedule = WorkSchedule(settings: settings)
            let content: WorkCountdownEntry.Content = settings.widgetEnabled ? .schedule(schedule.phase(at: date)) : .disabled
            return WorkCountdownEntry(date: date, content: content, zone: schedule.zone)
        case .unavailable(let issue):
            return WorkCountdownEntry(date: date, content: .needsSchedule(issue))
        }
    }
}

private struct WorkCountdownWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redactionReasons
    let entry: WorkCountdownEntry

    var body: some View {
        if redactionReasons.contains(.privacy) {
            status("班表已隐藏", symbol: "lock").unredacted()
        } else if redactionReasons.contains(.placeholder) || redactionReasons.contains(.invalidated) {
            placeholder
        } else {
            switch entry.content {
            case .placeholder: placeholder
            case .schedule(let phase):
                switch family {
                case .accessoryInline: inline(phase)
                case .accessoryCircular: circle(phase)
                default: rectangle(phase)
                }
            case .disabled: status("倒计时已关闭", symbol: "clock.badge.xmark")
            case .needsSchedule(let issue): setup(issue)
            }
        }
    }

    private var placeholder: some View {
        status("等待班表载入", symbol: "clock").unredacted()
    }

    @ViewBuilder private func setup(_ issue: WorkWidgetScheduleIssue) -> some View {
        let (title, detail) = switch issue {
        case .noSharedContainer: ("无法访问共享班表", "在 App 查看锁屏同步")
        case .notPublished: ("班表待同步", "打开 App 同步班表")
        case .readFailed: ("无法读取班表", "在 App 检查锁屏同步")
        }
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: "calendar.badge.exclamationmark")
                    .font(.system(size: 12, weight: .semibold))
                    .widgetAccentable()
                Text(detail)
            }
            .font(.system(size: 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            status(title, symbol: "calendar.badge.exclamationmark")
        }
    }

    private func inline(_ phase: WorkCountdownPhase) -> some View {
        Group {
            if case .working(let shift) = phase {
                Label {
                    WorkTimer.text(from: shift.start, until: shift.end)
                } icon: {
                    Image(systemName: phase.symbol)
                }
            } else {
                Label(phase.title, systemImage: phase.symbol)
            }
        }
        .monospacedDigit()
    }

    private func circle(_ phase: WorkCountdownPhase) -> some View {
        ZStack {
            if case .working(let shift) = phase {
                if let range = shift.circularProgressRange(at: entry.date) {
                    ProgressView(timerInterval: range, countsDown: false,
                                 label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .progressViewStyle(.circular)
                        .accessibilityHidden(true)
                } else {
                    ProgressView(value: shift.fraction(at: entry.date))
                        .progressViewStyle(.circular)
                        .accessibilityHidden(true)
                }
                VStack(spacing: 2) {
                    WorkTimer(from: shift.start, until: shift.end, alignment: .center)
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .frame(width: 43)
                        .widgetAccentable()
                    WorkPercent(shift: shift, snapshot: entry.date)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                }
            } else {
                VStack(spacing: 3) {
                    Image(systemName: phase.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .widgetAccentable()
                        .accessibilityHidden(true)
                    Text(phase.title)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rectangle(_ phase: WorkCountdownPhase) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: phase.symbol)
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 17, height: 17)
                    .background(.primary.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text(phase.title)
                    .font(.system(size: phase.countdownEnd == nil ? 16 : 11, weight: .semibold))
                Spacer(minLength: 2)
                if case .working(let shift) = phase {
                    WorkPercent(shift: shift, snapshot: entry.date)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .widgetAccentable()
                }
            }
            if case .working(let shift) = phase {
                WorkTimer(from: shift.start, until: shift.end)
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity, alignment: .leading)
                WorkProgressBar(shift: shift, tint: .primary).widgetAccentable()
            } else if case .afterWork = phase {
                EmptyView()
            } else if let next = phase.nextStart {
                nextStart(phase, date: next)
            } else {
                Text("暂无下一班次").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func nextStart(_ phase: WorkCountdownPhase, date: Date) -> some View {
        HStack(spacing: 4) {
            switch phase {
            case .dayOff: Text("下次上班")
            case .beforeWork: Text("上班时间")
            case .afterWork, .working: EmptyView()
            }
            Text(date, format: Date.FormatStyle(timeZone: entry.zone).weekday(.abbreviated).hour().minute())
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder private func status(_ title: String, symbol: String) -> some View {
        if family == .accessoryCircular {
            VStack(spacing: 2) {
                Image(systemName: symbol).font(.headline).accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 9, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        } else {
            Label(title, systemImage: symbol).font(.caption2.weight(.semibold))
        }
    }
}
