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
    let workCountdown: WorkCountdownModel
    let active: Bool
    let revision: Int
    let automaticColor: Bool
    let settings: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage("scroll.lenses") private var scrollID: String?
    @State private var presentation: LensPresentation?
    @State private var deleting: Lens?

    private var palette: DesignPalette { DesignPalette(dark: scheme == .dark, tone: .lens, automatic: automaticColor) }

    var body: some View {
        NavigationStack {
            ScrollView {
                cards
            }
            .background(alignment: .topLeading) {
                if active && presentation == nil && model.state.rows.contains(where: \.isVisible) {
                    LensTimeline(model: model)
                        .id(revision)
                }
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
        .onChange(of: workCountdown.settings, initial: true) { _, settings in
            model.configureReadings(workSettings: settings)
        }
        .onChange(of: revision) {
            model.configureReadings(workSettings: workCountdown.settings)
        }
        .task { await model.load() }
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

    private var cards: some View {
        let rows = model.visibleReadings
        let selected = rows.first { $0.id == model.state.selected } ?? rows.first
        return VStack(alignment: .leading, spacing: 22) {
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
                LensFeaturedProgress(reading: item)
            }
        }
        .accessibilityElement(children: .contain)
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
                    LensPercentage(reading: item, alignment: .trailing)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.accent)
                    if selected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accent).accessibilityHidden(true)
                    }
                }
                LensBar(reading: item, tone: palette.accent, height: 4, showsInactive: false)
                LensSummary(reading: item, color: .secondary)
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

private struct LensTimeline: View {
    let model: LensViewModel
    @State private var start = Date.now

    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            Color.clear.onChange(of: context.date, initial: true) { _, date in
                model.refreshReadings(at: date)
            }
        }
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct LensFeaturedProgress: View {
    let reading: LensReading

    var body: some View {
        if reading.state != nil {
            LensPercentage(reading: reading, alignment: .leading)
                .font(.system(.largeTitle, design: .rounded, weight: .regular))
                .accessibilityIdentifier("featured-lens-percentage")
            LensBar(reading: reading, tone: .white, height: 7, showsInactive: true)
            LensSummary(reading: reading, color: .white.opacity(0.9))
            LensDates(reading: reading)
        } else {
            Label("本周期暂时无法计算", systemImage: "exclamationmark.circle").font(.subheadline)
        }
    }
}

private struct LensDates: View {
    let reading: LensReading

    var body: some View {
        if let window = reading.window {
            VStack(alignment: .leading, spacing: 4) {
                Text("开始 \(TimeText.date(window.start, zoneID: reading.zoneID))")
                Text("结束 \(TimeText.date(window.end, zoneID: reading.zoneID))")
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.82))
        }
    }
}

private struct LensPercentage: View {
    let reading: LensReading
    let alignment: Alignment
    @Environment(\.locale) private var locale

    var body: some View {
        if let fraction = reading.fraction {
            let label = reading.percentageLabel(for: fraction, locale: locale)
            ZStack(alignment: alignment) {
                LensPercentageWidth(kind: reading.lens.kind, locale: locale).equatable()
                Text(label)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(label))
        }
    }
}

private struct LensPercentageWidth: View, Equatable {
    let kind: LensKind
    let locale: Locale

    var body: some View {
        // Custom lenses retain the legacy format, which only shows decimals between 0% and 100%.
        Text(TimeText.lensPercentage(kind == .custom ? 0.9999 : 1, kind: kind, locale: locale))
            .hidden()
            .accessibilityHidden(true)
    }
}

private struct LensBar: View {
    let reading: LensReading
    let tone: Color
    let height: CGFloat
    let showsInactive: Bool

    var body: some View {
        if let state = reading.state, showsInactive || state != .inactive {
            Capsule().fill(tone.opacity(0.21))
                .overlay { LensBarFill(reading: reading, tone: tone) }
                .frame(height: height)
                .accessibilityHidden(true)
        }
    }
}

private struct LensBarFill: View {
    let reading: LensReading
    let tone: Color

    var body: some View {
        LensBarShape(fraction: reading.fraction ?? 0).fill(tone)
    }
}

private struct LensBarShape: Shape {
    let fraction: Double

    func path(in rect: CGRect) -> Path {
        let width = rect.width * CGFloat(fraction)
        return Capsule().path(in: CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height))
    }
}

private struct LensSummary: View {
    let reading: LensReading
    let color: Color

    var body: some View {
        if let summary = reading.summary {
            labels(summary)
                .foregroundStyle(color)
                .font(.caption)
        } else {
            Text("本周期暂时无法计算").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func labels(_ summary: LensSummaryContent) -> some View {
        let isWork = reading.lens.kind == .work
        let status: String = switch summary.state {
        case .inactive: "今日不工作"
        case .beforeStart: "尚未开始"
        case .active: "\(isWork ? "班次已过" : "已过") \(summary.elapsed.text)"
        case .complete: "已完成"
        }
        let duration: String? = switch summary.state {
        case .inactive: nil
        case .beforeStart: "\(isWork ? "班次时长" : "剩余") \(summary.remaining.text)"
        case .active: "\(isWork ? "距下班" : "剩余") \(summary.remaining.text)"
        case .complete: "\(isWork ? "班次时长" : "已过") \(summary.elapsed.text)"
        }
        return ViewThatFits(in: .horizontal) {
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
                            Menu {
                                Button("编辑", systemImage: "pencil") { editing = LensEditRequest(lens: lens, replacing: true) }
                                if lens.kind == .custom {
                                    Button("删除", systemImage: "trash", role: .destructive) { deleting = lens }
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("\(lens.title)的操作")
                            .accessibilityIdentifier("lens-actions-\(lens.kind.rawValue)")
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
        let automatic = value.kind == .lunarYear ? try? engine.lunarWindow(at: now, in: zone, start: nil, end: nil) : nil
        _lens = State(initialValue: value)
        _start = State(initialValue: value.start ?? now)
        _end = State(initialValue: value.end ?? now)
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
                    LabeledContent("名称") {
                        TextField("透镜名称", text: $lens.title, prompt: Text("输入名称"))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.trailing)
                            .focused($titleFocused)
                            .submitLabel(.done)
                            .onSubmit { titleFocused = false }
                            .accessibilityIdentifier("lens-name")
                    }
                    if let calculationBasis {
                        LabeledContent("计算依据", value: calculationBasis)
                            .accessibilityIdentifier("lens-calculation-basis")
                    }
                    Toggle("在透镜列表显示", isOn: $lens.isVisible)
                }
                switch lens.kind {
                case .custom: customWindow
                case .work:
                    Text("工作班次在「设置 → 上下班倒计时」修改。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                case .lunarYear: manualBoundaries
                default: EmptyView()
                }
                Section {
                    if lens.kind != .work {
                        LabeledContent("时区", value: lens.zoneID).font(.subheadline)
                    }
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

    private var calculationBasis: String? {
        let title = lens.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != TimeText.lensKind(lens.kind) else { return nil }
        return switch lens.kind {
        case .day: "自然日"
        case .week: "自然周（周一至周日）"
        case .month: "公历月"
        case .year: "公历年"
        case .work: "工作班次"
        case .lunarYear: "农历年度"
        case .custom: nil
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
