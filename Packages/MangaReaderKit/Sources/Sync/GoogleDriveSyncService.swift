import Core
import Foundation

// MARK: - Cross-Platform Flat DTOs (mangareader_sync_v1.json)
// Matches Windows MangaReader: lowercase UUIDs, lowercase SHA-256 fileHash,
// ISO-8601 UTC dates, string enums ("RTL"/"LTR", "CBZ"/"CBR"/"PDF"/"UNKNOWN").

public struct SyncStarredPageDTO: Codable, Sendable, Equatable {
    public let id: String
    public let volumeId: String
    public let fileHash: String
    public let contentHash: String?
    public let seriesTitle: String
    public let volumeLabel: String?
    public let pageIndex: Int
    public let createdAtUtc: Date
    public let updatedAtUtc: Date
    public let deletedAtUtc: Date?
    public let lastModifiedByDeviceId: String
    public let syncVersion: Int

    public init(
        id: String,
        volumeId: String,
        fileHash: String,
        contentHash: String? = nil,
        seriesTitle: String,
        volumeLabel: String? = nil,
        pageIndex: Int,
        createdAtUtc: Date = Date(),
        updatedAtUtc: Date = Date(),
        deletedAtUtc: Date? = nil,
        lastModifiedByDeviceId: String = "",
        syncVersion: Int = 1
    ) {
        self.id = id.lowercased()
        self.volumeId = volumeId.lowercased()
        self.fileHash = fileHash.lowercased()
        self.contentHash = contentHash?.isEmpty == false ? contentHash?.lowercased() : nil
        self.seriesTitle = seriesTitle
        self.volumeLabel = volumeLabel
        self.pageIndex = pageIndex
        self.createdAtUtc = createdAtUtc
        self.updatedAtUtc = updatedAtUtc
        self.deletedAtUtc = deletedAtUtc
        self.lastModifiedByDeviceId = lastModifiedByDeviceId
        self.syncVersion = syncVersion
    }
}

public struct SyncPayloadV1: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let deviceId: String
    public let generatedAtUtc: Date
    public let collections: [SyncCollectionDTO]
    public let series: [SyncSeriesDTO]
    public let volumes: [SyncVolumeDTO]
    public let progress: [SyncReadingProgressDTO]
    public let sessions: [SyncReadingSessionDTO]
    public let starredPages: [SyncStarredPageDTO]

    public init(
        schemaVersion: Int = 1,
        deviceId: String,
        generatedAtUtc: Date = Date(),
        collections: [SyncCollectionDTO],
        series: [SyncSeriesDTO],
        volumes: [SyncVolumeDTO],
        progress: [SyncReadingProgressDTO],
        sessions: [SyncReadingSessionDTO],
        starredPages: [SyncStarredPageDTO] = []
    ) {
        self.schemaVersion = schemaVersion
        self.deviceId = deviceId
        self.generatedAtUtc = generatedAtUtc
        self.collections = collections
        self.series = series
        self.volumes = volumes
        self.progress = progress
        self.sessions = sessions
        self.starredPages = starredPages
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId) ?? ""
        self.generatedAtUtc = try c.decodeIfPresent(Date.self, forKey: .generatedAtUtc) ?? Date()
        self.collections = try c.decodeIfPresent([SyncCollectionDTO].self, forKey: .collections) ?? []
        self.series = try c.decodeIfPresent([SyncSeriesDTO].self, forKey: .series) ?? []
        self.volumes = try c.decodeIfPresent([SyncVolumeDTO].self, forKey: .volumes) ?? []
        self.progress = try c.decodeIfPresent([SyncReadingProgressDTO].self, forKey: .progress) ?? []
        self.sessions = try c.decodeIfPresent([SyncReadingSessionDTO].self, forKey: .sessions) ?? []
        self.starredPages = try c.decodeIfPresent([SyncStarredPageDTO].self, forKey: .starredPages) ?? []
    }
}

public struct SyncCollectionDTO: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let description: String?
    public let parentCollectionId: String?
    public let createdAtUtc: Date
    public let updatedAtUtc: Date
    public let deletedAtUtc: Date?
    public let lastModifiedByDeviceId: String
    public let syncVersion: Int

    public init(from model: CollectionItem) {
        self.id = model.id.uuidString.lowercased()
        self.name = model.name
        self.description = model.description
        self.parentCollectionId = model.parentCollectionId?.uuidString.lowercased()
        self.createdAtUtc = model.createdAtUtc
        self.updatedAtUtc = model.sync.updatedAtUtc
        self.deletedAtUtc = model.sync.deletedAtUtc
        self.lastModifiedByDeviceId = model.sync.lastModifiedByDeviceId
        self.syncVersion = model.sync.syncVersion
    }
}

public struct SyncSeriesDTO: Codable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let collectionId: String?
    public let defaultDirection: String // "RTL" | "LTR"
    public let createdAtUtc: Date
    public let updatedAtUtc: Date
    public let deletedAtUtc: Date?
    public let lastModifiedByDeviceId: String
    public let syncVersion: Int

    public init(from model: Series) {
        self.id = model.id.uuidString.lowercased()
        self.title = model.title
        self.collectionId = model.collectionId?.uuidString.lowercased()
        self.defaultDirection = model.defaultDirection.rawValue
        self.createdAtUtc = model.createdAtUtc
        self.updatedAtUtc = model.sync.updatedAtUtc
        self.deletedAtUtc = model.sync.deletedAtUtc
        self.lastModifiedByDeviceId = model.sync.lastModifiedByDeviceId
        self.syncVersion = model.sync.syncVersion
    }
}

public struct SyncVolumeDTO: Codable, Sendable, Equatable {
    public let id: String
    public let seriesId: String
    public let title: String
    public let displayOrder: Double
    public let volumeLabel: String?
    public let fileHash: String
    public let contentHash: String?
    public let perceptualHashes: [String]?
    public let format: String // "CBZ" | "CBR" | "PDF" | "UNKNOWN"
    public let pageCount: Int
    public let needsOrderReview: Bool
    public let isMissing: Bool
    public let updatedAtUtc: Date
    public let deletedAtUtc: Date?
    public let lastModifiedByDeviceId: String
    public let syncVersion: Int

    public init(from model: Volume) {
        self.id = model.id.uuidString.lowercased()
        self.seriesId = model.seriesId.uuidString.lowercased()
        self.title = model.title
        self.displayOrder = model.displayOrder
        self.volumeLabel = model.volumeLabel
        self.fileHash = model.fileHash.lowercased()
        self.contentHash = model.contentHash.isEmpty ? nil : model.contentHash.lowercased()
        if let json = model.perceptualHashesJson,
           let data = json.data(using: .utf8),
           let parsed = try? JSONDecoder().decode([String].self, from: data),
           !parsed.isEmpty {
            self.perceptualHashes = parsed
        } else {
            self.perceptualHashes = nil
        }
        self.format = model.format.rawValue
        self.pageCount = model.pageCount
        self.needsOrderReview = model.needsOrderReview
        self.isMissing = model.isMissing
        self.updatedAtUtc = model.sync.updatedAtUtc
        self.deletedAtUtc = model.sync.deletedAtUtc
        self.lastModifiedByDeviceId = model.sync.lastModifiedByDeviceId
        self.syncVersion = model.sync.syncVersion
    }
}

public struct SyncReadingProgressDTO: Codable, Sendable, Equatable {
    public let id: String
    public let volumeId: String
    public let fileHash: String
    public let contentHash: String?
    public let lastPageIndex: Int
    public let highestPageReached: Int
    public let totalPages: Int
    public let completionPercent: Double
    public let isStarted: Bool
    public let firstValidReadAtUtc: Date?
    public let lastReadAtUtc: Date?
    public let updatedAtUtc: Date
    public let deletedAtUtc: Date?
    public let lastModifiedByDeviceId: String
    public let syncVersion: Int

    public init(from model: ReadingProgress, fileHash: String, contentHash: String = "") {
        self.id = model.id.uuidString.lowercased()
        self.volumeId = model.volumeId.uuidString.lowercased()
        self.fileHash = fileHash.lowercased()
        self.contentHash = contentHash.isEmpty ? nil : contentHash.lowercased()
        self.lastPageIndex = model.lastPageIndex
        self.highestPageReached = model.highestPageReached
        self.totalPages = model.totalPages
        self.completionPercent = model.completionPercent
        self.isStarted = model.isStarted
        self.firstValidReadAtUtc = model.firstValidReadAtUtc
        self.lastReadAtUtc = model.lastReadAtUtc
        self.updatedAtUtc = model.sync.updatedAtUtc
        self.deletedAtUtc = model.sync.deletedAtUtc
        self.lastModifiedByDeviceId = model.sync.lastModifiedByDeviceId
        self.syncVersion = model.sync.syncVersion
    }
}

public struct SyncReadingSessionDTO: Codable, Sendable, Equatable {
    public let id: String
    public let volumeId: String
    public let fileHash: String
    public let contentHash: String?
    public let startedAtUtc: Date
    public let lastHeartbeatUtc: Date
    public let endedAtUtc: Date?
    public let activeSeconds: Int
    public let endReason: String

    public init(from model: ReadingSession, fileHash: String, contentHash: String = "") {
        self.id = model.id.uuidString.lowercased()
        self.volumeId = model.volumeId.uuidString.lowercased()
        self.fileHash = fileHash.lowercased()
        self.contentHash = contentHash.isEmpty ? nil : contentHash.lowercased()
        self.startedAtUtc = model.startedAtUtc
        self.lastHeartbeatUtc = model.lastHeartbeatUtc
        self.endedAtUtc = model.endedAtUtc
        self.activeSeconds = model.activeSeconds
        self.endReason = model.endReason.rawValue
    }
}

// MARK: - Merge Engine

public enum SyncMergeEngine {
    public static func merge(local: SyncPayloadV1, remote: SyncPayloadV1, deviceId: String) -> SyncPayloadV1 {
        SyncPayloadV1(
            schemaVersion: 1,
            deviceId: deviceId,
            generatedAtUtc: Date(),
            collections: mergeByKey(local.collections, remote.collections, key: { $0.id.lowercased() }, updated: \.updatedAtUtc),
            series: mergeByKey(local.series, remote.series, key: { $0.id.lowercased() }, updated: \.updatedAtUtc),
            volumes: mergeByKey(local.volumes, remote.volumes, key: {
                if let ch = $0.contentHash, !ch.isEmpty { return "c:\(ch.lowercased())" }
                if !$0.fileHash.isEmpty { return "f:\($0.fileHash.lowercased())" }
                return "id:\($0.id.lowercased())"
            }, updated: \.updatedAtUtc),
            progress: mergeByKey(local.progress, remote.progress, key: {
                if let ch = $0.contentHash, !ch.isEmpty { return "c:\(ch.lowercased())" }
                if !$0.fileHash.isEmpty { return "f:\($0.fileHash.lowercased())" }
                return "id:\($0.volumeId.lowercased())"
            }, updated: \.updatedAtUtc),
            sessions: mergeSessions(local.sessions, remote.sessions),
            starredPages: mergeByKey(local.starredPages, remote.starredPages, key: {
                let volKey: String
                if let ch = $0.contentHash, !ch.isEmpty {
                    volKey = "c:\(ch.lowercased())"
                } else if !$0.fileHash.isEmpty {
                    volKey = "f:\($0.fileHash.lowercased())"
                } else {
                    volKey = "id:\($0.volumeId.lowercased())"
                }
                return "\(volKey)#p\($0.pageIndex)"
            }, updated: \.updatedAtUtc)
        )
    }

    private static func mergeByKey<T>(
        _ local: [T],
        _ remote: [T],
        key: (T) -> String,
        updated: (T) -> Date
    ) -> [T] {
        var map: [String: T] = [:]
        for item in local { map[key(item)] = item }
        for item in remote {
            let k = key(item)
            if let existing = map[k], updated(existing) >= updated(item) { continue }
            map[k] = item
        }
        return Array(map.values)
    }

    private static func mergeSessions(_ local: [SyncReadingSessionDTO], _ remote: [SyncReadingSessionDTO]) -> [SyncReadingSessionDTO] {
        var map: [String: SyncReadingSessionDTO] = [:]
        for s in local { map[s.id.lowercased()] = s }
        for s in remote {
            let k = s.id.lowercased()
            if let existing = map[k], existing.activeSeconds >= s.activeSeconds { continue }
            map[k] = s
        }
        return Array(map.values)
    }
}

// MARK: - Google Drive appDataFolder Sync Service

public actor GoogleDriveSyncService: SyncServiceProtocol {
    public static let driveAppDataScope = "https://www.googleapis.com/auth/drive.appdata"
    private static let syncFileName = "mangareader_sync_v1.json"

    private let accessTokenProvider: @Sendable () async -> String?
    private let localSnapshotProvider: (@Sendable () async throws -> SyncPayloadV1)?
    private let applyMergedSnapshot: (@Sendable (SyncPayloadV1) async throws -> Void)?

    public init(
        accessTokenProvider: @escaping @Sendable () async -> String?,
        localSnapshotProvider: (@Sendable () async throws -> SyncPayloadV1)? = nil,
        applyMergedSnapshot: (@Sendable (SyncPayloadV1) async throws -> Void)? = nil
    ) {
        self.accessTokenProvider = accessTokenProvider
        self.localSnapshotProvider = localSnapshotProvider
        self.applyMergedSnapshot = applyMergedSnapshot
    }

    nonisolated public var isAvailable: Bool {
        localSnapshotProvider != nil && applyMergedSnapshot != nil
    }

    public func syncNow() async throws {
        guard let token = await accessTokenProvider(),
              let localSnapshotProvider,
              let applyMergedSnapshot
        else { return }

        let local = try await localSnapshotProvider()
        let fileId = try await findSyncFileId(accessToken: token)

        var merged = local
        if let fileId, let remote = try await downloadSnapshot(accessToken: token, fileId: fileId) {
            merged = SyncMergeEngine.merge(local: local, remote: remote, deviceId: local.deviceId)
        }

        let encoder = Self.makeEncoder()
        let payloadData = try encoder.encode(merged)

        if let fileId {
            try await updateSyncFile(accessToken: token, fileId: fileId, data: payloadData)
        } else {
            try await createSyncFile(accessToken: token, data: payloadData)
        }

        try await applyMergedSnapshot(merged)
    }

    private func findSyncFileId(accessToken: String) async throws -> String? {
        let query = "name='\(Self.syncFileName)' and trashed=false"
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let url = URL(string: "https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&fields=files(id,name)&q=\(query)")!
        var req = URLRequest(url: url)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: req)
        try Self.ensureSuccess(response, data: data)

        struct ListResponse: Decodable {
            struct FileItem: Decodable { let id: String }
            let files: [FileItem]
        }
        return try JSONDecoder().decode(ListResponse.self, from: data).files.first?.id
    }

    private func downloadSnapshot(accessToken: String, fileId: String) async throws -> SyncPayloadV1? {
        let url = URL(string: "https://www.googleapis.com/drive/v3/files/\(fileId)?alt=media")!
        var req = URLRequest(url: url)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: req)
        try Self.ensureSuccess(response, data: data)
        guard !data.isEmpty else { return nil }
        return try Self.makeDecoder().decode(SyncPayloadV1.self, from: data)
    }

    private func createSyncFile(accessToken: String, data: Data) async throws {
        let boundary = "MangaReaderSync-\(UUID().uuidString)"
        let url = URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let metadata = #"{"name":"\#(Self.syncFileName)","parents":["appDataFolder"]}"#
        var body = Data()
        body.append("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n\(metadata)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        let (resData, response) = try await URLSession.shared.data(for: req)
        try Self.ensureSuccess(response, data: resData)
    }

    private func updateSyncFile(accessToken: String, fileId: String, data: Data) async throws {
        let url = URL(string: "https://www.googleapis.com/upload/drive/v3/files/\(fileId)?uploadType=media")!
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data

        let (resData, response) = try await URLSession.shared.data(for: req)
        try Self.ensureSuccess(response, data: resData)
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, enc in
            var container = enc.singleValueContainer()
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            try container.encode(fmt.string(from: date))
        }
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { dec in
            let container = try dec.singleValueContainer()
            let raw = try container.decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = fractional.date(from: raw) { return d }
            let basic = ISO8601DateFormatter()
            basic.formatOptions = [.withInternetDateTime]
            if let d = basic.date(from: raw) { return d }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO-8601 date: \(raw)")
        }
        return decoder
    }

    private static func ensureSuccess(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "Drive HTTP error"
            throw NSError(domain: "GoogleDriveSyncService", code: (response as? HTTPURLResponse)?.statusCode ?? -1, userInfo: [NSLocalizedDescriptionKey: body])
        }
    }
}