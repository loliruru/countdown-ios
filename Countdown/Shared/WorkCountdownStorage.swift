import Foundation

struct WorkCountdownStorage {
    static let widgetKind = "com.countdownstudio.countdown.work.automatic"
    static let legacyWidgetKind = "com.countdownstudio.countdown.work"
    static let settingsURL = URL(string: "countdownstudio://work-settings")!
    static var buildNumber: String? { Bundle.main.infoDictionary?["CFBundleVersion"] as? String }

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

    func save(_ settings: WorkScheduleSettings) throws {
        guard let file else { throw StorageError.locationUnavailable }
        guard settings.validationIssue == nil else { throw StorageError.invalidSchedule }
        let bytes = try JSONEncoder().encode(settings)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private var receiptFile: URL? {
        file?.deletingLastPathComponent().appendingPathComponent("widget-timeline-receipt.json")
    }

    func readWidgetTimelineReceipt() -> WorkWidgetTimelineReceipt? {
        guard let receiptFile, let bytes = try? Data(contentsOf: receiptFile) else { return nil }
        return try? JSONDecoder().decode(WorkWidgetTimelineReceipt.self, from: bytes)
    }

    func recordWidgetTimeline(_ receipt: WorkWidgetTimelineReceipt) throws {
        guard let receiptFile else { throw StorageError.locationUnavailable }
        let bytes = try JSONEncoder().encode(receipt)
        try bytes.write(to: receiptFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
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

    func synchronize(settings: WorkScheduleSettings? = nil) -> SharingResult {
        do {
            if let settings, (try? local.read()) != settings { try local.save(settings) }
            guard shared.file != nil else { return .unavailable }
            if let localSettings = try local.read() {
                guard (try? shared.read()) != localSettings else { return .unchanged }
                try shared.save(localSettings)
                return .published
            }
            if let legacySettings = try shared.read() {
                // Earlier versions saved their settings exclusively in the App Group.
                try local.save(legacySettings)
                return .unchanged
            }
            try shared.save(WorkScheduleSettings())
            return .published
        } catch {
            return .failed
        }
    }
}

struct WorkWidgetTimelineReceipt: Codable, Equatable {
    let settings: WorkScheduleSettings
    let generatedAt: Date
    let buildNumber: String
}

enum WorkWidgetScheduleIssue: Equatable {
    case noSharedContainer, notPublished, readFailed
}

enum WorkWidgetSchedule: Equatable {
    case available(WorkScheduleSettings)
    case unavailable(WorkWidgetScheduleIssue)

    static func resolve(shared: WorkCountdownStorage) -> Self {
        guard shared.file != nil else { return .unavailable(.noSharedContainer) }
        do {
            guard let settings = try shared.read() else { return .unavailable(.notPublished) }
            return .available(settings)
        } catch {
            return .unavailable(.readFailed)
        }
    }
}
