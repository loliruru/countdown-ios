import Foundation

struct WorkCountdownStorage {
    static let widgetKind = "com.countdownstudio.countdown.work"
    static let settingsURL = URL(string: "countdownstudio://work-settings")!

    let file: URL?

    static var shared: Self {
        let group = Bundle.main.object(forInfoDictionaryKey: "CountdownAppGroup") as? String
        let container = group.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
        return Self(file: container?.appendingPathComponent("work-schedule.json"))
    }

    func read() throws -> WorkScheduleSettings? {
        guard let file else { throw StorageError.locationUnavailable }
        let bytes: Data
        do {
            bytes = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        let settings = try JSONDecoder().decode(WorkScheduleSettings.self, from: bytes)
        guard settings.validationIssue == nil else { throw StorageError.invalidSchedule }
        return settings
    }

    func load() throws -> WorkScheduleSettings {
        try read() ?? WorkScheduleSettings()
    }

    func save(_ settings: WorkScheduleSettings) throws {
        guard let file else { throw StorageError.locationUnavailable }
        guard settings.validationIssue == nil else { throw StorageError.invalidSchedule }
        let bytes = try JSONEncoder().encode(settings)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private enum StorageError: LocalizedError {
        case locationUnavailable, invalidSchedule

        var errorDescription: String? {
            switch self {
            case .locationUnavailable: "无法访问工作班表的存储位置。"
            case .invalidSchedule: "工作时间设置无效。"
            }
        }
    }
}

struct WorkCountdownPersistence {
    enum SharingResult: Equatable {
        case unchanged, published, unavailable, failed
    }

    let local: WorkCountdownStorage
    let shared: WorkCountdownStorage

    func load() -> WorkScheduleSettings {
        (try? local.read()) ?? (try? shared.read()) ?? WorkScheduleSettings()
    }

    func synchronize() -> SharingResult {
        guard shared.file != nil else { return .unavailable }
        do {
            if let localSettings = try local.read() {
                guard (try? shared.read()) != localSettings else { return .unchanged }
                try shared.save(localSettings)
                return .published
            }
            if let legacySettings = try shared.read() {
                // Earlier versions saved their settings exclusively in the App Group.
                try local.save(legacySettings)
            }
            return .unchanged
        } catch {
            return .failed
        }
    }
}
