import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ImportedPhoto: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .image) { photo in
            SentTransferredFile(photo.url)
        } importing: { received in
            let suffix = received.file.pathExtension
            let name = UUID().uuidString + (suffix.isEmpty ? "" : ".\(suffix)")
            let local = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try FileManager.default.copyItem(at: received.file, to: local)
            return ImportedPhoto(url: local)
        }
    }
}

enum PhotoError: LocalizedError {
    case unreadable, writeFailed

    var errorDescription: String? {
        switch self {
        case .unreadable: "无法读取此照片。请检查它是否已下载，并重试。"
        case .writeFailed: "无法将照片保存在设备上。"
        }
    }
}

actor ImageVault {
    enum Purpose: Int, Sendable { case icon = 320, background = 2_048 }

    private let directory: URL
    private let thumbnails = NSCache<NSString, NSData>()

    init(directory: URL) {
        self.directory = directory
        thumbnails.totalCostLimit = 18 * 1_024 * 1_024
    }

    func importImage(from source: URL, purpose: Purpose) throws -> String {
        try Task.checkCancellation()
        let data = try Self.normalizedImage(from: source, pixels: purpose.rawValue, preserveAlpha: purpose == .icon)
        try Task.checkCancellation()
        let id = UUID().uuidString
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: assetURL(id), options: .atomic)
        } catch {
            throw PhotoError.writeFailed
        }
        return id
    }

    func imageData(id: String, pixels: Int) -> Data? {
        guard UUID(uuidString: id) != nil else { return nil }
        let key = "\(id)-\(pixels)" as NSString
        if let thumbnail = thumbnails.object(forKey: key) { return thumbnail as Data }
        guard let data = try? Self.normalizedImage(from: assetURL(id), pixels: pixels) else { return nil }
        thumbnails.setObject(data as NSData, forKey: key, cost: max(data.count, pixels * pixels * 2))
        return data
    }

    func remove(_ ids: Set<String>) {
        for id in ids where UUID(uuidString: id) != nil {
            try? FileManager.default.removeItem(at: assetURL(id))
        }
        if !ids.isEmpty { thumbnails.removeAllObjects() }
    }

    func pruneUnreferenced(keeping references: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let ids = files.filter { $0.pathExtension == "media" }.map { $0.deletingPathExtension().lastPathComponent }
        remove(Set(ids).subtracting(references))
    }

    private func assetURL(_ id: String) -> URL {
        directory.appendingPathComponent(id).appendingPathExtension("media")
    }

    private static func normalizedImage(from url: URL, pixels: Int, preserveAlpha: Bool = true) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: pixels
              ] as CFDictionary) else { throw PhotoError.unreadable }
        let output = NSMutableData()
        let hasAlpha = [.first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly].contains(image.alphaInfo)
        let format: UTType = preserveAlpha && hasAlpha ? .png : .jpeg
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, format.identifier as CFString, 1, nil) else {
            throw PhotoError.writeFailed
        }
        let options = format == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary : nil
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { throw PhotoError.writeFailed }
        return output as Data
    }
}
