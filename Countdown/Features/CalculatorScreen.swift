import SwiftUI

struct CalculatorScreen: View {
    @Bindable var model: CalculatorViewModel
    let automaticColor: Bool
    let settings: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @SceneStorage("scroll.calculator") private var scrollID: String?
    @FocusState private var focused: PartField?

    private var palette: DesignPalette { DesignPalette(dark: scheme == .dark, tone: .calculator, automatic: automaticColor) }
    private var zone: TimeZone { TimeZone(identifier: model.input.zoneID) ?? model.engine.deviceZone }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 17) {
                    operationPicker.id("mode")
                    resultCard.id("result")
                    inputCard.id("input")
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
                .padding(.top, 9)
                .padding(.bottom, 24)
            }
            .scrollPosition(id: $scrollID, anchor: .top)
            .scrollDismissesKeyboard(.interactively)
            .background { CanvasBackground(palette: palette) }
            .environment(\.calendar, model.engine.calendar(in: zone))
            .environment(\.timeZone, zone)
            .navigationTitle("时间计算器")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SettingsButton(action: settings) }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focused = nil }
                }
            }
            .onChange(of: model.input.operation) { _, _ in focused = nil }
        }
        .tint(palette.accent)
    }

    private var operationPicker: some View {
        Group {
            if typeSize.isAccessibilitySize {
                picker.pickerStyle(.menu)
            } else {
                picker.pickerStyle(.segmented)
            }
        }
        .accessibilityIdentifier("calculator-mode")
    }

    private var picker: some View {
        Picker("计算方式", selection: $model.input.operation) {
            ForEach(CalculatorOperation.allCases, id: \.self) { operation in
                Text(TimeText.operation(operation)).tag(operation)
            }
        }
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.input.operation == .difference {
                dateFields("第一个时间", date: $model.input.first)
                Divider()
                dateFields("第二个时间", date: $model.input.second)
            } else {
                dateFields("基准时间", date: $model.input.base)
                Divider()
                Text("调整幅度").font(.headline).accessibilityAddTraits(.isHeader)
                componentFields
                Text("按年、月、日、小时、分钟、秒依次计算。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Divider()
            LabeledContent("计算时区", value: model.input.zoneID).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(17)
        .modifier(SurfaceCard(palette: palette, radius: 23))
    }

    private func dateFields(_ title: String, date: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            DatePicker("日期", selection: date, displayedComponents: .date)
            DatePicker("时间", selection: date, displayedComponents: .hourAndMinute)
        }
    }

    private var componentFields: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 125 : 83), spacing: 9)],
                  alignment: .leading, spacing: 9) {
            ForEach(PartField.allCases) { field in
                VStack(alignment: .leading, spacing: 6) {
                    Text(field.label)
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("0", text: Binding {
                        model.buffers[field] ?? String(model.input.parts[keyPath: field.path])
                    } set: {
                        model.update(field, raw: $0)
                    })
                    .keyboardType(.numberPad)
                    .focused($focused, equals: field)
                    .font(.body.monospacedDigit().weight(.medium))
                    .accessibilityLabel(field.label)
                    .accessibilityIdentifier("calculator-\(field.rawValue)")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(minHeight: 58, alignment: .leading)
                .background(palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var resultCard: some View {
        CoverSurface(palette: palette) {
            VStack(alignment: .leading, spacing: 11) {
                Label("计算结果", systemImage: "equal.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .accessibilityAddTraits(.isHeader)
                switch model.result {
                case .difference(let result):
                    Text(direction(result.direction))
                        .font(.title3.weight(.semibold))
                    resultRow("日历单位", TimeText.parts(result.calendar, style: .calendar))
                    resultRow("总自然日", TimeText.parts(result.totalDays, style: .totalDays))
                    resultRow("实际整小时", "\(result.totalHours) 小时")
                case .adjusted(let result):
                    Text(model.input.operation == .future ? "推算后的未来时间" : "推算后的过去时间")
                        .font(.subheadline)
                    Text(TimeText.date(result, zoneID: model.input.zoneID, seconds: true))
                        .font(.system(.title, design: .rounded, weight: .medium).monospacedDigit())
                        .contentTransition(reduceMotion ? .identity : .opacity)
                case .invalid(let issue):
                    Label(issue, systemImage: "exclamationmark.circle").font(.body)
                }
            }
        }
        .accessibilityIdentifier("calculator-result")
    }

    private func direction(_ value: DifferenceDirection) -> String {
        switch value {
        case .forward: "第二个时间更晚"
        case .backward: "第二个时间更早"
        case .zero: "两个时间相同"
        }
    }

    private func resultRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.79))
            Text(value).font(.subheadline.monospacedDigit().weight(.medium))
        }
        .accessibilityElement(children: .combine)
    }
}
