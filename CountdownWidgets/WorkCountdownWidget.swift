import AppIntents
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
        AppIntentConfiguration(
            kind: WorkCountdownStorage.widgetKind,
            intent: WorkWidgetConfiguration.self,
            provider: WorkCountdownProvider()
        ) { entry in
            WorkCountdownWidgetView(entry: entry)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
                .widgetURL(WorkCountdownStorage.settingsURL)
        }
        .configurationDisplayName("上下班倒计时")
        .description("查看下班倒计时和扣除午休后的工作进度。")
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

struct WorkWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "上下班倒计时"
    static let description: IntentDescription? = IntentDescription("优先同步 App 的班表。也可粘贴备用班表代码。")

    @Parameter(title: "班表代码", description: "可选。共享班表不可用时使用此代码。")
    var scheduleCode: String?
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
}

private struct WorkCountdownProvider: AppIntentTimelineProvider {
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

    func snapshot(for configuration: WorkWidgetConfiguration, in context: Context) async -> WorkCountdownEntry {
        if context.isPreview { return galleryPreview() }
        let resolution = WorkWidgetSchedule.resolve(code: configuration.scheduleCode, shared: .shared)
        return entry(at: .now, resolution: resolution)
    }

    func timeline(for configuration: WorkWidgetConfiguration, in context: Context) async -> Timeline<WorkCountdownEntry> {
        let now = Date.now
        let resolution = WorkWidgetSchedule.resolve(code: configuration.scheduleCode, shared: .shared)
        guard case .available(let settings) = resolution else {
            let retry = now.addingTimeInterval(30 * 60)
            return Timeline(entries: [entry(at: now, resolution: resolution)],
                            policy: resolution == .unavailable(.invalidCode) ? .never : .after(retry))
        }
        guard settings.widgetEnabled else {
            return Timeline(entries: [WorkCountdownEntry(date: now, content: .disabled)], policy: .never)
        }

        let schedule = WorkSchedule(settings: settings)
        let limit = Calendar.current.date(byAdding: .day, value: 8, to: now) ?? now.addingTimeInterval(8 * 86_400)
        let entries = schedule.timeline(from: now, until: limit, includesProgressSamples: context.family != .accessoryInline)
            .map { WorkCountdownEntry(date: $0.date, content: .schedule($0.phase)) }
        let reload = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now.addingTimeInterval(7 * 86_400)
        return Timeline(entries: entries, policy: .after(reload))
    }

    private func entry(at date: Date, resolution: WorkWidgetSchedule) -> WorkCountdownEntry {
        let content: WorkCountdownEntry.Content
        switch resolution {
        case .available(let settings):
            content = settings.widgetEnabled ? .schedule(WorkSchedule(settings: settings).phase(at: date)) : .disabled
        case .unavailable(let issue):
            content = .needsSchedule(issue)
        }
        return WorkCountdownEntry(date: date, content: content)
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
        status("上下班倒计时", symbol: "briefcase").unredacted()
    }

    @ViewBuilder private func setup(_ issue: WorkWidgetScheduleIssue) -> some View {
        let title = switch issue {
        case .noSharedContainer: "需手动同步班表"
        case .notPublished: "班表待同步"
        case .readFailed: "无法读取班表"
        case .invalidCode: "班表代码无效"
        }
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: "calendar.badge.exclamationmark")
                    .font(.system(size: 12, weight: .semibold))
                    .widgetAccentable()
                Text(issue == .notPublished ? "打开 App 同步班表" : "从 App 复制班表代码")
                if issue != .notPublished { Text("编辑小组件并粘贴") }
            }
            .font(.system(size: 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            status(title, symbol: "calendar.badge.exclamationmark")
        }
    }

    private func inline(_ phase: WorkCountdownPhase) -> some View {
        Group {
            if let end = phase.countdownEnd {
                let timer = WorkTimer.text(from: entry.date, until: end)
                Text("\(Image(systemName: phase.symbol)) \(phase.title) \(timer)")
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
                    Image(systemName: phase.symbol).font(.system(size: 12, weight: .semibold))
                        .widgetAccentable()
                        .accessibilityHidden(true)
                    WorkPercent(shift: shift, snapshot: entry.date)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                }
            } else {
                Image(systemName: phase.symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .widgetAccentable()
                    .accessibilityLabel(phase.title)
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
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 2)
                if case .working(let shift) = phase {
                    WorkPercent(shift: shift, snapshot: entry.date)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .widgetAccentable()
                }
            }
            if case .working(let shift) = phase {
                WorkTimer(from: entry.date, until: shift.end)
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity, alignment: .leading)
                WorkProgressBar(shift: shift, tint: .primary).widgetAccentable()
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
            case .afterWork, .dayOff: Text("下次上班")
            case .beforeWork: Text("上班时间")
            case .working: EmptyView()
            }
            Text(date, format: .dateTime.weekday(.abbreviated).hour().minute())
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder private func status(_ title: String, symbol: String) -> some View {
        if family == .accessoryCircular {
            Image(systemName: symbol).font(.headline).accessibilityLabel(title)
        } else {
            Label(title, systemImage: symbol).font(.caption2.weight(.semibold))
        }
    }
}
