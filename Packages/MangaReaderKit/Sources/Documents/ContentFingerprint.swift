import Core
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

public struct ContentFingerprintResult: Sendable, Equatable {
    public let contentHash: String
    public let pageCount: Int
    public let pageHashes: [String]
    public let perceptualHashes: [String]

    public var pageHashesJson: String? {
        guard let data = try? JSONEncoder().encode(pageHashes) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public var perceptualHashesJson: String? {
        guard let data = try? JSONEncoder().encode(perceptualHashes) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Deterministic cross-platform fingerprint matching Windows `ContentFingerprint.cs`:
/// - Level 2: SHA-256 of each page in natural reading order -> `SHA256(h1|h2|...|hn)`
/// - Level 3: 64-bit dHash (9x8 grayscale) on up to 24 evenly spaced sample pages.
public enum ContentFingerprint {
    public static let maxPerceptualSamples = 24
    public static let maxHammingDistancePerPage = 10
    public static let minMatchRatioForPossibleMatch = 0.85

    public static func compute(from reader: any ComicArchiveReader) async -> ContentFingerprintResult? {
        guard reader.format == .cbz || reader.format == .cbr else { return nil }
        guard let pageCount = try? await reader.pageCount, pageCount > 0 else { return nil }

        let sampleIndices = selectSampleIndices(count: pageCount, maxSamples: maxPerceptualSamples)
        var pageHashes: [String] = []
        pageHashes.reserveCapacity(pageCount)
        var perceptualHashes: [String] = []
        perceptualHashes.reserveCapacity(sampleIndices.count)

        for i in 0..<pageCount {
            guard let data = try? await reader.pageData(at: i) else { return nil }
            pageHashes.append(sha256Hex(data))

            if sampleIndices.contains(i), let dhash = computeDHash64Hex(from: data) {
                perceptualHashes.append(dhash)
            }
        }

        let joined = pageHashes.joined(separator: "|")
        let contentHash = sha256Hex(Data(joined.utf8))
        return ContentFingerprintResult(
            contentHash: contentHash,
            pageCount: pageCount,
            pageHashes: pageHashes,
            perceptualHashes: perceptualHashes
        )
    }

    public static func computeDHash64Hex(from data: Data) -> String? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
        else { return nil }

        let width = 9
        let height = 8
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var hash: UInt64 = 0
        var bit = 0
        for y in 0..<8 {
            for x in 0..<8 {
                let leftIdx = (y * width + x) * 4
                let rightIdx = (y * width + (x + 1)) * 4
                let leftLum = 0.299 * Double(pixels[leftIdx]) + 0.587 * Double(pixels[leftIdx + 1]) + 0.114 * Double(pixels[leftIdx + 2])
                let rightLum = 0.299 * Double(pixels[rightIdx]) + 0.587 * Double(pixels[rightIdx + 1]) + 0.114 * Double(pixels[rightIdx + 2])
                if leftLum > rightLum {
                    hash |= (1 << bit)
                }
                bit += 1
            }
        }

        return String(format: "%016llx", hash)
    }

    public static func computeSimilarityRatio(_ a: [String], _ b: [String]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 0.0 }
        var matched = 0
        var compared = 0
        for i in 0..<a.count {
            guard let ha = UInt64(a[i], radix: 16), let hb = UInt64(b[i], radix: 16), ha != 0, hb != 0 else { continue }
            compared += 1
            if (ha ^ hb).nonzeroBitCount <= maxHammingDistancePerPage {
                matched += 1
            }
        }
        return compared == 0 ? 0.0 : Double(matched) / Double(compared)
    }

    public static func parseHashList(from json: String?) -> [String] {
        guard let json, let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return decoded
    }

    public static func selectSampleIndices(count: Int, maxSamples: Int) -> Set<Int> {
        var result: Set<Int> = []
        guard count > 0, maxSamples > 0 else { return result }
        if count <= maxSamples {
            return Set(0..<count)
        }
        for i in 0..<maxSamples {
            let idx = Int((Double(i) * Double(count - 1) / Double(maxSamples - 1)).rounded())
            result.insert(min(max(idx, 0), count - 1))
        }
        return result
    }

    private static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
