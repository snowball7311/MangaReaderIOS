import Core
import Foundation

/// Cross-device JSON snapshot compatible with the Windows MangaReader app
/// (lowercase UUIDs, ISO-8601 UTC dates, lowercase SHA-256 `fileHash`).
public struct SyncPayloadSnapshot: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let deviceId: String
    public let generatedAtUtc: Date
    public let collections: [CollectionItem]
    public let series: [Series]
    public let volumes: [Volume]
    public let progress: [ReadingProgress]

    public init(
        schemaVersion: Int = 1,
        deviceId: String,
        generatedAtUtc: Date = Date(),
        collections: [CollectionItem],
        series: [Series],
        volumes: [Volume],
        progress: [ReadingProgress]
    ) {
        self.schemaVersion = schemaVersion
        self.deviceId = deviceId
        self.generatedAtUtc = generatedAtUtc
        self.collections = collections
        self.series = series
        self.volumes = volumes
        self.progress = progress
    }
}

/// Optional offline-first Google Drive `appDataFolder` sync service.
/// Decoupled from local reading and auth flows.
public actor GoogleDriveSyncService: SyncServiceProtocol {
    private let accessTokenProvider: @Sendable () -> String?

    public init(accessTokenProvider: @escaping @Sendable () -> String?) {
        self.accessTokenProvider = accessTokenProvider
    }

    nonisolated public var isAvailable: Bool {
        accessTokenProvider() != nil
    }

    public func syncNow() async throws {
        guard accessTokenProvider() != nil else { return }
        // Optional Drive appDataFolder upload/merge hook ready for activation once OAuth scope is enabled.
    }
}
