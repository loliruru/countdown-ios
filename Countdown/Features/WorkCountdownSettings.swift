import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct WorkCountdownSettingsScreen: View {
    let model: WorkCountdownModel
    let automaticColor: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WorkScheduleSettings
    @State private var editingDay: WorkDayEditor?
    @State private var saveError: String?
    @State private var copyMessage: String?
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
            } header: {
                Text("工作班次")
            } footer: {
                Text(draft.end < draft.start ? "该班次跨午夜，按上班当天判定是否工作。"
                     : "工作时间跟随设备时区。点按星期以设置每周工作日。")
            }
            Section {
                switchRow("从工作进度中扣除午休", isOn: $draft.deductLunch, identifier: "work-deduct-lunch")
                timePicker("午休开始", selection: $draft.lunchStart)
                    .disabled(!draft.deductLunch)
                timePicker("午休结束", selection: $draft.lunchEnd)
                    .disabled(!draft.deductLunch)
            } footer: {
                Text("午休期间，工作进度暂停，距离下班的倒计时继续。")
            }
            specialDays
            Section {
                switchRow("自动锁屏倒计时", isOn: $draft.widgetEnabled, identifier: "work-widget-enabled")
                if draft.widgetEnabled, let message = widgetSharingMessage {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("work-widget-sharing-message")
                }
                if draft.widgetEnabled {
                    Button("复制备用班表代码", systemImage: "doc.on.doc") {
                        copyWidgetSchedule()
                    }
                    .accessibilityIdentifier("copy-work-widget-schedule")
                    if let copyMessage {
                        Text(copyMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                switchRow("实时活动与灵动岛", isOn: $draft.activityEnabled, identifier: "work-activity-enabled")
                if draft.activityEnabled, let message = model.activityMessage {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("锁屏与灵动岛")
            } footer: {
                Text("在锁屏编辑界面添加「上下班倒计时」。小组件优先同步 App 班表。共享容器不可用时，可在小组件中粘贴备用班表代码。实时活动可在 App 前台开启，或在下次上班时由 iOS 提醒并开启，单次最长 8 小时。")
            }
            if let issue = draft.validationIssue {
                Text(issue).font(.footnote).foregroundStyle(.red)
            }
        }
        .disabled(saving)
        .onChange(of: draft) { copyMessage = nil }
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
                            Text(specialDate(day), format: .dateTime.year().month().day())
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

    private var widgetSharingMessage: String? {
        switch model.sharingStatus {
        case .unavailable: "共享容器不可用。可复制班表代码，在锁屏小组件中手动同步。"
        case .failed: "自动同步未完成。重新打开 App 会重试，也可手动同步。"
        case .unchanged, .published: nil
        }
    }

    private func copyWidgetSchedule() {
        guard let code = WorkWidgetScheduleCode.encode(draft) else {
            copyMessage = "请检查班表设置后再复制。"
            return
        }
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: code]], options: [.localOnly: true])
        copyMessage = "已复制。请粘贴到小组件的「班表代码」。"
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
        (try? TimeEngine().wallDate(civilDate, .noon, in: .current)) ?? .now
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
                        save(TimeEngine().civilDate(date, in: .current), kind)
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
