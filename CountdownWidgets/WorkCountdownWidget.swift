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
        StaticConfiguration(kind: WorkCountdownStorage.widgetKind, provider: WorkCountdownProvider()) { entry in
            WorkCountdownWidgetView(entry: entry)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
                .widgetURL(WorkCountdownStorage.settingsURL)
        }
        .configurationDisplayName("上下班倒计时")
        .description("查看上班或下班还有多久，以及扣除午休后的工作进度。")
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

private struct WorkCountdownEntry: TimelineEntry {
    enum Content {
        case schedule(WorkCountdownPhase)
        case disabled
        case unavailable
    }

    let date: Date
    let content: Content
}

private struct WorkCountdownProvider: TimelineProvider {
    func placeholder(in context: Context) -> WorkCountdownEntry {
        let now = Date.now
        let start = now.addingTimeInterval(-3 * 3_600)
        let end = start.addingTimeInterval(9 * 3_600)
        let day = TimeEngine().civilDate(start, in: .current)
        let morning = DateInterval(start: start, end: now)
        let afternoon = DateInterval(start: now.addingTimeInterval(3_600), end: end)
        let shift = WorkShift(day: day, start: start, end: end, workingIntervals: [morning, afternoon])
        return WorkCountdownEntry(date: now, content: .schedule(.working(shift)))
    }

    func getSnapshot(in context: Context, completion: @escaping (WorkCountdownEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        let now = Date.now
        let settings = try? WorkCountdownStorage.shared.load()
        let content: WorkCountdownEntry.Content
        if let settings {
            content = settings.widgetEnabled ? .schedule(WorkSchedule(settings: settings).phase(at: now)) : .disabled
        } else {
            content = .unavailable
        }
        completion(WorkCountdownEntry(date: now, content: content))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WorkCountdownEntry>) -> Void) {
        completion(loadTimeline(at: .now, family: context.family))
    }

    private func loadTimeline(at now: Date, family: WidgetFamily) -> Timeline<WorkCountdownEntry> {
        guard let settings = try? WorkCountdownStorage.shared.load() else {
            return Timeline(entries: [WorkCountdownEntry(date: now, content: .unavailable)],
                            policy: .after(now.addingTimeInterval(30 * 60)))
        }
        guard settings.widgetEnabled else {
            return Timeline(entries: [WorkCountdownEntry(date: now, content: .disabled)], policy: .never)
        }

        let schedule = WorkSchedule(settings: settings)
        let limit = Calendar.current.date(byAdding: .day, value: 8, to: now) ?? now.addingTimeInterval(8 * 86_400)
        let entries = schedule.timeline(from: now, until: limit, includesProgressSamples: family != .accessoryInline)
            .map { WorkCountdownEntry(date: $0.date, content: .schedule($0.phase)) }
        let reload = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now.addingTimeInterval(7 * 86_400)
        return Timeline(entries: entries, policy: .after(reload))
    }
}

private struct WorkCountdownWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WorkCountdownEntry

    var body: some View {
        switch entry.content {
        case .schedule(let phase):
            switch family {
            case .accessoryInline: inline(phase)
            case .accessoryCircular: circle(phase)
            default: rectangle(phase)
            }
        case .disabled: status("倒计时已关闭", symbol: "clock.badge.xmark")
        case .unavailable: status("工作安排暂不可用", symbol: "calendar.badge.exclamationmark")
        }
    }

    private func inline(_ phase: WorkCountdownPhase) -> some View {
        let title = switch phase {
        case .beforeWork: "上班"
        case .working: "下班"
        case .afterWork: "已下班 · 下次"
        case .dayOff: "休息 · 下次"
        }
        return Group {
            if let end = phase.countdownEnd {
                let timer = WorkTimer.text(from: entry.date, until: end)
                Text("\(Image(systemName: phase.symbol)) \(title) \(timer)")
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
                VStack(spacing: 3) {
                    Image(systemName: phase.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .widgetAccentable()
                        .accessibilityLabel(phase.title)
                    if let end = phase.countdownEnd {
                        Text(.currentDate, format: .timer(countingDownIn: entry.date..<end, maxFieldCount: 2))
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .frame(width: 42)
                    }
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
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 2)
                if case .working(let shift) = phase {
                    WorkPercent(shift: shift, snapshot: entry.date)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .widgetAccentable()
                }
            }
            if let end = phase.countdownEnd {
                WorkTimer(from: entry.date, until: end)
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if case .working(let shift) = phase {
                    WorkProgressBar(shift: shift, tint: .primary).widgetAccentable()
                } else {
                    nextStart(phase, date: end)
                }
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
            default: EmptyView()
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
