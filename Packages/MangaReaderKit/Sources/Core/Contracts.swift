import Foundation

// MARK: - Encryption Contract (future SQLCipher integration)

public protocol DatabaseEncryptionProviding: Sendable {
    var isEncryptionEnabled: Bool { get }
    func fetchDatabaseKey() throws -> Data?
}

// MARK: - Profile Registry (app.db)

public protocol ProfileRegistryRepository: Sendable {
    func fetchAll() async throws -> [UserProfile]
    func fetchById(_ id: UUID) async throws -> UserProfile?
    func fetchByFolderName(_ folderName: String) async throws -> UserProfile?
    func fetchByExternalSubject(provider: AuthProvider, externalSubjectId: String) async throws -> UserProfile?
    func upsert(_ profile: UserProfile) async throws
    func delete(id: UUID) async throws
}

// MARK: - Library & Reading Repositories (mangareader.db)

public protocol CollectionRepository: Sendable {
    func fetchAll(includeDeleted: Bool) async throws -> [CollectionItem]
    func fetchById(_ id: UUID) async throws -> CollectionItem?
    func upsert(_ collection: CollectionItem) async throws
    /// Soft-deletes the collection and unlinks its series (`collectionId = NULL`).
    func softDelete(id: UUID, at deletedAt: Date, deviceId: String) async throws
}

public protocol SeriesRepository: Sendable {
    func fetchAll(collectionId: UUID?, includeDeleted: Bool) async throws -> [Series]
    func fetchById(_ id: UUID) async throws -> Series?
    func upsert(_ series: Series) async throws
    func softDelete(id: UUID, at deletedAt: Date, deviceId: String) async throws
}

public protocol VolumeRepository: Sendable {
    func fetchBySeries(seriesId: UUID, includeDeleted: Bool) async throws -> [Volume]
    func fetchAll(includeDeleted: Bool) async throws -> [Volume]
    func fetchById(_ id: UUID) async throws -> Volume?
    func fetchByFileHash(_ fileHash: String) async throws -> [Volume]
    func fetchByContentHash(_ contentHash: String) async throws -> [Volume]
    func fetchNextVolume(after volume: Volume) async throws -> Volume?
    func upsert(_ volume: Volume) async throws
    func attachLocalFile(
        id: UUID,
        localPath: String,
        localBookmarkData: Data?,
        fileHash: String,
        contentHash: String,
        pageHashesJson: String?,
        perceptualHashesJson: String?,
        format: DocumentFormat,
        pageCount: Int,
        coverPath: String?,
        thumbnailPath: String?,
        deviceId: String
    ) async throws
    func updateDisplayOrder(id: UUID, newOrder: Double, label: String?, needsOrderReview: Bool, deviceId: String) async throws
    func markMissing(id: UUID, isMissing: Bool, deviceId: String) async throws
    func softDelete(id: UUID, at deletedAt: Date, deviceId: String) async throws
}

public protocol ReadingProgressRepository: Sendable {
    func fetch(volumeId: UUID) async throws -> ReadingProgress?
    func fetchActiveTop(limit: Int) async throws -> [ActiveReadingEntry]
    func upsert(_ progress: ReadingProgress) async throws
}

public protocol ReadingEventRepository: Sendable {
    func append(_ event: ReadingEvent) async throws
    func fetch(volumeId: UUID, limit: Int) async throws -> [ReadingEvent]
}

public protocol ReadingSessionRepository: Sendable {
    func startSession(_ session: ReadingSession) async throws
    func updateHeartbeat(sessionId: UUID, activeSeconds: Int, at heartbeat: Date) async throws
    func endSession(sessionId: UUID, activeSeconds: Int, endReason: SessionEndReason, at endedAt: Date) async throws
    func recoverOrphanedActiveSessions(at recoveredAt: Date) async throws -> Int
    func fetchRecent(limit: Int) async throws -> [ReadingSession]
}

public protocol PreferencesRepository: Sendable {
    func fetchValue(for key: String) async throws -> PreferenceEntry?
    func fetchAll() async throws -> [PreferenceEntry]
    func set(_ entry: PreferenceEntry) async throws
}

public protocol StatsRepository: Sendable {
    func fetchSummary(recentSessionsLimit: Int) async throws -> ReadingStatsSummary
}

// MARK: - Optional Cloud Sync Contract

public protocol SyncServiceProtocol: Sendable {
    var isAvailable: Bool { get }
    func syncNow() async throws
}
