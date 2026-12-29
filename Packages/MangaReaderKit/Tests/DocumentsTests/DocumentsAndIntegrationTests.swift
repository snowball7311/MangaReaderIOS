import Core
import Data
import Documents
import Foundation
import Testing

@Suite("Documents & Magic Bytes")
struct DocumentsPhase4Tests {
    @Test("Detecta formato real por magic bytes sin confiar en la extensión")
    func detectsMagicBytes() {
        #expect(DocumentFormatDetector.detect(headerBytes: [0x25, 0x50, 0x44, 0x46, 0x2D]) == .pdf)
        #expect(DocumentFormatDetector.detect(headerBytes: [0x50, 0x4B, 0x03, 0x04, 0x00]) == .cbz)
        #expect(DocumentFormatDetector.detect(headerBytes: [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00]) == .cbr)
        #expect(DocumentFormatDetector.detect(headerBytes: [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00]) == .cbr)
        #expect(DocumentFormatDetector.detect(headerBytes: [0x00, 0x01, 0x02, 0x03]) == .unknown)
    }

    @Test("ImageCacheActor respeta límite LRU y permite limpiar memoria")
    func lruCacheEvictsOldest() async {
        let cache = ImageCacheActor(maxBytes: 10)
        await cache.insert(Data(repeating: 1, count: 6), for: "a")
        await cache.insert(Data(repeating: 2, count: 6), for: "b")

        #expect(await cache.imageData(for: "a") == nil)
        #expect(await cache.imageData(for: "b") != nil)

        await cache.clear()
        #expect(await cache.imageData(for: "b") == nil)
    }

    @Test("FileHasher calcula SHA-256 idéntico para el mismo contenido aunque cambie el nombre")
    func sha256MatchesAcrossRenames() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mr-hash-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let payload = Data("MangaReader SHA-256 test payload".utf8)
        let f1 = dir.appendingPathComponent("Tomo 1.cbz")
        let f2 = dir.appendingPathComponent("Copia Renombrada.cbr")
        try payload.write(to: f1)
        try payload.write(to: f2)

        #expect(try FileHasher.sha256Hex(fileURL: f1) == FileHasher.sha256Hex(fileURL: f2))
    }

    @Test("ContentFingerprint ignora dHash cero para evitar falsos positivos de páginas sólidas")
    func ignoresZeroDHash() {
        let a = ["0000000000000000", "0000000000000000"]
        let b = ["0000000000000000", "0000000000000000"]
        #expect(ContentFingerprint.computeSimilarityRatio(a, b) == 0.0)
    }
}

@Suite("Profiles Isolation & Safe Legacy Migration")
struct ProfilesPhase4Tests {
    @Test("Aísla físicamente las bases SQLite de Invitado y Google sin mezclar datos")
    func isolatesGuestAndGoogleProfiles() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mr-profiles-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let manager = try ProfileDatabaseManager(rootDirectoryURL: root)
        let (_, guestDB) = try await manager.switchToGuestProfile()
        let guestColRepo = GRDBCollectionRepository(dbWriter: guestDB)
        try await guestColRepo.upsert(CollectionItem(name: "Solo Invitado"))

        let (_, googleDB) = try await manager.switchToGoogleProfile(
            externalSubjectId: "google-sub-123",
            displayName: "Usuario Test",
            email: "test@example.com"
        )
        let googleColRepo = GRDBCollectionRepository(dbWriter: googleDB)
        let googleCollections = try await googleColRepo.fetchAll(includeDeleted: false)
        #expect(googleCollections.isEmpty)

        try await googleColRepo.upsert(CollectionItem(name: "Solo Google"))

        let (_, guestAgainDB) = try await manager.switchToGuestProfile()
        let guestNames = try await GRDBCollectionRepository(dbWriter: guestAgainDB)
            .fetchAll(includeDeleted: false)
            .map(\.name)
        #expect(guestNames == ["Solo Invitado"])
    }

    @Test("Migración heredada verifica integrity_check y deja intacto el archivo original")
    func legacyMigrationPreservesOriginal() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mr-legacy-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let legacyURL = root.appendingPathComponent("legacy.db")
        let legacyPool = try DatabaseConfigurationFactory.openDatabasePool(at: legacyURL)
        try MangaMigrations.profileDatabaseMigrator().migrate(legacyPool)
        let colRepo = GRDBCollectionRepository(dbWriter: legacyPool)
        try await colRepo.upsert(CollectionItem(name: "Heredada"))

        let originalSize = try FileManager.default.attributesOfItem(atPath: legacyURL.path)[.size] as? Int64
        let manager = try ProfileDatabaseManager(rootDirectoryURL: root.appendingPathComponent("app"))
        let destURL = try await manager.databaseURL(forStorageFolderName: "guest")

        let report = try await manager.migrateLegacyDatabaseIfNeeded(from: legacyURL, to: destURL)
        #expect(report.copied == true)
        #expect(report.integrityCheckResult.lowercased() == "ok")
        #expect(report.sourceRowCounts["Collections"] == 1)
        #expect(report.destinationRowCounts["Collections"] == 1)

        let sizeAfter = try FileManager.default.attributesOfItem(atPath: legacyURL.path)[.size] as? Int64
        #expect(originalSize == sizeAfter)
        #expect(FileManager.default.fileExists(atPath: legacyURL.path))
    }
}
