import ActivityKit
import SwiftUI
import WidgetKit

struct WorkCountdownLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkActivityAttributes.self) { context in
            WorkActivityPresentation(context: context)
                .lockScreen
                .activityBackgroundTint(.clear)
                .widgetURL(WorkCountdownStorage.settingsURL)
        } dynamicIsland: { context in
            let presentation = WorkActivityPresentation(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(presentation.title, systemImage: presentation.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(presentation.islandAccent)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if presentation.status == .working {
                        WorkPercent(shift: context.state.shift, snapshot: context.attributes.activatedAt)
                            .font(.subheadline.weight(.semibold))
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    presentation.expanded
                }
            } compactLeading: {
                Image(systemName: presentation.symbol)
                    .foregroundStyle(presentation.islandAccent)
                    .accessibilityLabel(presentation.title)
            } compactTrailing: {
                presentation.compact
            } minimal: {
                Image(systemName: presentation.symbol)
                    .foregroundStyle(presentation.islandAccent)
                    .accessibilityLabel(presentation.title)
            }
            .widgetURL(WorkCountdownStorage.settingsURL)
            .keylineTint(presentation.islandAccent)
        }
    }
}

private struct WorkActivityPresentation {
    enum Status {
        case working, finished, expired
    }

    let context: ActivityViewContext<WorkActivityAttributes>
    let status: Status

    init(context: ActivityViewContext<WorkActivityAttributes>) {
        self.context = context
        let shift = context.state.shift
        if context.state.finished || .now >= shift.end {
            status = .finished
        } else if context.isStale {
            let staleDate = shift.activityStaleDate(activatedAt: context.attributes.activatedAt)
            status = staleDate == shift.end ? .finished : .expired
        } else {
            status = .working
        }
    }

    var title: String {
        switch status {
        case .working: "距下班"
        case .finished: "已下班"
        case .expired: "实时活动已到时限"
        }
    }

    var symbol: String {
        switch status {
        case .working: "briefcase.fill"
        case .finished: "checkmark"
        case .expired: "clock"
        }
    }

    var islandAccent: Color { Color(red: 1, green: 0.76, blue: 0.57) }

    var lockScreen: some View {
        WorkActivityLockCard(presentation: self)
    }

    @ViewBuilder var compact: some View {
        switch status {
        case .working:
            WorkTimer(from: context.state.shift.start, until: context.state.shift.end, alignment: .trailing)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(width: 49, alignment: .trailing)
        case .finished:
            Text("完成").font(.caption2.weight(.semibold))
        case .expired:
            Text("到时").font(.caption2.weight(.semibold))
        }
    }

    var expanded: some View {
        VStack(alignment: .leading, spacing: 6) {
            if status == .working {
                WorkTimer(from: context.state.shift.start, until: context.state.shift.end)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                WorkProgressBar(shift: context.state.shift, tint: islandAccent)
            } else {
                Text(status == .finished ? "本班次工作已完成" : "在锁屏小组件查看剩余时间")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
}

private struct WorkActivityLockCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let presentation: WorkActivityPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: presentation.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 30, height: 30)
                    .background(accent.opacity(0.15), in: Circle())
                    .overlay { Circle().strokeBorder(accent.opacity(0.25)) }
                    .accessibilityHidden(true)
                Text(presentation.title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                if presentation.status == .working {
                    WorkPercent(shift: presentation.context.state.shift,
                                snapshot: presentation.context.attributes.activatedAt)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accent)
                }
            }
            if presentation.status == .working {
                let shift = presentation.context.state.shift
                WorkTimer(from: shift.start, until: shift.end)
                    .font(.system(size: 35, weight: .semibold, design: .rounded))
                WorkProgressBar(shift: shift, tint: accent)
            } else {
                Text(presentation.status == .finished ? "本班次工作已完成" : "在锁屏小组件查看剩余时间")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: surface, startPoint: .topTrailing, endPoint: .bottomLeading)
                Circle()
                    .strokeBorder(accent.opacity(0.13), lineWidth: 1)
                    .frame(width: 120, height: 120)
                    .offset(x: 32, y: -70)
            }
        }
        .clipped()
    }

    private var accent: Color {
        colorScheme == .dark ? presentation.islandAccent : Color(red: 0.52, green: 0.25, blue: 0.14)
    }

    private var surface: [Color] {
        if colorScheme == .dark {
            return [Color(red: 0.32, green: 0.20, blue: 0.19), Color(red: 0.12, green: 0.10, blue: 0.15)]
        }
        return [Color(red: 1, green: 0.88, blue: 0.80), Color(red: 1, green: 0.97, blue: 0.94)]
    }
}
