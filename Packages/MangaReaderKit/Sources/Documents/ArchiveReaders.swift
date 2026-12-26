import Core
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UnrarKit
import ZIPFoundation

// MARK: - Errors

public enum DocumentError: Error, LocalizedError, Sendable {
    case unsupportedFormat(fileName: String)
    case fileNotAccessible(url: URL)
    case archiveOpenFailed(url: URL, reason: String)
    case emptyArchive(fileName: String)
    case pageOutOfRange(index: Int, pageCount: Int)
    case pageExtractionFailed(index: Int, reason: String)
    case invalidImageData(index: Int)
    case pdfRenderFailed(index: Int)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let fileName):
            return "El formato del archivo «\(fileName)» no es compatible."
        case .fileNotAccessible(let url):
            return "No se pudo acceder al archivo «\(url.lastPathComponent)»."
        case .archiveOpenFailed(let url, let reason):
            return "No se pudo abrir «\(url.lastPathComponent)»: \(reason)"
        case .emptyArchive(let fileName):
            return "El archivo «\(fileName)» no contiene páginas de imagen válidas."
        case .pageOutOfRange(let index, let pageCount):
            return "Índice de página fuera de rango (\(index) de \(pageCount))."
        case .pageExtractionFailed(let index, let reason):
            return "No se pudo extraer la página \(index + 1): \(reason)"
        case .invalidImageData(let index):
            return "Los datos de imagen de la página \(index + 1) no son válidos."
        case .pdfRenderFailed(let index):
            return "No se pudo renderizar la página \(index + 1) del PDF."
        }
    }
}

// MARK: - Entry Filtering & Image Header Inspection

enum ComicEntryFilter {
    static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "bmp", "gif", "heic"
    ]

    static func isValidImagePath(_ rawPath: String) -> Bool {
        let normalized = rawPath.replacingOccurrences(of: "\\", with: "/")
        let components = normalized.split(separator: "/").map(String.init)
        guard let fileName = components.last, !fileName.isEmpty else { return false }

        if components.contains(where: { $0 == "__MACOSX" }) { return false }
        if fileName.hasPrefix("._") { return false }
        let lowerFileName = fileName.lowercased()
        if lowerFileName == "thumbs.db" || lowerFileName == ".ds_store" { return false }

        guard let dotIndex = fileName.lastIndex(of: ".") else { return false }
        let ext = fileName[fileName.index(after: dotIndex)...].lowercased()
        return supportedExtensions.contains(ext)
    }

    static func imageDimensions(from data: Data, index: Int) -> PageDescriptor {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options as CFDictionary) as? [CFString: Any]
        else {
            return PageDescriptor(index: index, width: 0, height: 0)
        }

        let pixelWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        let pixelHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1

        switch orientation {
        case 5, 6, 7, 8:
            return PageDescriptor(index: index, width: pixelHeight, height: pixelWidth)
        default:
            return PageDescriptor(index: index, width: pixelWidth, height: pixelHeight)
        }
    }
}

// MARK: - CBZ Reader (ZIPFoundation)

public actor CBZArchiveReader: ComicArchiveReader {
    nonisolated public let format: DocumentFormat = .cbz

    private let archive: Archive
    private let sortedEntryPaths: [String]
    private let entriesByPath: [String: Entry]

    public init(url: URL) throws {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw DocumentError.fileNotAccessible(url: url)
        }

        let openedArchive: Archive
        do {
            openedArchive = try Archive(url: url, accessMode: .read)
        } catch {
            throw DocumentError.archiveOpenFailed(url: url, reason: error.localizedDescription)
        }

        var candidateMap: [String: Entry] = [:]
        for entry in openedArchive {
            guard entry.type == .file, ComicEntryFilter.isValidImagePath(entry.path) else { continue }
            candidateMap[entry.path] = entry
        }

        let sortedPaths = NaturalStringComparator.sorted(Array(candidateMap.keys))
        guard !sortedPaths.isEmpty else {
            throw DocumentError.emptyArchive(fileName: url.lastPathComponent)
        }

        self.archive = openedArchive
        self.sortedEntryPaths = sortedPaths
        self.entriesByPath = candidateMap
    }

    public var pageCount: Int {
        get async throws { sortedEntryPaths.count }
    }

    public func pageData(at index: Int) async throws -> Data {
        guard index >= 0 && index < sortedEntryPaths.count else {
            throw DocumentError.pageOutOfRange(index: index, pageCount: sortedEntryPaths.count)
        }

        let path = sortedEntryPaths[index]
        guard let entry = entriesByPath[path] else {
            throw DocumentError.pageExtractionFailed(index: index, reason: "Entrada no encontrada: \(path)")
        }

        var output = Data()
        let estimatedSize = Int(entry.uncompressedSize)
        if estimatedSize > 0 { output.reserveCapacity(estimatedSize) }

        do {
            _ = try archive.extract(entry) { chunk in
                output.append(chunk)
            }
        } catch {
            throw DocumentError.pageExtractionFailed(index: index, reason: error.localizedDescription)
        }

        guard !output.isEmpty else {
            throw DocumentError.invalidImageData(index: index)
        }
        return output
    }

    public func pageDimensions(at index: Int) async throws -> PageDescriptor {
        let data = try await pageData(at: index)
        return ComicEntryFilter.imageDimensions(from: data, index: index)
    }
}

// MARK: - CBR Reader (UnrarKit)

public actor CBRArchiveReader: ComicArchiveReader {
    nonisolated public let format: DocumentFormat = .cbr

    private let archive: URKArchive
    private let sortedEntryPaths: [String]

    public init(url: URL) throws {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw DocumentError.fileNotAccessible(url: url)
        }

        let openedArchive: URKArchive
        do {
            openedArchive = try URKArchive(url: url)
        } catch {
            throw DocumentError.archiveOpenFailed(url: url, reason: error.localizedDescription)
        }

        let fileInfos: [URKFileInfo]
        do {
            fileInfos = try openedArchive.listFileInfo()
        } catch {
            throw DocumentError.archiveOpenFailed(url: url, reason: error.localizedDescription)
        }

        let validPaths = fileInfos.compactMap { info -> String? in
            guard !info.isDirectory else { return nil }
            return ComicEntryFilter.isValidImagePath(info.filename) ? info.filename : nil
        }

        let sortedPaths = NaturalStringComparator.sorted(validPaths)
        guard !sortedPaths.isEmpty else {
            throw DocumentError.emptyArchive(fileName: url.lastPathComponent)
        }

        self.archive = openedArchive
        self.sortedEntryPaths = sortedPaths
    }

    public var pageCount: Int {
        get async throws { sortedEntryPaths.count }
    }

    public func pageData(at index: Int) async throws -> Data {
        guard index >= 0 && index < sortedEntryPaths.count else {
            throw DocumentError.pageOutOfRange(index: index, pageCount: sortedEntryPaths.count)
        }

        let path = sortedEntryPaths[index]
        let extractedData: Data
        do {
            extractedData = try archive.extractData(fromFile: path, progress: nil)
        } catch {
            throw DocumentError.pageExtractionFailed(index: index, reason: error.localizedDescription)
        }

        guard !extractedData.isEmpty else {
            throw DocumentError.invalidImageData(index: index)
        }
        return extractedData
    }

    public func pageDimensions(at index: Int) async throws -> PageDescriptor {
        let data = try await pageData(at: index)
        return ComicEntryFilter.imageDimensions(from: data, index: index)
    }
}

// MARK: - PDF Reader (PDFKit)

public actor PDFDocumentReader: ComicArchiveReader {
    nonisolated public let format: DocumentFormat = .pdf

    private let document: PDFDocument
    private let cachedPageCount: Int
    private let maxRenderDimension: CGFloat
    private let jpegQuality: Double

    public init(
        url: URL,
        maxRenderDimension: CGFloat = 2048,
        jpegQuality: Double = 0.88
    ) throws {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw DocumentError.fileNotAccessible(url: url)
        }

        guard let pdf = PDFDocument(url: url) else {
            throw DocumentError.archiveOpenFailed(url: url, reason: "PDF inválido o dañado.")
        }

        guard pdf.pageCount > 0 else {
            throw DocumentError.emptyArchive(fileName: url.lastPathComponent)
        }

        self.document = pdf
        self.cachedPageCount = pdf.pageCount
        self.maxRenderDimension = max(512, maxRenderDimension)
        self.jpegQuality = min(max(jpegQuality, 0.1), 1.0)
    }

    public var pageCount: Int {
        get async throws { cachedPageCount }
    }

    public func pageDimensions(at index: Int) async throws -> PageDescriptor {
        guard index >= 0 && index < cachedPageCount else {
            throw DocumentError.pageOutOfRange(index: index, pageCount: cachedPageCount)
        }
        guard let page = document.page(at: index) else {
            throw DocumentError.pageExtractionFailed(index: index, reason: "Página PDF no disponible.")
        }

        let bounds = page.bounds(for: .cropBox)
        let rotation = ((page.rotation % 360) + 360) % 360
        if rotation == 90 || rotation == 270 {
            return PageDescriptor(index: index, width: Double(bounds.height), height: Double(bounds.width))
        }
        return PageDescriptor(index: index, width: Double(bounds.width), height: Double(bounds.height))
    }

    public func pageData(at index: Int) async throws -> Data {
        guard index >= 0 && index < cachedPageCount else {
            throw DocumentError.pageOutOfRange(index: index, pageCount: cachedPageCount)
        }
        guard let page = document.page(at: index) else {
            throw DocumentError.pageExtractionFailed(index: index, reason: "Página PDF no disponible.")
        }

        let bounds = page.bounds(for: .cropBox)
        guard bounds.width > 0 && bounds.height > 0 else {
            throw DocumentError.pdfRenderFailed(index: index)
        }

        let rotation = ((page.rotation % 360) + 360) % 360
        let orientedSize: CGSize = (rotation == 90 || rotation == 270)
            ? CGSize(width: bounds.height, height: bounds.width)
            : CGSize(width: bounds.width, height: bounds.height)

        let longestEdge = max(orientedSize.width, orientedSize.height)
        let scale = min(2.0, maxRenderDimension / max(1.0, longestEdge))
        let targetWidth = max(1, Int((orientedSize.width * scale).rounded()))
        let targetHeight = max(1, Int((orientedSize.height * scale).rounded()))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            throw DocumentError.pdfRenderFailed(index: index)
        }

        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
        page.draw(with: .cropBox, to: context)
        context.restoreGState()

        guard let cgImage = context.makeImage() else {
            throw DocumentError.pdfRenderFailed(index: index)
        }

        let outputData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(outputData, "public.jpeg" as CFString, 1, nil) else {
            throw DocumentError.pdfRenderFailed(index: index)
        }
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw DocumentError.pdfRenderFailed(index: index)
        }
        return outputData as Data
    }
}

// MARK: - Factory

public enum DocumentReaderFactory {
    public static func makeReader(for url: URL) throws -> any ComicArchiveReader {
        let format = try DocumentFormatDetector.detect(fileURL: url)
        switch format {
        case .cbz:
            return try CBZArchiveReader(url: url)
        case .cbr:
            return try CBRArchiveReader(url: url)
        case .pdf:
            return try PDFDocumentReader(url: url)
        case .unknown:
            throw DocumentError.unsupportedFormat(fileName: url.lastPathComponent)
        }
    }
}
