import Core
import Foundation

public struct ImportedFileResult: Sendable, Equatable {
    public let volume: Volume
    public let series: Series
    public let isDuplicate: Bool
    public let createdCollectionName: String?

    public init(volume: Volume, series: Series, isDuplicate: Bool, createdCollectionName: String?) {
        self.volume = volume
        self.series = series
        self.isDuplicate = isDuplicate
        self.createdCollectionName = createdCollectionName
    }
}

public struct ImportBatchReport: Sendable {
    public let results: [ImportedFileResult]
    public let errors: [(fileName: String, message: String)]

    public init(results: [ImportedFileResult], errors: [(fileName: String, message: String)]) {
        self.results = results
        self.errors = errors
    }
}

public actor ImportService {
    private let volumeRepo: any VolumeRepository
    private let seriesRepo: any SeriesRepository
    private let collectionRepo: any CollectionRepository
    private let storageRootURL: URL
    private let jpegQuality: Double

    private let coversDirectory: URL
    private let thumbnailsDirectory: URL
    private let managedLibraryDirectory: URL

    private static let supportedExtensions: Set<String> = ["cbz", "cbr", "pdf"]

    public init(
        volumeRepo: any VolumeRepository,
        seriesRepo: any SeriesRepository,
        collectionRepo: any CollectionRepository,
        storageRootURL: URL,
        jpegQuality: Double = 0.82
    ) {
        self.volumeRepo = volumeRepo
        self.seriesRepo = seriesRepo
        self.collectionRepo = collectionRepo
        self.storageRootURL = storageRootURL
        self.jpegQuality = jpegQuality
        self.coversDirectory = storageRootURL.appendingPathComponent("Covers", isDirectory: true)
        self.thumbnailsDirectory = storageRootURL.appendingPathComponent("Thumbnails", isDirectory: true)
        self.managedLibraryDirectory = storageRootURL.appendingPathComponent("Library", isDirectory: true)
    }

    public func importURLs(
        _ urls: [URL],
        targetCollectionId: UUID?,
        defaultDirection: ReadingDirection = .rtl,
        includeSubfolders: Bool = true
    ) async -> ImportBatchReport {
        var results: [ImportedFileResult] = []
        var errors: [(fileName: String, message: String)] = []

        for url in urls {
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess { url.stopAccessingSecurityScopedResource() }
            }

            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                errors.append((url.lastPathComponent, "El archivo o carpeta no existe."))
                await LocalErrorLogger.shared.log("No existe: \(url.path)", context: "ImportService")
                continue
            }

            if isDirectory.boolValue {
                var effectiveCollectionId = targetCollectionId
                var createdCollectionName: String?

                if effectiveCollectionId == nil {
                    do {
                        let folderName = url.lastPathComponent
                        let existing = try await collectionRepo.fetchAll(includeDeleted: false)
                            .first { $0.name.caseInsensitiveCompare(folderName) == .orderedSame }
                        if let existing {
                            effectiveCollectionId = existing.id
                        } else {
                            let newCol = CollectionItem(name: folderName)
                            try await collectionRepo.upsert(newCol)
                            effectiveCollectionId = newCol.id
                            createdCollectionName = folderName
                        }
                    } catch {
                        errors.append((url.lastPathComponent, error.localizedDescription))
                        await LocalErrorLogger.shared.log(error.localizedDescription, context: "ImportService.folderCollection")
                    }
                }

                let discoveredFiles = collectFiles(in: url, recursive: includeSubfolders)
                let seriesTitle = url.lastPathComponent
                for fileURL in discoveredFiles {
                    do {
                        let imported = try await importSingleFile(
                            fileURL,
                            seriesTitleHint: seriesTitle,
                            collectionId: effectiveCollectionId,
                            defaultDirection: defaultDirection,
                            createdCollectionName: createdCollectionName
                        )
                        results.append(imported)
                        createdCollectionName = nil
                    } catch {
                        errors.append((fileURL.lastPathComponent, error.localizedDescription))
                        await LocalErrorLogger.shared.log(error.localizedDescription, context: "ImportService.file")
                    }
                }
            } else {
                do {
                    let imported = try await importSingleFile(
                        url,
                        seriesTitleHint: url.deletingPathExtension().lastPathComponent,
                        collectionId: targetCollectionId,
                        defaultDirection: defaultDirection,
                        createdCollectionName: nil
                    )
                    results.append(imported)
                } catch {
                    errors.append((url.lastPathComponent, error.localizedDescription))
                    await LocalErrorLogger.shared.log(error.localizedDescription, context: "ImportService.single")
                }
            }
        }

        return ImportBatchReport(results: results, errors: errors)
    }

    /// Explicitly copies a volume's file into `Application Support/MangaReader/Library/`
    /// without modifying, renaming, or deleting the user's original file.
    public func copyToManagedLibrary(volume: Volume) async throws -> Volume {
        guard let sourceURL = resolveFileURL(for: volume) else {
            throw DocumentError.fileNotAccessible(url: URL(fileURLWithPath: volume.localPath ?? volume.title))
        }
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer { if didAccess { sourceURL.stopAccessingSecurityScopedResource() } }

        try FileManager.default.createDirectory(at: managedLibraryDirectory, withIntermediateDirectories: true)
        let ext = sourceURL.pathExtension.isEmpty ? volume.format.rawValue.lowercased() : sourceURL.pathExtension
        let destinationURL = managedLibraryDirectory.appendingPathComponent("\(volume.id.uuidString.lowercased()).\(ext)")

        if !FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
        }

        var updated = volume
        updated.localPath = destinationURL.path
        updated.localBookmarkData = try? destinationURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        updated.isMissing = false
        updated.sync.updatedAtUtc = Date()
        updated.sync.syncVersion += 1
        try await volumeRepo.upsert(updated)
        return updated
    }

    public func relinkVolume(_ volume: Volume, newURL: URL) async throws -> Volume {
        let didAccess = newURL.startAccessingSecurityScopedResource()
        defer { if didAccess { newURL.stopAccessingSecurityScopedResource() } }

        let hash = try FileHasher.sha256Hex(fileURL: newURL)
        let format = try DocumentFormatDetector.detect(fileURL: newURL)
        let bookmark = try? newURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)

        var updated = volume
        updated.localPath = newURL.path
        updated.localBookmarkData = bookmark
        updated.fileHash = hash
        updated.format = format
        updated.isMissing = false
        updated.sync.updatedAtUtc = Date()
        updated.sync.syncVersion += 1
        try await volumeRepo.upsert(updated)
        return updated
    }

    public func resolveFileURL(for volume: Volume) -> URL? {
        if let bookmark = volume.localBookmarkData {
            var isStale = false
            if let resolved = try? URL(
                resolvingBookmarkData: bookmark,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                return resolved
            }
        }
        if let path = volume.localPath {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    private func importSingleFile(
        _ fileURL: URL,
        seriesTitleHint: String,
        collectionId: UUID?,
        defaultDirection: ReadingDirection,
        createdCollectionName: String?
    ) async throws -> ImportedFileResult {
        let hash = try FileHasher.sha256Hex(fileURL: fileURL)
        let existingMatches = try await volumeRepo.fetchByFileHash(hash)
        if let duplicate = existingMatches.first {
            let series = try await seriesRepo.fetchById(duplicate.seriesId)
                ?? Series(id: duplicate.seriesId, title: seriesTitleHint, collectionId: collectionId, defaultDirection: defaultDirection)
            return ImportedFileResult(volume: duplicate, series: series, isDuplicate: true, createdCollectionName: createdCollectionName)
        }

        let reader = try DocumentReaderFactory.makeReader(for: fileURL)
        let pageCount = try await reader.pageCount
        let parsed = VolumeOrderParser.parse(fileName: fileURL.lastPathComponent)
        let bookmark = try? fileURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)

        let existingSeries = try await seriesRepo.fetchAll(collectionId: collectionId, includeDeleted: false)
            .first { $0.title.caseInsensitiveCompare(seriesTitleHint) == .orderedSame }

        let series: Series
        if let existingSeries {
            series = existingSeries
        } else {
            let newSeries = Series(title: seriesTitleHint, collectionId: collectionId, defaultDirection: defaultDirection)
            try await seriesRepo.upsert(newSeries)
            series = newSeries
        }

        let volumeId = UUID()
        let covers = try? await CoverExtractor.extractAndSave(
            from: reader,
            volumeId: volumeId,
            coversDirectory: coversDirectory,
            thumbnailsDirectory: thumbnailsDirectory,
            jpegQuality: jpegQuality
        )

        let volume = Volume(
            id: volumeId,
            seriesId: series.id,
            title: fileURL.deletingPathExtension().lastPathComponent,
            displayOrder: parsed.displayOrder,
            volumeLabel: parsed.volumeLabel,
            localBookmarkData: bookmark,
            localPath: fileURL.path,
            fileHash: hash,
            format: reader.format,
            pageCount: pageCount,
            needsOrderReview: parsed.needsOrderReview,
            isMissing: false,
            coverPath: covers?.coverPath,
            thumbnailPath: covers?.thumbnailPath
        )
        try await volumeRepo.upsert(volume)

        return ImportedFileResult(
            volume: volume,
            series: series,
            isDuplicate: false,
            createdCollectionName: createdCollectionName
        )
    }

    private func collectFiles(in folderURL: URL, recursive: Bool) -> [URL] {
        let options: FileManager.DirectoryEnumerationOptions = recursive
            ? [.skipsHiddenFiles]
            : [.skipsHiddenFiles, .skipsSubdirectoryDescendants]

        guard let enumerator = FileManager.default.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: options
        ) else { return [] }

        var files: [URL] = []
        for case let candidate as URL in enumerator {
            let ext = candidate.pathExtension.lowercased()
            if Self.supportedExtensions.contains(ext) {
                files.append(candidate)
            }
        }
        return files.sorted { NaturalStringComparator.isOrderedBefore($0.lastPathComponent, $1.lastPathComponent) }
    }
}
