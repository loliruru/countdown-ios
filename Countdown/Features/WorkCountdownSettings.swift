import SwiftUI

struct WorkCountdownSettingsScreen: View {
    let model: WorkCountdownModel
    let automaticColor: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: WorkScheduleSettings
    @State private var editingDay: WorkDayEditor?
    @State private var saveError: String?
    @State private var saving = false

    init(model: WorkCountdownModel, automaticColor: Bool) {
        self.model = model
        self.automaticColor = automaticColor
        _draft = State(initialValue: model.settings)
    }

    var body: some View {
        Form {
            Section {
                timePicker("上班时间", selection: $draft.start)
                timePicker("下班时间", selection: $draft.end)
                WeekdaySelector(mask: $draft.weekdays, tint: palette.accent)
                Picker("非工作日的今日工作透镜", selection: Binding(
                    get: { draft.lensInactiveWork ?? .show },
                    set: { draft.lensInactiveWork = $0 }
                )) {
                    Text("显示").tag(InactiveWork.show)
                    Text("隐藏").tag(InactiveWork.hide)
                }
            } header: {
                Text("工作班次")
            } footer: {
                Text("时间透镜的「今日工作」与锁屏倒计时共用这份班表。")
                if let zoneID = draft.zoneID {
                    Text("工作时区 \(zoneID)")
                } else {
                    Text("工作时间跟随设备时区。")
                }
                if draft.end < draft.start {
                    Text("该班次跨午夜，按上班当天判定是否工作。")
                }
            }
            Section {
                switchRow("从工作进度中扣除午休", isOn: $draft.deductLunch, identifier: "work-deduct-lunch")
                timePicker("午休开始", selection: $draft.lunchStart)
                    .disabled(!draft.deductLunch)
                timePicker("午休结束", selection: $draft.lunchEnd)
                    .disabled(!draft.deductLunch)
            } footer: {
                Text("小组件和实时活动的工作进度在午休期间暂停，下班倒计时继续。时间透镜按整个班次显示进度。")
            }
            specialDays
            Section {
                switchRow("自动锁屏倒计时", isOn: $draft.widgetEnabled, identifier: "work-widget-enabled")
                switchRow("实时活动与灵动岛", isOn: $draft.activityEnabled, identifier: "work-activity-enabled")
                if draft.activityEnabled, let message = model.activityMessage {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("锁屏与灵动岛")
            } footer: {
                Text("实时活动可在 App 前台开启，或在下次上班时由 iOS 提醒并开启，单次最长 8 小时。")
            }
            if model.settings.widgetEnabled { widgetSync }
            if let issue = draft.validationIssue {
                Text(issue).font(.footnote).foregroundStyle(.red)
            }
        }
        .disabled(saving)
        .task(id: scenePhase) {
            if scenePhase == .active, model.settings.widgetEnabled {
                await model.checkWidgetSync()
            }
        }
        .navigationTitle("上下班倒计时")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saving ? "正在存储…" : "存储") {
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            try await model.save(draft)
                            dismiss()
                        } catch {
                            saveError = error.localizedDescription
                        }
                    }
                }
                .disabled(saving || draft.validationIssue != nil)
                .accessibilityIdentifier("save-work-countdown")
            }
        }
        .sheet(item: $editingDay) { day in
            WorkDayOverrideScreen(day: day) { civilDate, kind in
                if let old = day.existingDay, old != civilDate { draft.overrides.removeValue(forKey: old) }
                draft.overrides[civilDate] = kind
            }
            .environment(\.timeZone, workZone)
        }
        .alert("无法存储", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("好") { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    private var specialDays: some View {
        Section {
            ForEach(draft.overrides.keys.sorted(by: { specialDate($0) < specialDate($1) }), id: \.self) { day in
                if let kind = draft.overrides[day] {
                    Button {
                        editingDay = WorkDayEditor(date: specialDate(day), kind: kind, existingDay: day)
                    } label: {
                        LabeledContent {
                            Text(kind.label).foregroundStyle(.secondary)
                        } label: {
                            Text(specialDate(day), style: .date)
                                .environment(\.timeZone, workZone)
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("删除", role: .destructive) { draft.overrides.removeValue(forKey: day) }
                    }
                }
            }
            Button("添加特殊日期", systemImage: "calendar.badge.plus") {
                editingDay = WorkDayEditor(date: .now, kind: .holiday, existingDay: nil)
            }
            .accessibilityIdentifier("add-work-date")
        } header: {
            Text("节假日与特殊工作日")
        } footer: {
            Text("逐日添加节假日或补班日。特殊日期优先于每周工作日，可向左轻扫删除。")
        }
    }

    private var palette: DesignPalette {
        DesignPalette(dark: colorScheme == .dark, tone: .lens, automatic: automaticColor)
    }

    private var workZone: TimeZone { WorkSchedule(settings: draft).zone }

    private var widgetSync: some View {
        Section("锁屏同步") {
            LabeledContent("共享班表", value: widgetSharingMessage)
                .accessibilityIdentifier("work-widget-sharing-message")
            LabeledContent("锁屏小组件", value: widgetPlacementMessage)
            if model.widgetPlacement == .automatic {
                LabeledContent("时间线") {
                    if let receipt = model.widgetReceipt, receipt.buildNumber == WorkCountdownStorage.buildNumber {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(receipt.settings == model.settings ? "已生成当前班表" : "等待更新班表")
                            Text(receipt.generatedAt, format: .dateTime.month().day().hour().minute())
                                .font(.caption)
                        }
                    } else {
                        Text("等待扩展读取班表")
                    }
                }
            }
            Button("重新检查锁屏同步", systemImage: "arrow.clockwise") {
                Task { await model.checkWidgetSync(refresh: true) }
            }
        }
    }

    private var widgetSharingMessage: String {
        switch model.sharingStatus {
        case .unavailable: "无法访问共享容器"
        case .failed: "写入共享班表失败"
        case .unchanged, .published: "已发布"
        case nil: "等待发布"
        }
    }

    private var widgetPlacementMessage: String {
        switch model.widgetPlacement {
        case .automatic: "已添加自动版"
        case .legacy: "请移除旧版并添加自动版"
        case .missing: "请添加「上下班倒计时（自动）」"
        case .unknown: "等待 iOS 返回状态"
        }
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>, identifier: String) -> some View {
        HStack(spacing: 8) {
            Text(title).accessibilityHidden(true)
            Spacer(minLength: 4)
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
    }

    private func timePicker(_ title: String, selection: Binding<LocalTime>) -> some View {
        let reference = Date(timeIntervalSinceReferenceDate: 0)
        let engine = TimeEngine()
        return DatePicker(title, selection: Binding {
            reference.addingTimeInterval(selection.wrappedValue.seconds)
        } set: {
            selection.wrappedValue = engine.localTime($0, in: TimeEngine.utc)
        }, displayedComponents: .hourAndMinute)
        .environment(\.timeZone, TimeEngine.utc)
    }

    private func specialDate(_ civilDate: CivilDate) -> Date {
        (try? TimeEngine().wallDate(civilDate, .noon, in: workZone)) ?? .now
    }
}

private struct WorkDayEditor: Identifiable {
    let id = UUID()
    let date: Date
    let kind: WorkdayOverride
    let existingDay: CivilDate?
}

private struct WorkDayOverrideScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.timeZone) private var timeZone
    @State private var date: Date
    @State private var kind: WorkdayOverride
    let save: (CivilDate, WorkdayOverride) -> Void

    init(day: WorkDayEditor, save: @escaping (CivilDate, WorkdayOverride) -> Void) {
        _date = State(initialValue: day.date)
        _kind = State(initialValue: day.kind)
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("日期", selection: $date, displayedComponents: .date)
                Picker("当天安排", selection: $kind) {
                    Text(WorkdayOverride.holiday.label).tag(WorkdayOverride.holiday)
                    Text(WorkdayOverride.working.label).tag(WorkdayOverride.working)
                }
                .pickerStyle(.inline)
            }
            .navigationTitle("特殊日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        save(TimeEngine().civilDate(date, in: timeZone), kind)
                        dismiss()
                    }
                    .accessibilityIdentifier("save-work-date")
                }
            }
        }
    }
}

private extension WorkdayOverride {
    var label: String {
        switch self {
        case .holiday: "节假日"
        case .working: "特殊工作日"
        }
    }
}
