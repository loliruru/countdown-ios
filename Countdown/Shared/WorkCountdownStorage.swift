import Foundation

struct WorkCountdownStorage {
    static let appGroup = "group.com.countdownstudio.countdown"
    static let widgetKind = "com.countdownstudio.countdown.work"
    static let settingsURL = URL(string: "countdownstudio://work-settings")!

    let file: URL?

    init(file: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
        .appendingPathComponent("work-schedule.json")) {
        self.file = file
    }

    func load() throws -> WorkScheduleSettings {
        guard let file else { throw StorageError.groupUnavailable }
        let bytes: Data
        do {
            bytes = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return WorkScheduleSettings()
        }
        let settings = try JSONDecoder().decode(WorkScheduleSettings.self, from: bytes)
        guard settings.validationIssue == nil else { throw StorageError.invalidSchedule }
        return settings
    }

    func save(_ settings: WorkScheduleSettings) throws {
        guard let file else { throw StorageError.groupUnavailable }
        guard settings.validationIssue == nil else { throw StorageError.invalidSchedule }
        let bytes = try JSONEncoder().encode(settings)
        try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private enum StorageError: LocalizedError {
        case groupUnavailable, invalidSchedule

        var errorDescription: String? {
            switch self {
            case .groupUnavailable: "无法访问上班倒计时的共享存储。请检查 App 与小组件的 App Group 配置。"
            case .invalidSchedule: "工作时间设置无效。"
            }
        }
    }
}
