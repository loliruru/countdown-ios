import SwiftUI

private struct LensEditRequest: Identifiable {
    let lens: Lens
    let replacing: Bool
    var id: UUID { lens.id }
}

private enum LensPresentation: Identifiable {
    case manager
    case editor(LensEditRequest)

    var id: String {
        switch self {
        case .manager: "manager"
        case .editor(let request): request.id.uuidString
        }
    }
}

struct LensScreen: View {
    let model: LensViewModel
    let active: Bool
    let revision: Int
    let automaticColor: Bool
    let settings: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage("scroll.lenses") private var scrollID: String?
    @State private var now = Date()
    @State private var presentation: LensPresentation?
    @State private var deleting: Lens?

    private var palette: DesignPalette { DesignPalette(dark: scheme == .dark, tone: .lens, automatic: automaticColor) }

    var body: some View {
        let rows = model.visibleReadings(at: now)
        let selected = rows.first { $0.id == model.state.selected } ?? rows.first
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let selected {
                        featured(selected)
                            .id(selected.id)
                            .transition(.opacity)
                        overview(rows, current: selected.id)
                    } else {
                        EmptyPanel(symbol: "circle.lefthalf.filled", title: "暂无可见透镜",
                                   text: "可以从管理中重新显示透镜，或创建自己的时间区间。",
                                   accent: palette.accent, actionTitle: "管理透镜") { presentation = .manager }
                            .modifier(SurfaceCard(palette: palette))
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: selected?.id)
                .padding(.horizontal, 20)
                .padding(.top, 9)
                .padding(.bottom, 20)
            }
            .scrollPosition(id: $scrollID, anchor: .top)
            .background { CanvasBackground(palette: palette) }
            .navigationTitle("时间透镜")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("管理透镜", systemImage: "slider.horizontal.3") { presentation = .manager }
                        .disabled(model.isWriting)
                        .accessibilityIdentifier("manage-lenses")
                    Button("新建自定义透镜", systemImage: "plus", action: create)
                        .disabled(model.isWriting)
                        .accessibilityIdentifier("add-lens")
                    SettingsButton(action: settings)
                }
            }
        }
        .tint(palette.accent)
        .task { await model.load() }
        .task(id: TickKey(active: active && presentation == nil, revision: revision, rows: model.state.rows)) {
            guard active, presentation == nil else { return }
            await refreshProgress()
        }
        .sheet(item: $presentation) { sheet in
            switch sheet {
            case .manager:
                LensManager(model: model, palette: palette)
            case .editor(let request):
                LensEditor(request: request, model: model, palette: palette)
            }
        }
        .confirmationDialog("删除透镜", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { lens in
            Button("删除", role: .destructive) { Task { await model.delete(lens) } }
        } message: { lens in
            Text("确定删除「\(lens.title)」？")
        }
        .alert("操作未完成", isPresented: Binding(get: { model.issue != nil }, set: { if !$0 { model.issue = nil } })) {
            Button("好") { model.issue = nil }
        } message: {
            Text(model.issue ?? "")
        }
    }

    private struct TickKey: Equatable {
        let active: Bool
        let revision: Int
        let rows: [Lens]
    }

    private func refreshProgress() async {
        let engine = model.services.engine
        while !Task.isCancelled {
            now = engine.now
            var delay = 30.0
            for lens in model.state.rows where lens.isVisible {
                if let progress = try? engine.lensProgress(lens, at: now), let window = progress.window {
                    for edge in [window.start, window.end] where edge > now {
                        delay = min(delay, edge.timeIntervalSince(now))
                    }
                }
                if lens.kind == .work, let zone = try? engine.zone(lens.zoneID) {
                    if let end = try? engine.period(.day, in: zone, at: now).end, end > now {
                        delay = min(delay, end.timeIntervalSince(now))
                    }
                    // A completed overnight shift can still be the active reference before the next shift begins.
                    let today = engine.civilDate(now, in: zone)
                    if let start = try? engine.wallDate(today, lens.workStart, in: zone), start > now {
                        delay = min(delay, start.timeIntervalSince(now))
                    }
                }
            }
            do { try await Task.sleep(for: .seconds(max(0.05, delay))) }
            catch { return }
        }
    }

    private func featured(_ item: LensReading) -> some View {
        CoverSurface(palette: palette, color: coverColor(item.lens.kind)) {
            VStack(alignment: .leading, spacing: 17) {
                HStack(spacing: 12) {
                    EventBadge(icon: item.lens.icon, vault: model.services.photos, tint: .white, size: 47)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.lens.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        if item.lens.title != TimeText.lensKind(item.lens.kind) {
                            Text(TimeText.lensKind(item.lens.kind)).font(.caption).foregroundStyle(.white.opacity(0.82))
                        }
                    }
                    Spacer(minLength: 0)
                }
                if let progress = item.progress {
                    Text(TimeText.percentage(progress.fraction))
                        .font(.system(.largeTitle, design: .rounded, weight: .regular).monospacedDigit())
                        .contentTransition(reduceMotion ? .identity : .numericText(value: progress.fraction))
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: progress.fraction)
                    LensBar(value: progress.fraction, tone: .white, height: 7)
                    LensSummary(progress: progress, color: .white.opacity(0.9))
                    if let window = progress.window {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("开始 \(TimeText.date(window.start, zoneID: item.lens.zoneID))")
                            Text("结束 \(TimeText.date(window.end, zoneID: item.lens.zoneID))")
                        }
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.82))
                    }
                } else {
                    Label("本周期暂时无法计算", systemImage: "exclamationmark.circle").font(.subheadline)
                }
            }
        }
        .accessibilityIdentifier("selected-lens")
    }

    private func overview(_ rows: [LensReading], current: UUID) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("全部透镜").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(rows.count) 项").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 3)
            LazyVStack(spacing: 8) {
                ForEach(rows) { item in
                    row(item, selected: current == item.id).id(item.id.uuidString)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .scrollTargetLayout()
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: rows.map(\.id))
    }

    private func row(_ item: LensReading, selected: Bool) -> some View {
        Button { model.choose(item.id) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 11) {
                    EventBadge(icon: item.lens.icon, vault: model.services.photos, tint: palette.accent)
                    Text(item.lens.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(palette.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let progress = item.progress {
                        Text(TimeText.percentage(progress.fraction))
                            .font(.footnote.monospacedDigit().weight(.semibold))
                            .foregroundStyle(palette.accent)
                    }
                    if selected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accent).accessibilityHidden(true)
                    }
                }
                if let progress = item.progress {
                    if progress.state != .inactive { LensBar(value: progress.fraction, tone: palette.accent, height: 4) }
                    LensSummary(progress: progress, color: .secondary)
                } else {
                    Text("本周期暂时无法计算").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(13)
            .modifier(SurfaceCard(palette: palette, radius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("lens-row")
        .accessibilityAction(named: "编辑") { edit(item.lens) }
        .contextMenu {
            Button("编辑", systemImage: "pencil") { edit(item.lens) }
            if item.lens.kind == .custom {
                Button("删除", systemImage: "trash", role: .destructive) { deleting = item.lens }
            }
        }
    }

    private func create() { presentation = .editor(LensEditRequest(lens: model.draft(), replacing: false)) }
    private func edit(_ lens: Lens) { presentation = .editor(LensEditRequest(lens: lens, replacing: true)) }

    private func coverColor(_ kind: LensKind) -> EventColor {
        guard automaticColor else { return .inherited }
        switch kind {
        case .day, .custom: return .slate
        case .week: return .iris
        case .month, .lunarYear: return .rose
        case .year: return .sea
        case .work: return .dusk
        }
    }
}

private struct LensBar: View {
    let value: Double
    let tone: Color
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(tone.opacity(0.21))
                .overlay(alignment: .leading) {
                    Capsule().fill(tone).frame(width: proxy.size.width * CGFloat(value))
                }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.32), value: value)
        .accessibilityHidden(true)
    }
}

private struct LensSummary: View {
    let progress: TimeProgress
    let color: Color

    var body: some View {
        let status: String = switch progress.state {
        case .inactive: "今日不工作"
        case .beforeStart: "尚未开始"
        case .active: "已过 \(TimeText.duration(progress.elapsed))"
        case .complete: "已完成"
        }
        let duration: String? = switch progress.state {
        case .inactive: nil
        case .beforeStart, .active: "剩余 \(TimeText.duration(progress.remaining))"
        case .complete: "已过 \(TimeText.duration(progress.elapsed))"
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Text(status)
                if let duration {
                    Spacer(minLength: 2)
                    Text(duration)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 3) {
                Text(status)
                if let duration { Text(duration) }
            }
        }
        .foregroundStyle(color)
        .font(.caption)
    }
}

private struct LensManager: View {
    let model: LensViewModel
    let palette: DesignPalette
    @Environment(\.dismiss) private var dismiss
    @State private var editing: LensEditRequest?
    @State private var deleting: Lens?
    @State private var orderMode: EditMode = .inactive

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.state.rows) { lens in
                    HStack(spacing: 9) {
                        lensTitle(lens)
                        if !orderMode.isEditing {
                            Spacer(minLength: 4)
                            Toggle(isOn: Binding(get: { lens.isVisible }, set: { value in
                                Task { await model.show(lens, visible: value) }
                            })) {
                                Text("显示\(lens.title)")
                            }
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .fixedSize()
                            .accessibilityLabel("显示\(lens.title)")
                            .accessibilityIdentifier("lens-visibility-\(lens.kind.rawValue)")
                            Menu("操作", systemImage: "ellipsis.circle") {
                                Button("编辑", systemImage: "pencil") { editing = LensEditRequest(lens: lens, replacing: true) }
                                if lens.kind == .custom {
                                    Button("删除", systemImage: "trash", role: .destructive) { deleting = lens }
                                }
                            }
                            .frame(width: 44, height: 44)
                        }
                    }
                }
                .onMove { source, destination in
                    var ordered = model.state.rows.map(\.id)
                    ordered.move(fromOffsets: source, toOffset: destination)
                    let ids = ordered
                    Task { await model.reorder(ids) }
                }
            }
            .environment(\.editMode, $orderMode)
            .disabled(model.isWriting)
            .navigationTitle("管理透镜")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { EditButton().environment(\.editMode, $orderMode) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("close-lens-manager")
                }
            }
        }
        .tint(palette.accent)
        .sheet(item: $editing) { LensEditor(request: $0, model: model, palette: palette) }
        .confirmationDialog("删除透镜", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { lens in
            Button("删除", role: .destructive) { Task { await model.delete(lens) } }
        }
        .alert("操作未完成", isPresented: Binding(get: { model.issue != nil }, set: { if !$0 { model.issue = nil } })) {
            Button("好") { model.issue = nil }
        } message: {
            Text(model.issue ?? "")
        }
    }

    private func lensTitle(_ lens: Lens) -> some View {
        HStack(spacing: 9) {
            EventBadge(icon: lens.icon, vault: model.services.photos, tint: palette.accent, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(lens.title).font(.body.weight(.medium))
                if lens.title != TimeText.lensKind(lens.kind) {
                    Text(TimeText.lensKind(lens.kind)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct LensEditor: View {
    let request: LensEditRequest
    let model: LensViewModel
    let palette: DesignPalette
    @Environment(\.dismiss) private var dismiss
    @State private var lens: Lens
    @State private var start: Date
    @State private var end: Date
    @State private var workStart: Date
    @State private var workEnd: Date
    @State private var manualStart: Date
    @State private var manualEnd: Date
    @State private var hasManualStart: Bool
    @State private var hasManualEnd: Bool
    @State private var visual = false
    @State private var isSaving = false
    @State private var saved = false
    @State private var issue: String?
    @State private var photos = DraftPhotos()
    @FocusState private var titleFocused: Bool

    private var engine: TimeEngine { model.services.engine }
    private var zone: TimeZone { TimeZone(identifier: lens.zoneID) ?? engine.deviceZone }

    init(request: LensEditRequest, model: LensViewModel, palette: DesignPalette) {
        self.request = request
        self.model = model
        self.palette = palette
        let value = request.lens
        let engine = model.services.engine
        let zone = TimeZone(identifier: value.zoneID) ?? engine.deviceZone
        let now = engine.now
        let reference = CivilDate(year: 2030, month: 1, day: 15)
        let automatic = value.kind == .lunarYear ? try? engine.lunarWindow(at: now, in: zone, start: nil, end: nil) : nil
        _lens = State(initialValue: value)
        _start = State(initialValue: value.start ?? now)
        _end = State(initialValue: value.end ?? now)
        _workStart = State(initialValue: (try? engine.wallDate(reference, value.workStart, in: zone)) ?? now)
        _workEnd = State(initialValue: (try? engine.wallDate(reference, value.workEnd, in: zone)) ?? now)
        _hasManualStart = State(initialValue: value.manualLunarStart != nil)
        _hasManualEnd = State(initialValue: value.manualLunarEnd != nil)
        _manualStart = State(initialValue: value.manualLunarStart.flatMap { try? engine.startOfDay($0, in: zone) } ?? automatic?.start ?? now)
        _manualEnd = State(initialValue: value.manualLunarEnd.flatMap { try? engine.startOfDay($0, in: zone) }
                            ?? automatic?.end ?? now.addingTimeInterval(365 * 86_400))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("透镜名称", text: $lens.title)
                        .focused($titleFocused)
                        .submitLabel(.done)
                        .onSubmit { titleFocused = false }
                        .accessibilityIdentifier("lens-name")
                    LabeledContent("类型", value: TimeText.lensKind(lens.kind))
                    Toggle("在透镜列表显示", isOn: $lens.isVisible)
                }
                switch lens.kind {
                case .custom: customWindow
                case .work: schedule
                case .lunarYear: manualBoundaries
                default: EmptyView()
                }
                Section {
                    LabeledContent("时区", value: lens.zoneID).font(.subheadline)
                    DisclosureGroup("图标", isExpanded: $visual) {
                        IconEditor(icon: $lens.icon, defaultKey: "calendar", defaultEmoji: "⏳",
                                   accent: palette.accent, vault: model.services.photos, draft: photos)
                    }
                }
                if let issue = issue ?? photos.issue {
                    Section { Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
                }
            }
            .environment(\.calendar, engine.calendar(in: zone))
            .environment(\.timeZone, zone)
            .navigationTitle(request.replacing ? "编辑透镜" : "新建自定义透镜")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(isSaving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        titleFocused = false
                        Task { await save() }
                    }
                    .disabled(isSaving || photos.isImporting)
                    .accessibilityIdentifier("save-lens")
                }
            }
        }
        .tint(palette.accent)
        .interactiveDismissDisabled(isSaving)
        .sensoryFeedback(.success, trigger: saved)
        .onDisappear {
            let ids = photos.ids
            Task { await model.services.discardUnusedPhotos(ids) }
        }
    }

    private var customWindow: some View {
        Section("时间区间") {
            DatePicker("开始日期", selection: $start, displayedComponents: .date)
            DatePicker("开始时间", selection: $start, displayedComponents: .hourAndMinute)
            DatePicker("结束日期", selection: $end, displayedComponents: .date)
            DatePicker("结束时间", selection: $end, displayedComponents: .hourAndMinute)
        }
    }

    private var schedule: some View {
        Section("工作安排") {
            WeekdaySelector(mask: $lens.workdays, tint: palette.accent)
            DatePicker("上班时间", selection: $workStart, displayedComponents: .hourAndMinute)
            DatePicker("下班时间", selection: $workEnd, displayedComponents: .hourAndMinute)
            if engine.localTime(workEnd, in: zone) < engine.localTime(workStart, in: zone) {
                Text("次日下班，进度归属于上班当天。").font(.footnote).foregroundStyle(.secondary)
            }
            Picker("非工作日", selection: $lens.inactiveWork) {
                Text("显示今日不工作").tag(InactiveWork.show)
                Text("隐藏").tag(InactiveWork.hide)
            }
        }
    }

    private var manualBoundaries: some View {
        Section {
            Toggle("手动设置本年边界", isOn: $hasManualStart)
            if hasManualStart { DatePicker("本年正月初一", selection: $manualStart, displayedComponents: .date) }
            Toggle("手动设置下年边界", isOn: $hasManualEnd)
            if hasManualEnd { DatePicker("下年正月初一", selection: $manualEnd, displayedComponents: .date) }
        } header: {
            Text("农历年度")
        } footer: {
            Text("日期使用公历。关闭手动设置时，使用自动计算的春节日期。")
        }
    }

    private func save() async {
        guard !isSaving, !photos.isImporting else { return }
        isSaving = true
        defer { isSaving = false }
        issue = nil
        var value = lens
        if value.kind == .custom {
            value.start = start
            value.end = end
        }
        if value.kind == .work {
            value.workStart = engine.localTime(workStart, in: zone)
            value.workEnd = engine.localTime(workEnd, in: zone)
        }
        if value.kind == .lunarYear {
            value.manualLunarStart = hasManualStart ? engine.civilDate(manualStart, in: zone) : nil
            value.manualLunarEnd = hasManualEnd ? engine.civilDate(manualEnd, in: zone) : nil
        }
        do {
            try await model.save(value, replacing: request.replacing)
            saved = true
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}
