import Core
import Foundation

/// Detects actual document format by reading magic bytes (never trusts the file extension alone).
public enum DocumentFormatDetector {
    public static func detect(headerBytes bytes: [UInt8]) -> DocumentFormat {
        guard bytes.count >= 4 else { return .unknown }

        // PDF: %PDF (25 50 44 46)
        if bytes[0] == 0x25, bytes[1] == 0x50, bytes[2] == 0x44, bytes[3] == 0x46 {
            return .pdf
        }

        // ZIP / CBZ: PK\x03\x04, PK\x05\x06 (empty), PK\x07\x08 (spanned)
        if bytes[0] == 0x50, bytes[1] == 0x4B {
            if (bytes[2] == 0x03 && bytes[3] == 0x04)
                || (bytes[2] == 0x05 && bytes[3] == 0x06)
                || (bytes[2] == 0x07 && bytes[3] == 0x08) {
                return .cbz
            }
        }

        // RAR4: Rar!\x1A\x07\x00 (7 bytes) | RAR5: Rar!\x1A\x07\x01\x00 (8 bytes)
        if bytes.count >= 7,
           bytes[0] == 0x52, bytes[1] == 0x61, bytes[2] == 0x72, bytes[3] == 0x21,
           bytes[4] == 0x1A, bytes[5] == 0x07 {
            if bytes[6] == 0x00 {
                return .cbr
            }
            if bytes.count >= 8, bytes[6] == 0x01, bytes[7] == 0x00 {
                return .cbr
            }
        }

        return .unknown
    }

    public static func detect(fileURL: URL) throws -> DocumentFormat {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 8) ?? Data()
        return detect(headerBytes: Array(data))
    }
}

public protocol ComicArchiveReader: Sendable {
    var format: DocumentFormat { get }
    var pageCount: Int { get async throws }
    func pageData(at index: Int) async throws -> Data
    func pageDimensions(at index: Int) async throws -> PageDescriptor
}
