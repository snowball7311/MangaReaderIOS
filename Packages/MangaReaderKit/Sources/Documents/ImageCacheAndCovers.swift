import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UIKit

// MARK: - LRU Image Cache (160 MB default)

public actor ImageCacheActor {
    private final class Node {
        let key: String
        var data: Data
        var prev: Node?
        var next: Node?

        init(key: String, data: Data) {
            self.key = key
            self.data = data
        }
    }

    private let maxBytes: Int
    private var currentBytes: Int = 0
    private var storage: [String: Node] = [:]
    private var head: Node?
    private var tail: Node?

    public init(maxBytes: Int = 160 * 1024 * 1024) {
        self.maxBytes = max(1, maxBytes)
    }

    public func imageData(for key: String) -> Data? {
        guard let node = storage[key] else { return nil }
        moveToHead(node)
        return node.data
    }

    public func insert(_ data: Data, for key: String) {
        let entrySize = data.count
        if entrySize > maxBytes { return }

        if let existing = storage[key] {
            currentBytes -= existing.data.count
            existing.data = data
            currentBytes += entrySize
            moveToHead(existing)
        } else {
            let newNode = Node(key: key, data: data)
            storage[key] = newNode
            addToHead(newNode)
            currentBytes += entrySize
        }
        evictIfNeeded()
    }

    public func clear() {
        storage.removeAll(keepingCapacity: false)
        head = nil
        tail = nil
        currentBytes = 0
    }

    private func addToHead(_ node: Node) {
        node.prev = nil
        node.next = head
        head?.prev = node
        head = node
        if tail == nil { tail = node }
    }

    private func removeNode(_ node: Node) {
        if let prev = node.prev { prev.next = node.next } else { head = node.next }
        if let next = node.next { next.prev = node.prev } else { tail = node.prev }
        node.prev = nil
        node.next = nil
    }

    private func moveToHead(_ node: Node) {
        guard head !== node else { return }
        removeNode(node)
        addToHead(node)
    }

    private func evictIfNeeded() {
        while currentBytes > maxBytes, let oldest = tail {
            currentBytes -= oldest.data.count
            storage.removeValue(forKey: oldest.key)
            removeNode(oldest)
        }
    }
}

// MARK: - Cover & Thumbnail Extractor (JPEG)

public enum CoverExtractor {
    public static let coverSize = CGSize(width: 600, height: 900)
    public static let thumbnailSize = CGSize(width: 240, height: 360)

    public static func extractAndSave(
        from reader: any ComicArchiveReader,
        volumeId: UUID,
        coversDirectory: URL,
        thumbnailsDirectory: URL,
        jpegQuality: Double = 0.82
    ) async throws -> (coverPath: String, thumbnailPath: String) {
        let count = try await reader.pageCount
        guard count > 0 else {
            throw DocumentError.emptyArchive(fileName: volumeId.uuidString.lowercased())
        }

        let firstPageData = try await reader.pageData(at: 0)
        guard let sourceImage = decodeOrientedCGImage(from: firstPageData) else {
            throw DocumentError.invalidImageData(index: 0)
        }

        let quality = min(max(jpegQuality, 0.1), 1.0)
        let fm = FileManager.default
        try fm.createDirectory(at: coversDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: thumbnailsDirectory, withIntermediateDirectories: true)

        let fileName = "\(volumeId.uuidString.lowercased()).jpg"
        let coverURL = coversDirectory.appendingPathComponent(fileName, isDirectory: false)
        let thumbURL = thumbnailsDirectory.appendingPathComponent(fileName, isDirectory: false)

        guard let coverJPEG = renderAspectFillJPEG(source: sourceImage, targetSize: coverSize, jpegQuality: quality),
              let thumbJPEG = renderAspectFillJPEG(source: sourceImage, targetSize: thumbnailSize, jpegQuality: quality)
        else {
            throw DocumentError.invalidImageData(index: 0)
        }

        try coverJPEG.write(to: coverURL, options: [.atomic])
        try thumbJPEG.write(to: thumbURL, options: [.atomic])

        return (coverPath: coverURL.path, thumbnailPath: thumbURL.path)
    }

    private static func decodeOrientedCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func renderAspectFillJPEG(
        source: CGImage,
        targetSize: CGSize,
        jpegQuality: Double
    ) -> Data? {
        let width = Int(targetSize.width.rounded())
        let height = Int(targetSize.height.rounded())
        guard width > 0, height > 0 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        context.interpolationQuality = .high
        context.setFillColor(UIColor.systemBackground.cgColor)
        context.fill(CGRect(origin: .zero, size: targetSize))

        let sw = CGFloat(source.width)
        let sh = CGFloat(source.height)
        guard sw > 0, sh > 0 else { return nil }

        let scale = max(targetSize.width / sw, targetSize.height / sh)
        let drawSize = CGSize(width: sw * scale, height: sh * scale)
        let origin = CGPoint(x: (targetSize.width - drawSize.width) * 0.5, y: (targetSize.height - drawSize.height) * 0.5)
        context.draw(source, in: CGRect(origin: origin, size: drawSize))

        guard let resized = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, resized, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return output as Data
    }
}

// MARK: - Streaming SHA-256 Hasher

public enum FileHasher {
    private static let chunkSize = 1024 * 1024 // 1 MB

    public static func sha256Hex(fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk: Data? = try autoreleasepool {
                try handle.read(upToCount: chunkSize)
            }
            guard let data = chunk, !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Local Error Logger

public actor LocalErrorLogger {
    public static let shared = LocalErrorLogger()

    private let logFileURL: URL
    private let formatter: ISO8601DateFormatter

    private init() {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory

        self.logFileURL = appSupport
            .appendingPathComponent("MangaReader", isDirectory: true)
            .appendingPathComponent("logs", isDirectory: true)
            .appendingPathComponent("error.log", isDirectory: false)

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        iso.timeZone = TimeZone(secondsFromGMT: 0)
        self.formatter = iso
    }

    public func log(_ message: String, context: String = "General") {
        let timestamp = formatter.string(from: Date())
        let line = "[\(timestamp)] [\(context)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        let fm = FileManager.default
        let dir = logFileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        if fm.fileExists(atPath: logFileURL.path),
           let handle = try? FileHandle(forWritingTo: logFileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: logFileURL, options: [.atomic])
        }
    }
}
