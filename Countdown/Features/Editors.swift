import Foundation
import Observation
import PhotosUI
import SwiftUI

struct EventEditRequest: Identifiable {
    let event: Event
    let replacing: Bool
    var id: UUID { event.id }
}

@MainActor @Observable
final class DraftPhotos {
    private(set) var ids: Set<String> = []
    private(set) var transfers: Set<UUID> = []
    var issue: String?

    var isImporting: Bool { !transfers.isEmpty }
    func start() -> UUID {
        let id = UUID()
        transfers.insert(id)
        issue = nil
        return id
    }
    func end(_ id: UUID) { transfers.remove(id) }
    func add(_ id: String) { ids.insert(id) }
}

struct EventEditor: View {
    let model: EventViewModel
    let request: EventEditRequest
    let palette: DesignPalette
    @Environment(\.dismiss) private var dismiss
    @State private var event: Event
    @State private var anchor: Date
    @State private var repeatClock: Date
    @State private var rule: RepeatChoice
    @State private var customDays: Int
    @State private var visual = false
    @State private var isSaving = false
    @State private var issue: String?
    @State private var saved = false
    @State private var images = DraftPhotos()
    @FocusState private var titleFocused: Bool

    private var engine: TimeEngine { model.services.engine }
    private var zone: TimeZone { TimeZone(identifier: event.zoneID) ?? engine.deviceZone }
    private var countdown: Bool { event.kind == .countdown }

    init(model: EventViewModel, request: EventEditRequest, palette: DesignPalette) {
        self.model = model
        self.request = request
        self.palette = palette
        let initial = request.event
        let engine = model.services.engine
        let zone = TimeZone(identifier: initial.zoneID) ?? engine.deviceZone
        let date = initial.anchor ?? engine.now
        let time = initial.repeatTime ?? engine.localTime(date, in: zone)
        let reference = CivilDate(year: 2030, month: 1, day: 15)
        _event = State(initialValue: initial)
        _anchor = State(initialValue: date)
        _repeatClock = State(initialValue: (try? engine.wallDate(reference, time, in: zone)) ?? date)
        _rule = State(initialValue: RepeatChoice(event: initial))
        _customDays = State(initialValue: initial.weekdays == 0 ? Weekday.workdays : initial.weekdays)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("项目名称", text: $event.title)
                        .focused($titleFocused)
                        .submitLabel(.done)
                        .onSubmit { titleFocused = false }
                        .accessibilityIdentifier("event-name")
                }
                Section("时间") {
                    if countdown {
                        Picker("重复", selection: $rule) {
                            ForEach(RepeatChoice.allCases) { choice in Text(choice.label).tag(choice) }
                        }
                        .accessibilityIdentifier("event-repeat")
                        if rule == .custom { WeekdaySelector(mask: $customDays, tint: palette.accent) }
                    }
                    if rule == .once || !countdown {
                        DatePicker(countdown ? "目标日期" : "开始日期", selection: $anchor, displayedComponents: .date)
                        DatePicker(countdown ? "目标时间" : "开始时间", selection: $anchor, displayedComponents: .hourAndMinute)
                    } else {
                        DatePicker("重复时间", selection: $repeatClock, displayedComponents: .hourAndMinute)
                    }
                    LabeledContent("时区", value: event.zoneID)
                        .font(.subheadline)
                }
                Section("显示") {
                    Picker("时间格式", selection: $event.display) {
                        Text("年、月、日").tag(DisplayStyle.calendar)
                        Text("总天数").tag(DisplayStyle.totalDays)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("时间格式")
                }
                Section {
                    DisclosureGroup("图标、主题与背景", isExpanded: $visual) {
                        IconEditor(icon: $event.icon, defaultKey: countdown ? "calendar" : "clock", defaultEmoji: countdown ? "⏳" : "⏱️",
                                   accent: palette.accent, vault: model.services.photos, draft: images)
                        PalettePicker(selection: $event.color, palette: palette)
                        BackgroundEditor(id: $event.backgroundID, palette: palette, vault: model.services.photos, draft: images)
                    }
                    .accessibilityIdentifier("event-visual")
                }
                if let issue = issue ?? images.issue {
                    Section { Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
                }
            }
            .environment(\.calendar, engine.calendar(in: zone))
            .environment(\.timeZone, zone)
            .navigationTitle((request.replacing ? "编辑" : "新建") + TimeText.eventKind(event.kind))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(isSaving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        titleFocused = false
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView().controlSize(.small) } else { Text("保存").fontWeight(.semibold) }
                    }
                    .disabled(isSaving || images.isImporting)
                    .accessibilityIdentifier("save-event")
                }
            }
            .tint(palette.accent)
        }
        .interactiveDismissDisabled(isSaving)
        .sensoryFeedback(.success, trigger: saved)
        .onDisappear {
            let ids = images.ids
            Task { await model.services.discardUnusedPhotos(ids) }
        }
    }

    private func save() async {
        guard !isSaving, !images.isImporting else { return }
        isSaving = true
        defer { isSaving = false }
        issue = nil
        var draft = event
        if countdown, rule != .once {
            draft.anchor = nil
            draft.weekdays = rule.mask(custom: customDays)
            let local = engine.localTime(repeatClock, in: zone)
            if request.event.repeats, let previous = request.event.repeatTime,
               previous.hour == local.hour, previous.minute == local.minute {
                draft.repeatTime = previous
            } else {
                draft.repeatTime = LocalTime(hour: local.hour, minute: local.minute)
            }
        } else {
            draft.anchor = anchor
            draft.repeatTime = nil
            draft.weekdays = 0
        }
        do {
            try await model.save(draft, replacing: request.replacing)
            saved = true
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}

struct WeekdaySelector: View {
    @Binding var mask: Int
    let tint: Color

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: 6) {
            ForEach(Weekday.allCases) { day in
                let selected = mask & day.bit != 0
                Button { mask ^= day.bit } label: {
                    Text(TimeText.weekday(day))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? tint : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? tint.opacity(0.16) : Color.secondary.opacity(0.09), in: Capsule())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("星期\(TimeText.weekday(day))")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(.vertical, 4)
    }
}

private struct PalettePicker: View {
    @Binding var selection: EventColor
    let palette: DesignPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("主题").font(.subheadline.weight(.semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 7)], spacing: 7) {
                ForEach(EventColor.allCases, id: \.self) { value in
                    Button {
                        selection = value
                    } label: {
                        VStack(spacing: 5) {
                            Circle()
                                .fill(LinearGradient(colors: palette.cover(value), startPoint: .bottomLeading, endPoint: .topTrailing))
                                .overlay { if selection == value { Image(systemName: "checkmark").foregroundStyle(.white).font(.caption.bold()) } }
                                .frame(width: 32, height: 32)
                            Text(title(value)).font(.caption2).foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(selection == value ? [.isSelected] : [])
                }
            }
        }
        .padding(.vertical, 10)
    }

    private func title(_ color: EventColor) -> String {
        switch color {
        case .inherited: "自动"
        case .iris: "靛青"
        case .sea: "海松"
        case .dusk: "晚霞"
        case .rose: "藕紫"
        case .slate: "雾蓝"
        }
    }
}

struct IconEditor: View {
    @Binding var icon: EventIcon
    let defaultKey: String
    let defaultEmoji: String
    let accent: Color
    let vault: ImageVault
    let draft: DraftPhotos

    private enum Mode: CaseIterable {
        case symbol, emoji, photo

        var label: String {
            switch self {
            case .symbol: "内置"
            case .emoji: "自定义"
            case .photo: "图片"
            }
        }
    }

    private var mode: Binding<Mode> {
        Binding {
            switch icon {
            case .symbol: .symbol
            case .emoji: .emoji
            case .photo: .photo
            }
        } set: { mode in
            switch mode {
            case .symbol: icon = .symbol(defaultKey)
            case .emoji: icon = .emoji(defaultEmoji)
            case .photo: icon = .photo("")
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("图标").font(.subheadline.weight(.semibold))
            Picker("图标类型", selection: mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            switch icon {
            case .symbol(let key):
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 7)], spacing: 7) {
                    ForEach(BuiltInIcon.all) { item in
                        Button { icon = .symbol(item.id) } label: {
                            Image(systemName: item.symbol)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(key == item.id ? accent : .secondary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background((key == item.id ? accent : Color.secondary).opacity(0.14),
                                            in: RoundedRectangle(cornerRadius: 13))
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(item.label)
                        .accessibilityAddTraits(key == item.id ? [.isSelected] : [])
                    }
                }
            case .emoji:
                TextField("输入自定义字符或 Emoji", text: Binding {
                    if case .emoji(let value) = icon { return value }
                    return ""
                } set: { icon = .emoji(String($0.prefix(16))) })
                .textFieldStyle(.roundedBorder)
            case .photo(let id):
                HStack {
                    if !id.isEmpty { EventBadge(icon: icon, vault: vault, tint: accent) }
                    MediaPicker(title: id.isEmpty ? "选择图标图片" : "更换图标图片", vault: vault, purpose: .icon, draft: draft) { icon = .photo($0) }
                }
            }
        }
        .padding(.vertical, 10)
    }
}

private struct BackgroundEditor: View {
    @Binding var id: String?
    let palette: DesignPalette
    let vault: ImageVault
    let draft: DraftPhotos

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("背景照片").font(.subheadline.weight(.semibold))
            if let id {
                PhotoView(id: id, vault: vault, pixels: 510) {
                    Color.secondary.opacity(0.12).overlay { Image(systemName: "photo") }
                }
                .frame(height: 105)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .accessibilityLabel("背景预览")
            }
            HStack {
                MediaPicker(title: id == nil ? "选择背景" : "更换背景", vault: vault, purpose: .background, draft: draft) { id = $0 }
                if id != nil {
                    Spacer()
                    Button("移除", role: .destructive) { id = nil }.buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 10)
    }
}

private struct MediaPicker: View {
    let title: String
    let vault: ImageVault
    let purpose: ImageVault.Purpose
    let draft: DraftPhotos
    let accept: (String) -> Void
    @State private var selection: PhotosPickerItem?
    @State private var isLoading = false

    var body: some View {
        PhotosPicker(selection: $selection, matching: .images, preferredItemEncoding: .current) {
            Label(title, systemImage: "photo.on.rectangle")
        }
        .buttonStyle(.borderless)
        .disabled(isLoading)
        .overlay(alignment: .trailing) {
            if isLoading { ProgressView().controlSize(.small).offset(x: 24) }
        }
        .task(id: selection) {
            guard let selection else { return }
            let transfer = draft.start()
            isLoading = true
            defer {
                draft.end(transfer)
                isLoading = false
                self.selection = nil
            }
            do {
                guard let imported = try await selection.loadTransferable(type: ImportedPhoto.self) else {
                    throw PhotoError.unreadable
                }
                defer { try? FileManager.default.removeItem(at: imported.url) }
                let id = try await vault.importImage(from: imported.url, purpose: purpose)
                if Task.isCancelled {
                    await vault.remove([id])
                } else {
                    draft.add(id)
                    accept(id)
                }
            } catch is CancellationError {
                // Closing the picker or editor cancels the draft import.
            } catch {
                if !Task.isCancelled { draft.issue = error.localizedDescription }
            }
        }
    }
}
