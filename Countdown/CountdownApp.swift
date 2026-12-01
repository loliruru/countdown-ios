import Combine
import SwiftUI
import UIKit

@main
struct CountdownApp: App {
    @State private var root: AppServices?
    @State private var issue: String?
    @State private var appearance = PreferencesModel(defaults: LocalLaunch.defaults)
    @State private var showingSettings = false
    @State private var showingWorkSettings = false

    var body: some Scene {
        WindowGroup {
            Group {
                if let root {
                    RootTabs(services: root, preferences: appearance, showingSettings: $showingSettings,
                             showingWorkSettings: $showingWorkSettings)
                } else if let issue {
                    ContentUnavailableView {
                        Label("资料暂时无法打开", systemImage: "internaldrive")
                    } description: {
                        Text(issue)
                    } actions: {
                        Button("重试") { Task { await start() } }.buttonStyle(.borderedProminent)
                    }
                } else {
                    ProgressView("正在读取项目")
                }
            }
            .preferredColorScheme(colorScheme)
            .task { if root == nil { await start() } }
            .onOpenURL { url in
                guard url == WorkCountdownStorage.settingsURL else { return }
                showingWorkSettings = true
                showingSettings = true
            }
        }
    }

    private var colorScheme: ColorScheme? {
        switch appearance.appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private func start() async {
        issue = nil
        let id = LocalLaunch.id
        do {
            root = try await Task.detached(priority: .userInitiated) {
                try await AppServices.open(testID: id)
            }.value
        } catch {
            issue = error.localizedDescription
        }
    }
}

private enum LocalLaunch {
    static var id: String? {
        #if DEBUG
        ProcessInfo.processInfo.environment["COUNTDOWN_UI_TEST_ID"].flatMap(UUID.init(uuidString:))?.uuidString
        #else
        nil
        #endif
    }

    static var defaults: UserDefaults {
        id.flatMap { UserDefaults(suiteName: "CountdownTests-\($0)") } ?? .standard
    }
}

private enum MainTab: String {
    case countdown, countUp, lenses, calculator
}

private struct RootTabs: View {
    @SceneStorage("activeTab") private var selected = MainTab.countdown.rawValue
    @Environment(\.scenePhase) private var phase
    @State private var revision = 0
    @Binding var showingSettings: Bool
    @Binding var showingWorkSettings: Bool
    @State private var workCountdown: WorkCountdownModel
    @State private var countdown: EventViewModel
    @State private var countUp: EventViewModel
    @State private var lenses: LensViewModel
    @State private var calculator: CalculatorViewModel
    let preferences: PreferencesModel

    init(services: AppServices, preferences: PreferencesModel, showingSettings: Binding<Bool>,
         showingWorkSettings: Binding<Bool>) {
        self.preferences = preferences
        _showingSettings = showingSettings
        _showingWorkSettings = showingWorkSettings
        _workCountdown = State(initialValue: WorkCountdownModel(defaults: LocalLaunch.defaults, testID: LocalLaunch.id,
                                                                legacyWorkLens: services.legacyWorkLens))
        _countdown = State(initialValue: EventViewModel(kind: .countdown, services: services))
        _countUp = State(initialValue: EventViewModel(kind: .countUp, services: services))
        _lenses = State(initialValue: LensViewModel(services: services))
        _calculator = State(initialValue: CalculatorViewModel(engine: services.engine, defaults: LocalLaunch.defaults))
    }

    var body: some View {
        TabView(selection: $selected) {
            Tab("倒计时", systemImage: "hourglass", value: MainTab.countdown.rawValue) {
                EventScreen(model: countdown, active: active(.countdown), revision: revision,
                            automaticColor: preferences.automaticColor, settings: showSettings)
            }
            Tab("正数时", systemImage: "stopwatch", value: MainTab.countUp.rawValue) {
                EventScreen(model: countUp, active: active(.countUp), revision: revision,
                            automaticColor: preferences.automaticColor, settings: showSettings)
            }
            Tab("时间透镜", systemImage: "circle.lefthalf.filled", value: MainTab.lenses.rawValue) {
                LensScreen(model: lenses, workCountdown: workCountdown, active: active(.lenses), revision: revision,
                           automaticColor: preferences.automaticColor, settings: showSettings)
            }
            Tab("时间计算器", systemImage: "function", value: MainTab.calculator.rawValue) {
                CalculatorScreen(model: calculator, automaticColor: preferences.automaticColor, settings: showSettings)
            }
        }
        .tabBarMinimizeBehavior(.never)
        .sheet(isPresented: $showingSettings, onDismiss: { showingWorkSettings = false }) {
            SettingsScreen(model: preferences, workCountdown: workCountdown, showingWork: $showingWorkSettings)
        }
        .onChange(of: phase, initial: true) { _, next in
            workCountdown.setActive(next == .active)
            if next == .active { revision += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            revision += 1
            workCountdown.clockChanged()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            revision += 1
            workCountdown.clockChanged(onlyIfZoneChanged: true)
        }
    }

    private func active(_ tab: MainTab) -> Bool {
        phase == .active && selected == tab.rawValue && !showingSettings
    }

    private func showSettings() { showingSettings = true }
}

struct SettingsButton: View {
    let action: () -> Void

    var body: some View {
        Button("设置", systemImage: "gearshape", action: action)
            .accessibilityIdentifier("open-settings")
    }
}

private struct SettingsScreen: View {
    @Bindable var model: PreferencesModel
    let workCountdown: WorkCountdownModel
    @Binding var showingWork: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        showingWork = true
                    } label: {
                        HStack {
                            Label("上下班倒计时", systemImage: "briefcase")
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityIdentifier("open-work-countdown")
                }
                Section("外观模式") {
                    ForEach(AppearanceMode.allCases) { mode in
                        Button {
                            model.appearance = mode
                        } label: {
                            HStack {
                                Text(mode.label)
                                Spacer()
                                if mode == model.appearance {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(mode == model.appearance ? [.isSelected] : [])
                        .accessibilityIdentifier("appearance-\(mode.rawValue)")
                    }
                }
                Section {
                    Toggle("自动配色", isOn: $model.automaticColor)
                        .accessibilityIdentifier("appearance-auto-color")
                } footer: {
                    Text("根据当前功能与事件主题调整应用配色。")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .navigationDestination(isPresented: $showingWork) {
                WorkCountdownSettingsScreen(model: workCountdown, automaticColor: model.automaticColor)
            }
        }
    }
}
