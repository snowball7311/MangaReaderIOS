import Core
import Foundation

public struct ImportedFileResult: Sendable, Equatable {
    public let volume: Volume
    public let series: Series
    public let isDuplicate: Bool
    public let isLinkedToExisting: Bool
    public let possibleMatchMessage: String?
    public let createdCollectionName: String?

    public init(
        volume: Volume,
        series: Series,
        isDuplicate: Bool,
        isLinkedToExisting: Bool = false,
        possibleMatchMessage: String? = nil,
        createdCollectionName: String? = nil
    ) {
        self.volume = volume
        self.series = series
        self.isDuplicate = isDuplicate
        self.isLinkedToExisting = isLinkedToExisting
        self.possibleMatchMessage = possibleMatchMessage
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

    public var dropFolderURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? storageRootURL
        return docs.appendingPathComponent("Importar", isDirectory: true)
    }

    public func ensureDropFolderExists() {
        try? FileManager.default.createDirectory(at: dropFolderURL, withIntermediateDirectories: true)
    }

    /// Scans `Documents/Importar/` (visible in iOS Files app under En mi iPhone > MangaReader > Importar).
    /// Imports or links any `.cbz`, `.cbr`, `.pdf` dropped there, copies successfully imported/linked
    /// files into the managed library directory, and removes the processed copy from `Importar/`.
    public func scanDropFolder(defaultDirection: ReadingDirection = .rtl) async -> ImportBatchReport {
        ensureDropFolderExists()
        let files = collectFiles(in: dropFolderURL, recursive: true)
        guard !files.isEmpty else {
            return ImportBatchReport(results: [], errors: [])
        }

        let report = await importURLs(
            files,
            targetCollectionId: nil,
            defaultDirection: defaultDirection,
            includeSubfolders: true
        )

        for result in report.results {
            guard !result.isDuplicate, result.possibleMatchMessage == nil else { continue }
            guard let sourcePath = result.volume.localPath else { continue }
            let sourceURL = URL(fileURLWithPath: sourcePath)
            guard sourceURL.path.hasPrefix(dropFolderURL.path) else { continue }

            do {
                _ = try await copyToManagedLibrary(volume: result.volume)
                try? FileManager.default.removeItem(at: sourceURL)
            } catch {
                await LocalErrorLogger.shared.log("No se pudo mover desde Importar: \(error.localizedDescription)", context: "ImportService.scanDropFolder")
            }
        }

        return report
    }

    private func importSingleFile(
        _ fileURL: URL,
        seriesTitleHint: String,
        collectionId: UUID?,
        defaultDirection: ReadingDirection,
        createdCollectionName: String?
    ) async throws -> ImportedFileResult {
        // Nivel 2a: SHA-256 binario exacto.
        let fileHash = try FileHasher.sha256Hex(fileURL: fileURL).lowercased()
        let existingByHash = try await volumeRepo.fetchByFileHash(fileHash)
        if let match = existingByHash.first {
            if isLocallyAvailable(match) {
                let series = try await seriesRepo.fetchById(match.seriesId)
                    ?? Series(id: match.seriesId, title: seriesTitleHint, collectionId: collectionId, defaultDirection: defaultDirection)
                return ImportedFileResult(volume: match, series: series, isDuplicate: true, createdCollectionName: createdCollectionName)
            }

            return try await linkToExistingVolume(
                match,
                fileURL: fileURL,
                fileHash: fileHash,
                precomputedFingerprint: nil,
                seriesTitleHint: seriesTitleHint,
                collectionId: collectionId,
                defaultDirection: defaultDirection,
                createdCollectionName: createdCollectionName
            )
        }

        let reader = try DocumentReaderFactory.makeReader(for: fileURL)
        let pageCount = try await reader.pageCount

        // Nivel 2b y Nivel 3: hash de contenido normalizado + dHash perceptual (CBZ/CBR).
        let fingerprint = await ContentFingerprint.compute(from: reader)

        if let fingerprint, !fingerprint.contentHash.isEmpty {
            let existingByContent = try await volumeRepo.fetchByContentHash(fingerprint.contentHash)
            if let match = existingByContent.first {
                if isLocallyAvailable(match) {
                    let series = try await seriesRepo.fetchById(match.seriesId)
                        ?? Series(id: match.seriesId, title: seriesTitleHint, collectionId: collectionId, defaultDirection: defaultDirection)
                    return ImportedFileResult(volume: match, series: series, isDuplicate: true, createdCollectionName: createdCollectionName)
                }

                return try await linkToExistingVolume(
                    match,
                    fileURL: fileURL,
                    fileHash: fileHash,
                    precomputedFingerprint: fingerprint,
                    seriesTitleHint: seriesTitleHint,
                    collectionId: collectionId,
                    defaultDirection: defaultDirection,
                    createdCollectionName: createdCollectionName
                )
            }
        }

        // Nivel 3: detección perceptual (no fusiona automáticamente; avisa para revisión).
        if let fingerprint, !fingerprint.perceptualHashes.isEmpty {
            let allVolumes = try await volumeRepo.fetchAll(includeDeleted: false)
            for candidate in allVolumes {
                guard candidate.pageCount == fingerprint.pageCount,
                      let candidateJson = candidate.perceptualHashesJson,
                      !candidateJson.isEmpty
                else { continue }

                let candidateHashes = ContentFingerprint.parseHashList(from: candidateJson)
                let similarity = ContentFingerprint.computeSimilarityRatio(fingerprint.perceptualHashes, candidateHashes)
                if similarity >= ContentFingerprint.minMatchRatioForPossibleMatch {
                    let pct = Int((similarity * 100).rounded())
                    let series = try await seriesRepo.fetchById(candidate.seriesId)
                        ?? Series(id: candidate.seriesId, title: seriesTitleHint, collectionId: collectionId, defaultDirection: defaultDirection)
                    return ImportedFileResult(
                        volume: candidate,
                        series: series,
                        isDuplicate: false,
                        isLinkedToExisting: false,
                        possibleMatchMessage: "Posible coincidencia visual (\(pct) %) con «\(candidate.title)». Verificá si es la misma edición antes de fusionar.",
                        createdCollectionName: createdCollectionName
                    )
                }
            }
        }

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
            fileHash: fileHash,
            contentHash: fingerprint?.contentHash ?? "",
            pageHashesJson: fingerprint?.pageHashesJson,
            perceptualHashesJson: fingerprint?.perceptualHashesJson,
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
            isLinkedToExisting: false,
            createdCollectionName: createdCollectionName
        )
    }

    private func isLocallyAvailable(_ volume: Volume) -> Bool {
        guard !volume.isMissing else { return false }
        guard let url = resolveFileURL(for: volume), !url.path.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    private func linkToExistingVolume(
        _ existing: Volume,
        fileURL: URL,
        fileHash: String,
        precomputedFingerprint: ContentFingerprintResult?,
        seriesTitleHint: String,
        collectionId: UUID?,
        defaultDirection: ReadingDirection,
        createdCollectionName: String?
    ) async throws -> ImportedFileResult {
        let reader = try DocumentReaderFactory.makeReader(for: fileURL)
        let pageCount = (try? await reader.pageCount) ?? existing.pageCount
        let bookmark = try? fileURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)

        let fingerprint: ContentFingerprintResult?
        if let precomputedFingerprint {
            fingerprint = precomputedFingerprint
        } else if existing.contentHash.isEmpty {
            fingerprint = await ContentFingerprint.compute(from: reader)
        } else {
            fingerprint = nil
        }

        let needsCover = existing.coverPath.map { !FileManager.default.fileExists(atPath: $0) } ?? true
        let needsThumb = existing.thumbnailPath.map { !FileManager.default.fileExists(atPath: $0) } ?? true
        let extractedCovers = (needsCover || needsThumb)
            ? (try? await CoverExtractor.extractAndSave(
                from: reader,
                volumeId: existing.id,
                coversDirectory: coversDirectory,
                thumbnailsDirectory: thumbnailsDirectory,
                jpegQuality: jpegQuality
            ))
            : nil

        try await volumeRepo.attachLocalFile(
            id: existing.id,
            localPath: fileURL.path,
            localBookmarkData: bookmark,
            fileHash: fileHash,
            contentHash: fingerprint?.contentHash ?? existing.contentHash,
            pageHashesJson: fingerprint?.pageHashesJson,
            perceptualHashesJson: fingerprint?.perceptualHashesJson,
            format: reader.format,
            pageCount: pageCount,
            coverPath: needsCover ? extractedCovers?.coverPath : existing.coverPath,
            thumbnailPath: needsThumb ? extractedCovers?.thumbnailPath : existing.thumbnailPath,
            deviceId: "local-device"
        )

        let updated = (try? await volumeRepo.fetchById(existing.id)) ?? existing
        let series = try await seriesRepo.fetchById(updated.seriesId)
            ?? Series(id: updated.seriesId, title: seriesTitleHint, collectionId: collectionId, defaultDirection: defaultDirection)

        return ImportedFileResult(
            volume: updated,
            series: series,
            isDuplicate: false,
            isLinkedToExisting: true,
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
