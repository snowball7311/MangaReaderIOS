import Core
import Data
import Foundation
import GRDB
import Testing

@Suite("DataLayerPhase2")
struct DataPhase2Tests {
    private func makeInMemoryDB() throws -> DatabaseQueue {
        let queue = try DatabaseConfigurationFactory.openInMemoryQueue()
        try MangaMigrations.profileDatabaseMigrator().migrate(queue)
        return queue
    }

    @Test("DB en disco activa modo WAL")
    func diskDatabaseUsesWAL() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mangareader-wal-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dbURL = tempDir.appendingPathComponent("test.db")
        let pool = try DatabaseConfigurationFactory.openDatabasePool(at: dbURL)
        try MangaMigrations.profileDatabaseMigrator().migrate(pool)

        let mode = try pool.read { db in
            try String.fetchOne(db, sql: "PRAGMA journal_mode")
        }
        #expect(mode?.lowercased() == "wal")
    }

    @Test("Top 5 conserva los últimos 5 activos y el tomo al 90% que sale preserva su 90%")
    func top5IndependentOfCompletionPercent() async throws {
        let db = try makeInMemoryDB()
        let seriesRepo = GRDBSeriesRepository(dbWriter: db)
        let volumeRepo = GRDBVolumeRepository(dbWriter: db)
        let progressRepo = GRDBReadingProgressRepository(dbWriter: db)

        let series = Series(title: "Test Series")
        try await seriesRepo.upsert(series)

        var volumeIds: [UUID] = []
        let baseDate = Date(timeIntervalSince1970: 10_000)

        for i in 0..<6 {
            let vol = Volume(seriesId: series.id, title: "Tomo \(i + 1)", displayOrder: Double(i + 1), fileHash: "hash-\(i)", format: .cbz, pageCount: 100)
            try await volumeRepo.upsert(vol)
            volumeIds.append(vol.id)

            let progress = ReadingProgress(
                volumeId: vol.id,
                lastPageIndex: i == 0 ? 89 : 10,
                highestPageReached: i == 0 ? 89 : 10,
                totalPages: 100,
                completionPercent: i == 0 ? 90.0 : 11.0,
                isStarted: true,
                firstValidReadAtUtc: baseDate.addingTimeInterval(Double(i * 10)),
                lastReadAtUtc: baseDate.addingTimeInterval(Double(i * 10))
            )
            try await progressRepo.upsert(progress)
        }

        let top5 = try await progressRepo.fetchActiveTop(limit: 5)
        #expect(top5.count == 5)
        #expect(!top5.contains { $0.volume.id == volumeIds[0] })

        let dropped = try await progressRepo.fetch(volumeId: volumeIds[0])
        #expect(dropped?.completionPercent == 90.0)
    }

    @Test("Eliminar colección desvincula sus series sin borrarlas")
    func deletingCollectionUnlinksSeries() async throws {
        let db = try makeInMemoryDB()
        let colRepo = GRDBCollectionRepository(dbWriter: db)
        let seriesRepo = GRDBSeriesRepository(dbWriter: db)

        let col = CollectionItem(name: "Favoritos")
        try await colRepo.upsert(col)

        let series = Series(title: "Vagabond", collectionId: col.id)
        try await seriesRepo.upsert(series)

        try await colRepo.softDelete(id: col.id)

        let fetchedSeries = try await seriesRepo.fetchById(series.id)
        #expect(fetchedSeries != nil)
        #expect(fetchedSeries?.collectionId == nil)
    }

    @Test("Estadísticas sin doble conteo y recuperación de sesiones interrumpidas")
    func statsWithoutDoubleCountingAndCrashRecovery() async throws {
        let db = try makeInMemoryDB()
        let colRepo = GRDBCollectionRepository(dbWriter: db)
        let seriesRepo = GRDBSeriesRepository(dbWriter: db)
        let volRepo = GRDBVolumeRepository(dbWriter: db)
        let sessionRepo = GRDBReadingSessionRepository(dbWriter: db)
        let statsRepo = GRDBStatsRepository(dbWriter: db)

        let col = CollectionItem(name: "Seinen")
        try await colRepo.upsert(col)
        let series = Series(title: "Monster", collectionId: col.id)
        try await seriesRepo.upsert(series)
        let vol = Volume(seriesId: series.id, title: "Tomo 1", displayOrder: 1, fileHash: "h1", format: .cbz, pageCount: 200)
        try await volRepo.upsert(vol)

        let s1 = ReadingSession(volumeId: vol.id, activeSeconds: 120, endReason: .closed)
        let s2 = ReadingSession(volumeId: vol.id, activeSeconds: 45, endReason: .active)
        try await sessionRepo.startSession(s1)
        try await sessionRepo.startSession(s2)

        let recoveredCount = try await sessionRepo.recoverOrphanedActiveSessions()
        #expect(recoveredCount == 1)

        let summary = try await statsRepo.fetchSummary()
        #expect(summary.totalActiveSeconds == 165)
        #expect(summary.totalSessions == 2)
        #expect(summary.byCollection.first?.totalActiveSeconds == 165)
        #expect(summary.bySeries.first?.totalActiveSeconds == 165)
    }
}
