import SwiftUI

struct EventScreen: View {
    let model: EventViewModel
    let active: Bool
    let revision: Int
    let automaticColor: Bool
    let settings: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage private var scrollID: String?
    @SceneStorage private var storedDetail: String?
    @State private var route: [UUID] = []
    @State private var editor: EventEditRequest?
    @State private var deleting: Event?
    @State private var showsOrder = false

    init(model: EventViewModel, active: Bool, revision: Int, automaticColor: Bool, settings: @escaping () -> Void) {
        self.model = model
        self.active = active
        self.revision = revision
        self.automaticColor = automaticColor
        self.settings = settings
        let key = model.kind.rawValue
        _scrollID = SceneStorage(wrappedValue: nil, "scroll.\(key)")
        _storedDetail = SceneStorage(wrappedValue: nil, "detail.\(key)")
    }

    private var isCountdown: Bool { model.kind == .countdown }
    private var name: String { TimeText.eventKind(model.kind) }
    private var palette: DesignPalette {
        DesignPalette(dark: scheme == .dark, tone: isCountdown ? .countdown : .countUp, automatic: automaticColor)
    }

    var body: some View {
        @Bindable var binding = model
        NavigationStack(path: $route) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let chosen = model.selected {
                        focus(chosen)
                        eventList
                    } else {
                        EmptyPanel(symbol: isCountdown ? "hourglass" : "stopwatch",
                                   title: isCountdown ? "为值得期待的日子倒数" : "记录走过的时间",
                                   text: isCountdown ? "添加一个目标日期，随时查看还剩多久。" : "选择一个开始时刻，看看已经过去多久。",
                                   accent: palette.accent, actionTitle: "新增\(name)", action: add)
                            .accessibilityIdentifier("empty-events")
                            .modifier(SurfaceCard(palette: palette))
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.21), value: model.state.selected)
                .padding(.horizontal, 20)
                .padding(.top, 9)
                .padding(.bottom, 20)
            }
            .scrollPosition(id: $scrollID, anchor: .top)
            .background { CanvasBackground(palette: palette) }
            .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
                if !model.state.rows.isEmpty { floatingControls }
            }
            .navigationTitle(name)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton(action: settings) } }
            .navigationDestination(for: UUID.self) { id in
                if let event = model.state.rows.first(where: { $0.id == id }) {
                    detail(event)
                } else {
                    ContentUnavailableView("找不到该项目", systemImage: "calendar")
                }
            }
        }
        .tint(palette.accent)
        .task {
            await model.load()
            if isCountdown, route.isEmpty, let id = storedDetail.flatMap(UUID.init(uuidString:)),
               model.state.rows.contains(where: { $0.id == id }) {
                route = [id]
            }
        }
        .onChange(of: route) { _, changed in storedDetail = changed.last?.uuidString }
        .sheet(item: $editor) { request in EventEditor(model: model, request: request, palette: palette) }
        .sheet(isPresented: $showsOrder) {
            OrderSheet(title: "\(name)排序", rows: model.state.rows.map { OrderRow(id: $0.id, title: $0.title) },
                       isWriting: model.isWriting) { ids in Task { await model.reorder(ids) } }
                .tint(palette.accent)
        }
        .confirmationDialog("删除项目", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { event in
            Button("删除", role: .destructive) {
                Task {
                    if await model.delete(event), route.last == event.id { route.removeLast() }
                }
            }
            .accessibilityIdentifier("confirm-event-delete")
            Button("取消", role: .cancel) {}
        } message: { event in
            Text("确定删除「\(event.title)」？")
        }
        .alert("操作未完成", isPresented: Binding(get: { binding.issue != nil },
                                              set: { if !$0 { binding.issue = nil } })) {
            Button("好") { binding.issue = nil }
        } message: {
            Text(binding.issue ?? "")
        }
    }

    @ViewBuilder private func focus(_ event: Event) -> some View {
        if isCountdown {
            Button {
                model.choose(event.id)
                route.append(event.id)
            } label: {
                EventLiveCard(event: event, model: model, palette: palette, detail: false,
                              active: canTick && route.isEmpty, revision: revision)
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("打开倒计时详情")
            .accessibilityIdentifier("selected-event")
            .id(event.id)
            .transition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.21), value: event.id)
        } else {
            EventLiveCard(event: event, model: model, palette: palette, detail: false, active: canTick, revision: revision)
                .accessibilityIdentifier("selected-event")
                .id(event.id)
                .transition(.opacity)
        }
    }

    private var canTick: Bool { active && editor == nil && !showsOrder && deleting == nil }

    private var eventList: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("我的项目").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(model.state.rows.count) 项").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 3)

            LazyVStack(spacing: 8) {
                ForEach(model.state.rows) { event in
                    eventRow(event).id(event.id.uuidString)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .scrollTargetLayout()
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: model.state.rows.map(\.id))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.19), value: model.state.selected)
    }

    private func eventRow(_ event: Event) -> some View {
        let chosen = model.state.selected == event.id
        return Button {
            model.choose(event.id)
            if isCountdown { route.append(event.id) }
        } label: {
            HStack(spacing: 13) {
                EventBadge(icon: event.icon, vault: model.services.photos, tint: palette.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.title).font(.body.weight(.semibold)).foregroundStyle(palette.ink)
                    if event.repeats {
                        Text(TimeText.rule(event))
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else if let anchor = event.anchor {
                        Text(TimeText.date(anchor, zoneID: event.zoneID))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if chosen {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accent)
                            .symbolEffect(.bounce, value: chosen && !reduceMotion)
                    } else if isCountdown {
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .accessibilityHidden(true)
            }
            .padding(12)
            .frame(minHeight: 64)
            .modifier(SurfaceCard(palette: palette, radius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
        .accessibilityIdentifier("event-row")
        .accessibilityAction(named: "编辑") { edit(event) }
        .accessibilityAction(named: "前移") { move(event, by: -1) }
        .accessibilityAction(named: "后移") { move(event, by: 1) }
        .accessibilityAction(named: "删除") { deleting = event }
        .contextMenu {
            Button("编辑", systemImage: "pencil") { edit(event) }
            Button("前移", systemImage: "arrow.up") { move(event, by: -1) }.disabled(model.state.rows.first?.id == event.id)
            Button("后移", systemImage: "arrow.down") { move(event, by: 1) }.disabled(model.state.rows.last?.id == event.id)
            Button("删除", systemImage: "trash", role: .destructive) { deleting = event }
        }
    }

    private var floatingControls: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                if model.state.rows.count > 1 {
                    GlassAction(icon: "arrow.up.arrow.down", label: "排序", accent: palette.accent) { showsOrder = true }
                        .accessibilityIdentifier("event-order")
                }
                GlassAction(icon: "plus", label: "新增\(name)", accent: palette.accent, prominent: true, action: add)
                    .accessibilityIdentifier("add-event")
            }
        }
        .padding(.trailing, 20)
        .padding(.vertical, 6)
        .disabled(model.isWriting)
    }

    private func detail(_ event: Event) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                EventLiveCard(event: event, model: model, palette: palette, detail: true, active: canTick, revision: revision)
                VStack(alignment: .leading, spacing: 14) {
                    LabeledContent("重复", value: TimeText.rule(event))
                    Divider()
                    LabeledContent("时区", value: event.zoneID)
                    Divider()
                    LabeledContent("显示格式", value: event.display == .calendar ? "日历单位" : "总天数")
                }
                .font(.subheadline)
                .padding(17)
                .modifier(SurfaceCard(palette: palette))
            }
            .padding(20)
        }
        .background { CanvasBackground(palette: palette) }
        .navigationTitle(event.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("编辑", systemImage: "pencil") { edit(event) }
                    .accessibilityIdentifier("edit-event")
                Menu("更多操作", systemImage: "ellipsis") {
                    Button("删除", systemImage: "trash", role: .destructive) { deleting = event }
                        .accessibilityIdentifier("delete-event")
                }
                .accessibilityIdentifier("event-detail-menu")
            }
        }
    }

    private func add() { editor = EventEditRequest(event: model.draft(), replacing: false) }
    private func edit(_ event: Event) { editor = EventEditRequest(event: event, replacing: true) }

    private func move(_ event: Event, by offset: Int) {
        var ids = model.state.rows.map(\.id)
        guard let from = ids.firstIndex(of: event.id), ids.indices.contains(from + offset) else { return }
        ids.swapAt(from, from + offset)
        let moved = ids
        Task { await model.reorder(moved) }
    }
}

struct OrderRow: Identifiable {
    let id: UUID
    let title: String
}

struct OrderSheet: View {
    let title: String
    let rows: [OrderRow]
    let isWriting: Bool
    let apply: ([UUID]) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(rows) { row in Text(row.title).accessibilityIdentifier("order-row") }
                    .onMove(perform: move)
            }
            .environment(\.editMode, .constant(.active))
            .disabled(isWriting)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }

    private func move(_ source: IndexSet, _ destination: Int) {
        var ids = rows.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        apply(ids)
    }
}

private struct EventLiveCard: View {
    let event: Event
    let model: EventViewModel
    let palette: DesignPalette
    let detail: Bool
    let active: Bool
    let revision: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if active {
            let start = model.services.engine.now
            TimelineView(.periodic(from: Date(timeIntervalSince1970: floor(start.timeIntervalSince1970)), by: 1)) { _ in
                content(at: model.services.engine.now)
            }
            .id(revision)
        } else {
            content(at: model.services.engine.now)
        }
    }

    private func content(at now: Date) -> some View {
        CoverSurface(palette: palette, color: event.color, photo: event.backgroundID, vault: model.services.photos) {
            VStack(alignment: .leading, spacing: detail ? 23 : 19) {
                header
                if let frame = try? model.services.engine.eventFrame(event, at: now) {
                    if detail, let fraction = frame.fraction {
                        dial(fraction: fraction, frame: frame)
                    } else {
                        TimerNumbers(snapshot: frame.snapshot, style: event.display, compact: false)
                    }
                    footer(frame)
                } else {
                    Label("此事件的时间暂时无法计算", systemImage: "exclamationmark.circle")
                        .font(.subheadline)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            EventBadge(icon: event.icon, vault: model.services.photos, tint: .white, size: 46)
            Text(event.title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.leading)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !detail && event.kind == .countdown {
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.86))
                    .accessibilityHidden(true)
            }
        }
    }

    private func dial(fraction: Double, frame: EventFrame) -> some View {
        VStack(spacing: 14) {
            ZStack {
                RingScale(fraction: fraction, cycle: frame.cycleEnds)
                if !typeSize.isAccessibilitySize {
                    TimerNumbers(snapshot: frame.snapshot, style: event.display, compact: true)
                        .padding(.horizontal, 37)
                } else {
                    Text(TimeText.percentage(fraction))
                        .font(.title.monospacedDigit().weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 292)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("countdown-dial")
            if typeSize.isAccessibilitySize {
                TimerNumbers(snapshot: frame.snapshot, style: event.display, compact: false)
            }
        }
    }

    private func footer(_ frame: EventFrame) -> some View {
        let label: String = switch frame.snapshot.state {
        case .complete: event.repeats ? "本次已到达" : "倒计时已完成"
        case .pending: "尚未开始"
        case .running: event.kind == .countUp ? "开始" : event.repeats ? "下一次" : "目标"
        }
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: frame.snapshot.state == .complete ? "checkmark.circle.fill" : "circle")
                    .font(.caption.weight(.semibold)).accessibilityHidden(true)
                Text(label).font(.caption.weight(.semibold))
            }
            Text(TimeText.date(frame.timestamp, zoneID: event.zoneID))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.88))
        }
    }
}

private struct TimerNumbers: View {
    let snapshot: TimeSnapshot
    let style: DisplayStyle
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var mainSize = 49.0

    private var parts: TimeParts {
        style == .calendar ? snapshot.difference.calendar : snapshot.difference.totalDays
    }

    var body: some View {
        VStack(alignment: compact ? .center : .leading, spacing: compact ? 11 : 13) {
            if style == .totalDays {
                number(parts.days, unit: "天", size: compact ? 43 : mainSize)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: compact ? 10 : 17) { calendarUnits }
                    VStack(alignment: compact ? .center : .leading, spacing: 3) { calendarUnits }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: compact ? 5 : 8) {
                    clockValue(parts.hours)
                    Text(":").foregroundStyle(.white.opacity(0.66))
                    clockValue(parts.minutes)
                    Text(":").foregroundStyle(.white.opacity(0.66))
                    clockValue(parts.seconds)
                }
                .font(compact ? .subheadline.monospacedDigit().weight(.semibold) : .title2.monospacedDigit().weight(.semibold))
                Text("\(parts.hours)小时 \(parts.minutes)分 \(parts.seconds)秒")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TimeText.parts(parts, style: style))
        .accessibilityIdentifier("timer-numbers")
    }

    @ViewBuilder private var calendarUnits: some View {
        number(parts.years, unit: "年", size: compact ? 24 : mainSize * 0.76)
        number(parts.months, unit: "月", size: compact ? 24 : mainSize * 0.76)
        number(parts.days, unit: "天", size: compact ? 24 : mainSize * 0.76)
    }

    private func number(_ value: Int, unit: String, size: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("\(value)")
                .font(.system(size: size, weight: .regular, design: .rounded).monospacedDigit())
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(value)))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: value)
            Text(unit).font(compact ? .caption2 : .subheadline).foregroundStyle(.white.opacity(0.85))
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func clockValue(_ value: Int) -> some View {
        Text(TimeText.two(value))
            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(value)))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: value)
            .fixedSize()
    }
}
