import Core
import Foundation
import GRDB

// MARK: - Date Codec (ISO-8601 UTC)

enum ISO8601Codec {
    private static func makeFormatter(fractional: Bool) -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = fractional
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        f.timeZone = TimeZone(secondsFromGMT: 0)
        return f
    }

    static func string(from date: Date) -> String {
        makeFormatter(fractional: true).string(from: date)
    }

    static func optionalString(from date: Date?) -> String? {
        date.map(string(from:))
    }

    static func date(from string: String) -> Date {
        makeFormatter(fractional: true).date(from: string)
            ?? makeFormatter(fractional: false).date(from: string)
            ?? Date(timeIntervalSince1970: 0)
    }

    static func optionalDate(from string: String?) -> Date? {
        string.map(date(from:))
    }
}

// MARK: - Profile Registry Repository

public final class GRDBProfileRegistryRepository: ProfileRegistryRepository, @unchecked Sendable {
    private let dbWriter: any DatabaseWriter

    public init(dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
    }

    public func fetchAll() async throws -> [UserProfile] {
        try await dbWriter.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT * FROM Profiles ORDER BY lastUsedAtUtc DESC")
            return rows.compactMap(Self.mapProfile)
        }
    }

    public func fetchById(_ id: UUID) async throws -> UserProfile? {
        try await dbWriter.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT * FROM Profiles WHERE id = ?", arguments: [id.uuidString.lowercased()])
            return row.flatMap(Self.mapProfile)
        }
    }

    public func fetchByFolderName(_ folderName: String) async throws -> UserProfile? {
        try await dbWriter.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT * FROM Profiles WHERE storageFolderName = ?", arguments: [folderName])
            return row.flatMap(Self.mapProfile)
        }
    }

    public func fetchByExternalSubject(provider: AuthProvider, externalSubjectId: String) async throws -> UserProfile? {
        try await dbWriter.read { db in
            let row = try Row.fetchOne(
                db,
                sql: "SELECT * FROM Profiles WHERE provider = ? AND externalSubjectId = ?",
                arguments: [provider.rawValue, externalSubjectId]
            )
            return row.flatMap(Self.mapProfile)
        }
    }

    public func upsert(_ profile: UserProfile) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                INSERT INTO Profiles (
                    id, provider, externalSubjectId, displayName, email, bio, avatarPath,
                    storageFolderName, createdAtUtc, lastUsedAtUtc
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    provider = excluded.provider,
                    externalSubjectId = excluded.externalSubjectId,
                    displayName = excluded.displayName,
                    email = excluded.email,
                    bio = excluded.bio,
                    avatarPath = excluded.avatarPath,
                    storageFolderName = excluded.storageFolderName,
                    lastUsedAtUtc = excluded.lastUsedAtUtc
                """,
                arguments: [
                    profile.id.uuidString.lowercased(),
                    profile.provider.rawValue,
                    profile.externalSubjectId,
                    profile.displayName,
                    profile.email,
                    profile.bio,
                    profile.avatarPath,
                    profile.storageFolderName,
                    ISO8601Codec.string(from: profile.createdAtUtc),
                    ISO8601Codec.string(from: profile.lastUsedAtUtc)
                ]
            )
        }
    }

    public func delete(id: UUID) async throws {
        try await dbWriter.write { db in
            try db.execute(sql: "DELETE FROM Profiles WHERE id = ?", arguments: [id.uuidString.lowercased()])
        }
    }

    private static func mapProfile(_ row: Row) -> UserProfile? {
        guard let idStr: String = row["id"],
              let id = UUID(uuidString: idStr),
              let providerRaw: String = row["provider"],
              let provider = AuthProvider(rawValue: providerRaw),
              let displayName: String = row["displayName"],
              let storageFolderName: String = row["storageFolderName"],
              let createdStr: String = row["createdAtUtc"],
              let lastUsedStr: String = row["lastUsedAtUtc"]
        else { return nil }

        return UserProfile(
            id: id,
            provider: provider,
            externalSubjectId: row["externalSubjectId"],
            displayName: displayName,
            email: row["email"],
            bio: row["bio"],
            avatarPath: row["avatarPath"],
            storageFolderName: storageFolderName,
            createdAtUtc: ISO8601Codec.date(from: createdStr),
            lastUsedAtUtc: ISO8601Codec.date(from: lastUsedStr)
        )
    }
}

// MARK: - Collection Repository

public final class GRDBCollectionRepository: CollectionRepository, @unchecked Sendable {
    private let dbWriter: any DatabaseWriter

    public init(dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
    }

    public func fetchAll(includeDeleted: Bool = false) async throws -> [CollectionItem] {
        try await dbWriter.read { db in
            let sql = includeDeleted
                ? "SELECT * FROM Collections ORDER BY name COLLATE NOCASE ASC"
                : "SELECT * FROM Collections WHERE deletedAtUtc IS NULL ORDER BY name COLLATE NOCASE ASC"
            return try Row.fetchAll(db, sql: sql).compactMap(Self.mapCollection)
        }
    }

    public func fetchById(_ id: UUID) async throws -> CollectionItem? {
        try await dbWriter.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT * FROM Collections WHERE id = ?", arguments: [id.uuidString.lowercased()])
            return row.flatMap(Self.mapCollection)
        }
    }

    public func upsert(_ collection: CollectionItem) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                INSERT INTO Collections (
                    id, name, description, parentCollectionId, createdAtUtc,
                    updatedAtUtc, deletedAtUtc, lastModifiedByDeviceId, syncVersion
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    name = excluded.name,
                    description = excluded.description,
                    parentCollectionId = excluded.parentCollectionId,
                    updatedAtUtc = excluded.updatedAtUtc,
                    deletedAtUtc = excluded.deletedAtUtc,
                    lastModifiedByDeviceId = excluded.lastModifiedByDeviceId,
                    syncVersion = excluded.syncVersion
                """,
                arguments: [
                    collection.id.uuidString.lowercased(),
                    collection.name,
                    collection.description,
                    collection.parentCollectionId?.uuidString.lowercased(),
                    ISO8601Codec.string(from: collection.createdAtUtc),
                    ISO8601Codec.string(from: collection.sync.updatedAtUtc),
                    ISO8601Codec.optionalString(from: collection.sync.deletedAtUtc),
                    collection.sync.lastModifiedByDeviceId,
                    collection.sync.syncVersion
                ]
            )
        }
    }

    public func softDelete(id: UUID, at deletedAt: Date = Date(), deviceId: String = "local-device") async throws {
        let idStr = id.uuidString.lowercased()
        let ts = ISO8601Codec.string(from: deletedAt)
        try await dbWriter.write { db in
            // Unlink series so deleting a collection never loses any volume or series.
            try db.execute(
                sql: """
                UPDATE Series
                SET collectionId = NULL, updatedAtUtc = ?, lastModifiedByDeviceId = ?, syncVersion = syncVersion + 1
                WHERE collectionId = ?
                """,
                arguments: [ts, deviceId, idStr]
            )
            try db.execute(
                sql: """
                UPDATE Collections
                SET deletedAtUtc = ?, updatedAtUtc = ?, lastModifiedByDeviceId = ?, syncVersion = syncVersion + 1
                WHERE id = ?
                """,
                arguments: [ts, ts, deviceId, idStr]
            )
        }
    }

    private static func mapCollection(_ row: Row) -> CollectionItem? {
        guard let idStr: String = row["id"],
              let id = UUID(uuidString: idStr),
              let name: String = row["name"],
              let createdStr: String = row["createdAtUtc"],
              let updatedStr: String = row["updatedAtUtc"],
              let deviceId: String = row["lastModifiedByDeviceId"],
              let syncVersion: Int = row["syncVersion"]
        else { return nil }

        let parentStr: String? = row["parentCollectionId"]
        return CollectionItem(
            id: id,
            name: name,
            description: row["description"],
            parentCollectionId: parentStr.flatMap(UUID.init(uuidString:)),
            createdAtUtc: ISO8601Codec.date(from: createdStr),
            sync: SyncMetadata(
                updatedAtUtc: ISO8601Codec.date(from: updatedStr),
                deletedAtUtc: ISO8601Codec.optionalDate(from: row["deletedAtUtc"]),
                lastModifiedByDeviceId: deviceId,
                syncVersion: syncVersion
            )
        )
    }
}

// MARK: - Series Repository

public final class GRDBSeriesRepository: SeriesRepository, @unchecked Sendable {
    private let dbWriter: any DatabaseWriter

    public init(dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
    }

    public func fetchAll(collectionId: UUID? = nil, includeDeleted: Bool = false) async throws -> [Series] {
        try await dbWriter.read { db in
            var clauses: [String] = []
            var args: [DatabaseValueConvertible?] = []
            if !includeDeleted {
                clauses.append("deletedAtUtc IS NULL")
            }
            if let collectionId {
                clauses.append("collectionId = ?")
                args.append(collectionId.uuidString.lowercased())
            }
            let whereSQL = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
            let sql = "SELECT * FROM Series \(whereSQL) ORDER BY title COLLATE NOCASE ASC"
            return try Row.fetchAll(db, sql: sql, arguments: StatementArguments(args)).compactMap(Self.mapSeries)
        }
    }

    public func fetchById(_ id: UUID) async throws -> Series? {
        try await dbWriter.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT * FROM Series WHERE id = ?", arguments: [id.uuidString.lowercased()])
            return row.flatMap(Self.mapSeries)
        }
    }

    public func upsert(_ series: Series) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                INSERT INTO Series (
                    id, title, collectionId, defaultDirection, createdAtUtc,
                    updatedAtUtc, deletedAtUtc, lastModifiedByDeviceId, syncVersion
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    title = excluded.title,
                    collectionId = excluded.collectionId,
                    defaultDirection = excluded.defaultDirection,
                    updatedAtUtc = excluded.updatedAtUtc,
                    deletedAtUtc = excluded.deletedAtUtc,
                    lastModifiedByDeviceId = excluded.lastModifiedByDeviceId,
                    syncVersion = excluded.syncVersion
                """,
                arguments: [
                    series.id.uuidString.lowercased(),
                    series.title,
                    series.collectionId?.uuidString.lowercased(),
                    series.defaultDirection.rawValue,
                    ISO8601Codec.string(from: series.createdAtUtc),
                    ISO8601Codec.string(from: series.sync.updatedAtUtc),
                    ISO8601Codec.optionalString(from: series.sync.deletedAtUtc),
                    series.sync.lastModifiedByDeviceId,
                    series.sync.syncVersion
                ]
            )
        }
    }

    public func softDelete(id: UUID, at deletedAt: Date = Date(), deviceId: String = "local-device") async throws {
        let ts = ISO8601Codec.string(from: deletedAt)
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                UPDATE Series
                SET deletedAtUtc = ?, updatedAtUtc = ?, lastModifiedByDeviceId = ?, syncVersion = syncVersion + 1
                WHERE id = ?
                """,
                arguments: [ts, ts, deviceId, id.uuidString.lowercased()]
            )
        }
    }

    private static func mapSeries(_ row: Row) -> Series? {
        guard let idStr: String = row["id"],
              let id = UUID(uuidString: idStr),
              let title: String = row["title"],
              let directionRaw: String = row["defaultDirection"],
              let createdStr: String = row["createdAtUtc"],
              let updatedStr: String = row["updatedAtUtc"],
              let deviceId: String = row["lastModifiedByDeviceId"],
              let syncVersion: Int = row["syncVersion"]
        else { return nil }

        let colStr: String? = row["collectionId"]
        return Series(
            id: id,
            title: title,
            collectionId: colStr.flatMap(UUID.init(uuidString:)),
            defaultDirection: ReadingDirection(rawValue: directionRaw) ?? .rtl,
            createdAtUtc: ISO8601Codec.date(from: createdStr),
            sync: SyncMetadata(
                updatedAtUtc: ISO8601Codec.date(from: updatedStr),
                deletedAtUtc: ISO8601Codec.optionalDate(from: row["deletedAtUtc"]),
                lastModifiedByDeviceId: deviceId,
                syncVersion: syncVersion
            )
        )
    }
}

// MARK: - Volume Repository

public final class GRDBVolumeRepository: VolumeRepository, @unchecked Sendable {
    private let dbWriter: any DatabaseWriter

    public init(dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
    }

    public func fetchBySeries(seriesId: UUID, includeDeleted: Bool = false) async throws -> [Volume] {
        try await dbWriter.read { db in
            let sql = includeDeleted
                ? "SELECT * FROM Volumes WHERE seriesId = ? ORDER BY displayOrder ASC, title ASC"
                : "SELECT * FROM Volumes WHERE seriesId = ? AND deletedAtUtc IS NULL ORDER BY displayOrder ASC, title ASC"
            return try Row.fetchAll(db, sql: sql, arguments: [seriesId.uuidString.lowercased()]).compactMap(Self.mapVolume)
        }
    }

    public func fetchAll(includeDeleted: Bool = false) async throws -> [Volume] {
        try await dbWriter.read { db in
            let sql = includeDeleted
                ? "SELECT * FROM Volumes"
                : "SELECT * FROM Volumes WHERE deletedAtUtc IS NULL"
            return try Row.fetchAll(db, sql: sql).compactMap(Self.mapVolume)
        }
    }

    public func fetchById(_ id: UUID) async throws -> Volume? {
        try await dbWriter.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT * FROM Volumes WHERE id = ?", arguments: [id.uuidString.lowercased()])
            return row.flatMap(Self.mapVolume)
        }
    }

    public func fetchByFileHash(_ fileHash: String) async throws -> [Volume] {
        try await dbWriter.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM Volumes WHERE LOWER(fileHash) = ? AND deletedAtUtc IS NULL",
                arguments: [fileHash.lowercased()]
            )
            return rows.compactMap(Self.mapVolume)
        }
    }

    public func fetchByContentHash(_ contentHash: String) async throws -> [Volume] {
        guard !contentHash.isEmpty else { return [] }
        return try await dbWriter.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM Volumes WHERE LOWER(contentHash) = ? AND deletedAtUtc IS NULL",
                arguments: [contentHash.lowercased()]
            )
            return rows.compactMap(Self.mapVolume)
        }
    }

    public func fetchNextVolume(after volume: Volume) async throws -> Volume? {
        try await dbWriter.read { db in
            let row = try Row.fetchOne(
                db,
                sql: """
                SELECT * FROM Volumes
                WHERE seriesId = ? AND deletedAtUtc IS NULL AND displayOrder > ?
                ORDER BY displayOrder ASC, title ASC
                LIMIT 1
                """,
                arguments: [volume.seriesId.uuidString.lowercased(), volume.displayOrder]
            )
            return row.flatMap(Self.mapVolume)
        }
    }

    public func upsert(_ volume: Volume) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                INSERT INTO Volumes (
                    id, seriesId, title, displayOrder, volumeLabel, localBookmarkData, localPath,
                    fileHash, contentHash, pageHashesJson, perceptualHashesJson,
                    format, pageCount, needsOrderReview, isMissing, coverPath, thumbnailPath,
                    updatedAtUtc, deletedAtUtc, lastModifiedByDeviceId, syncVersion
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    seriesId = excluded.seriesId,
                    title = excluded.title,
                    displayOrder = excluded.displayOrder,
                    volumeLabel = excluded.volumeLabel,
                    localBookmarkData = excluded.localBookmarkData,
                    localPath = excluded.localPath,
                    fileHash = excluded.fileHash,
                    contentHash = CASE WHEN excluded.contentHash != '' THEN excluded.contentHash ELSE Volumes.contentHash END,
                    pageHashesJson = COALESCE(excluded.pageHashesJson, Volumes.pageHashesJson),
                    perceptualHashesJson = COALESCE(excluded.perceptualHashesJson, Volumes.perceptualHashesJson),
                    format = excluded.format,
                    pageCount = excluded.pageCount,
                    needsOrderReview = excluded.needsOrderReview,
                    isMissing = excluded.isMissing,
                    coverPath = excluded.coverPath,
                    thumbnailPath = excluded.thumbnailPath,
                    updatedAtUtc = excluded.updatedAtUtc,
                    deletedAtUtc = excluded.deletedAtUtc,
                    lastModifiedByDeviceId = excluded.lastModifiedByDeviceId,
                    syncVersion = excluded.syncVersion
                """,
                arguments: [
                    volume.id.uuidString.lowercased(),
                    volume.seriesId.uuidString.lowercased(),
                    volume.title,
                    volume.displayOrder,
                    volume.volumeLabel,
                    volume.localBookmarkData,
                    volume.localPath,
                    volume.fileHash.lowercased(),
                    volume.contentHash.lowercased(),
                    volume.pageHashesJson,
                    volume.perceptualHashesJson,
                    volume.format.rawValue,
                    volume.pageCount,
                    volume.needsOrderReview,
                    volume.isMissing,
                    volume.coverPath,
                    volume.thumbnailPath,
                    ISO8601Codec.string(from: volume.sync.updatedAtUtc),
                    ISO8601Codec.optionalString(from: volume.sync.deletedAtUtc),
                    volume.sync.lastModifiedByDeviceId,
                    volume.sync.syncVersion
                ]
            )
        }
    }

    public func attachLocalFile(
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
        deviceId: String = "local-device"
    ) async throws {
        let ts = ISO8601Codec.string(from: Date())
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                UPDATE Volumes
                SET localPath = ?,
                    localBookmarkData = ?,
                    fileHash = CASE WHEN ? != '' THEN ? ELSE fileHash END,
                    contentHash = CASE WHEN ? != '' THEN ? ELSE contentHash END,
                    pageHashesJson = COALESCE(?, pageHashesJson),
                    perceptualHashesJson = COALESCE(?, perceptualHashesJson),
                    format = ?,
                    pageCount = CASE WHEN ? > 0 THEN ? ELSE pageCount END,
                    isMissing = 0,
                    coverPath = COALESCE(?, coverPath),
                    thumbnailPath = COALESCE(?, thumbnailPath),
                    updatedAtUtc = ?,
                    lastModifiedByDeviceId = ?,
                    syncVersion = syncVersion + 1
                WHERE id = ?
                """,
                arguments: [
                    localPath,
                    localBookmarkData,
                    fileHash.lowercased(), fileHash.lowercased(),
                    contentHash.lowercased(), contentHash.lowercased(),
                    pageHashesJson,
                    perceptualHashesJson,
                    format.rawValue,
                    pageCount, pageCount,
                    coverPath,
                    thumbnailPath,
                    ts,
                    deviceId,
                    id.uuidString.lowercased()
                ]
            )
        }
    }

    public func updateDisplayOrder(id: UUID, newOrder: Double, label: String?, needsOrderReview: Bool, deviceId: String = "local-device") async throws {
        let ts = ISO8601Codec.string(from: Date())
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                UPDATE Volumes
                SET displayOrder = ?, volumeLabel = ?, needsOrderReview = ?,
                    updatedAtUtc = ?, lastModifiedByDeviceId = ?, syncVersion = syncVersion + 1
                WHERE id = ?
                """,
                arguments: [newOrder, label, needsOrderReview, ts, deviceId, id.uuidString.lowercased()]
            )
        }
    }

    public func markMissing(id: UUID, isMissing: Bool, deviceId: String = "local-device") async throws {
        let ts = ISO8601Codec.string(from: Date())
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                UPDATE Volumes
                SET isMissing = ?, updatedAtUtc = ?, lastModifiedByDeviceId = ?, syncVersion = syncVersion + 1
                WHERE id = ?
                """,
                arguments: [isMissing, ts, deviceId, id.uuidString.lowercased()]
            )
        }
    }

    public func softDelete(id: UUID, at deletedAt: Date = Date(), deviceId: String = "local-device") async throws {
        let ts = ISO8601Codec.string(from: deletedAt)
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                UPDATE Volumes
                SET deletedAtUtc = ?, updatedAtUtc = ?, lastModifiedByDeviceId = ?, syncVersion = syncVersion + 1
                WHERE id = ?
                """,
                arguments: [ts, ts, deviceId, id.uuidString.lowercased()]
            )
        }
    }

    fileprivate static func mapVolume(_ row: Row, prefix: String = "") -> Volume? {
        guard let idStr: String = row["\(prefix)id"],
              let id = UUID(uuidString: idStr),
              let seriesStr: String = row["\(prefix)seriesId"],
              let seriesId = UUID(uuidString: seriesStr),
              let title: String = row["\(prefix)title"],
              let displayOrder: Double = row["\(prefix)displayOrder"],
              let fileHash: String = row["\(prefix)fileHash"],
              let formatRaw: String = row["\(prefix)format"],
              let pageCount: Int = row["\(prefix)pageCount"],
              let needsReview: Bool = row["\(prefix)needsOrderReview"],
              let isMissing: Bool = row["\(prefix)isMissing"],
              let updatedStr: String = row["\(prefix)updatedAtUtc"],
              let deviceId: String = row["\(prefix)lastModifiedByDeviceId"],
              let syncVersion: Int = row["\(prefix)syncVersion"]
        else { return nil }

        return Volume(
            id: id,
            seriesId: seriesId,
            title: title,
            displayOrder: displayOrder,
            volumeLabel: row["\(prefix)volumeLabel"],
            localBookmarkData: row["\(prefix)localBookmarkData"],
            localPath: row["\(prefix)localPath"],
            fileHash: fileHash,
            contentHash: (row["\(prefix)contentHash"] as String?) ?? "",
            pageHashesJson: row["\(prefix)pageHashesJson"],
            perceptualHashesJson: row["\(prefix)perceptualHashesJson"],
            format: DocumentFormat(rawValue: formatRaw) ?? .unknown,
            pageCount: pageCount,
            needsOrderReview: needsReview,
            isMissing: isMissing,
            coverPath: row["\(prefix)coverPath"],
            thumbnailPath: row["\(prefix)thumbnailPath"],
            sync: SyncMetadata(
                updatedAtUtc: ISO8601Codec.date(from: updatedStr),
                deletedAtUtc: ISO8601Codec.optionalDate(from: row["\(prefix)deletedAtUtc"]),
                lastModifiedByDeviceId: deviceId,
                syncVersion: syncVersion
            )
        )
    }

    private static func mapVolume(_ row: Row) -> Volume? {
        mapVolume(row, prefix: "")
    }
}

// MARK: - Reading Progress Repository (Top 5 independent of completionPercent)

public final class GRDBReadingProgressRepository: ReadingProgressRepository, @unchecked Sendable {
    private let dbWriter: any DatabaseWriter

    public init(dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
    }

    public func fetch(volumeId: UUID) async throws -> ReadingProgress? {
        try await dbWriter.read { db in
            let row = try Row.fetchOne(
                db,
                sql: "SELECT * FROM ReadingProgress WHERE volumeId = ?",
                arguments: [volumeId.uuidString.lowercased()]
            )
            return row.flatMap { Self.mapProgress($0, prefix: "") }
        }
    }

    public func fetchActiveTop(limit: Int = 5) async throws -> [ActiveReadingEntry] {
        try await dbWriter.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT
                    v.id AS v_id, v.seriesId AS v_seriesId, v.title AS v_title, v.displayOrder AS v_displayOrder,
                    v.volumeLabel AS v_volumeLabel, v.localBookmarkData AS v_localBookmarkData, v.localPath AS v_localPath,
                    v.fileHash AS v_fileHash, v.format AS v_format, v.pageCount AS v_pageCount,
                    v.needsOrderReview AS v_needsOrderReview, v.isMissing AS v_isMissing,
                    v.coverPath AS v_coverPath, v.thumbnailPath AS v_thumbnailPath,
                    v.updatedAtUtc AS v_updatedAtUtc, v.deletedAtUtc AS v_deletedAtUtc,
                    v.lastModifiedByDeviceId AS v_lastModifiedByDeviceId, v.syncVersion AS v_syncVersion,
                    s.title AS s_title,
                    p.id AS p_id, p.volumeId AS p_volumeId, p.lastPageIndex AS p_lastPageIndex,
                    p.highestPageReached AS p_highestPageReached, p.totalPages AS p_totalPages,
                    p.completionPercent AS p_completionPercent, p.isStarted AS p_isStarted,
                    p.firstValidReadAtUtc AS p_firstValidReadAtUtc, p.lastReadAtUtc AS p_lastReadAtUtc,
                    p.updatedAtUtc AS p_updatedAtUtc, p.deletedAtUtc AS p_deletedAtUtc,
                    p.lastModifiedByDeviceId AS p_lastModifiedByDeviceId, p.syncVersion AS p_syncVersion
                FROM ReadingProgress p
                INNER JOIN Volumes v ON v.id = p.volumeId
                INNER JOIN Series s ON s.id = v.seriesId
                WHERE p.isStarted = 1
                  AND p.deletedAtUtc IS NULL
                  AND v.deletedAtUtc IS NULL
                  AND s.deletedAtUtc IS NULL
                ORDER BY p.lastReadAtUtc DESC
                LIMIT ?
                """,
                arguments: [limit]
            )
            return rows.compactMap { row in
                guard let volume = GRDBVolumeRepository.mapVolume(row, prefix: "v_"),
                      let progress = Self.mapProgress(row, prefix: "p_"),
                      let seriesTitle: String = row["s_title"]
                else { return nil }
                return ActiveReadingEntry(volume: volume, seriesTitle: seriesTitle, progress: progress)
            }
        }
    }

    public func upsert(_ progress: ReadingProgress) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                INSERT INTO ReadingProgress (
                    id, volumeId, lastPageIndex, highestPageReached, totalPages,
                    completionPercent, isStarted, firstValidReadAtUtc, lastReadAtUtc,
                    updatedAtUtc, deletedAtUtc, lastModifiedByDeviceId, syncVersion
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(volumeId) DO UPDATE SET
                    lastPageIndex = excluded.lastPageIndex,
                    highestPageReached = excluded.highestPageReached,
                    totalPages = excluded.totalPages,
                    completionPercent = excluded.completionPercent,
                    isStarted = excluded.isStarted,
                    firstValidReadAtUtc = COALESCE(ReadingProgress.firstValidReadAtUtc, excluded.firstValidReadAtUtc),
                    lastReadAtUtc = excluded.lastReadAtUtc,
                    updatedAtUtc = excluded.updatedAtUtc,
                    deletedAtUtc = excluded.deletedAtUtc,
                    lastModifiedByDeviceId = excluded.lastModifiedByDeviceId,
                    syncVersion = excluded.syncVersion
                """,
                arguments: [
                    progress.id.uuidString.lowercased(),
                    progress.volumeId.uuidString.lowercased(),
                    progress.lastPageIndex,
                    progress.highestPageReached,
                    progress.totalPages,
                    progress.completionPercent,
                    progress.isStarted,
                    ISO8601Codec.optionalString(from: progress.firstValidReadAtUtc),
                    ISO8601Codec.optionalString(from: progress.lastReadAtUtc),
                    ISO8601Codec.string(from: progress.sync.updatedAtUtc),
                    ISO8601Codec.optionalString(from: progress.sync.deletedAtUtc),
                    progress.sync.lastModifiedByDeviceId,
                    progress.sync.syncVersion
                ]
            )
        }
    }

    private static func mapProgress(_ row: Row, prefix: String) -> ReadingProgress? {
        guard let idStr: String = row["\(prefix)id"],
              let id = UUID(uuidString: idStr),
              let volStr: String = row["\(prefix)volumeId"],
              let volumeId = UUID(uuidString: volStr),
              let lastPage: Int = row["\(prefix)lastPageIndex"],
              let highest: Int = row["\(prefix)highestPageReached"],
              let total: Int = row["\(prefix)totalPages"],
              let percent: Double = row["\(prefix)completionPercent"],
              let isStarted: Bool = row["\(prefix)isStarted"],
              let updatedStr: String = row["\(prefix)updatedAtUtc"],
              let deviceId: String = row["\(prefix)lastModifiedByDeviceId"],
              let syncVersion: Int = row["\(prefix)syncVersion"]
        else { return nil }

        return ReadingProgress(
            id: id,
            volumeId: volumeId,
            lastPageIndex: lastPage,
            highestPageReached: highest,
            totalPages: total,
            completionPercent: percent,
            isStarted: isStarted,
            firstValidReadAtUtc: ISO8601Codec.optionalDate(from: row["\(prefix)firstValidReadAtUtc"]),
            lastReadAtUtc: ISO8601Codec.optionalDate(from: row["\(prefix)lastReadAtUtc"]),
            sync: SyncMetadata(
                updatedAtUtc: ISO8601Codec.date(from: updatedStr),
                deletedAtUtc: ISO8601Codec.optionalDate(from: row["\(prefix)deletedAtUtc"]),
                lastModifiedByDeviceId: deviceId,
                syncVersion: syncVersion
            )
        )
    }
}

// MARK: - Reading Event Repository (append-only)

public final class GRDBReadingEventRepository: ReadingEventRepository, @unchecked Sendable {
    private let dbWriter: any DatabaseWriter

    public init(dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
    }

    public func append(_ event: ReadingEvent) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                INSERT INTO ReadingEvents (id, volumeId, eventType, pageIndex, occurredAtUtc, deviceId)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    event.id.uuidString.lowercased(),
                    event.volumeId.uuidString.lowercased(),
                    event.eventType.rawValue,
                    event.pageIndex,
                    ISO8601Codec.string(from: event.occurredAtUtc),
                    event.deviceId
                ]
            )
        }
    }

    public func fetch(volumeId: UUID, limit: Int = 50) async throws -> [ReadingEvent] {
        try await dbWriter.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT * FROM ReadingEvents
                WHERE volumeId = ?
                ORDER BY occurredAtUtc DESC
                LIMIT ?
                """,
                arguments: [volumeId.uuidString.lowercased(), limit]
            )
            return rows.compactMap { row in
                guard let idStr: String = row["id"],
                      let id = UUID(uuidString: idStr),
                      let volStr: String = row["volumeId"],
                      let volId = UUID(uuidString: volStr),
                      let typeRaw: String = row["eventType"],
                      let type = ReadingEventType(rawValue: typeRaw),
                      let pageIndex: Int = row["pageIndex"],
                      let occurredStr: String = row["occurredAtUtc"],
                      let deviceId: String = row["deviceId"]
                else { return nil }
                return ReadingEvent(
                    id: id,
                    volumeId: volId,
                    eventType: type,
                    pageIndex: pageIndex,
                    occurredAtUtc: ISO8601Codec.date(from: occurredStr),
                    deviceId: deviceId
                )
            }
        }
    }
}

// MARK: - Reading Session Repository

public final class GRDBReadingSessionRepository: ReadingSessionRepository, @unchecked Sendable {
    private let dbWriter: any DatabaseWriter

    public init(dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
    }

    public func startSession(_ session: ReadingSession) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                INSERT INTO ReadingSessions (
                    id, volumeId, startedAtUtc, lastHeartbeatUtc, endedAtUtc, activeSeconds, endReason
                ) VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    session.id.uuidString.lowercased(),
                    session.volumeId.uuidString.lowercased(),
                    ISO8601Codec.string(from: session.startedAtUtc),
                    ISO8601Codec.string(from: session.lastHeartbeatUtc),
                    ISO8601Codec.optionalString(from: session.endedAtUtc),
                    session.activeSeconds,
                    session.endReason.rawValue
                ]
            )
        }
    }

    public func updateHeartbeat(sessionId: UUID, activeSeconds: Int, at heartbeat: Date = Date()) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                UPDATE ReadingSessions
                SET lastHeartbeatUtc = ?, activeSeconds = ?
                WHERE id = ? AND endReason = ?
                """,
                arguments: [
                    ISO8601Codec.string(from: heartbeat),
                    activeSeconds,
                    sessionId.uuidString.lowercased(),
                    SessionEndReason.active.rawValue
                ]
            )
        }
    }

    public func endSession(sessionId: UUID, activeSeconds: Int, endReason: SessionEndReason, at endedAt: Date = Date()) async throws {
        let ts = ISO8601Codec.string(from: endedAt)
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                UPDATE ReadingSessions
                SET lastHeartbeatUtc = ?, endedAtUtc = ?, activeSeconds = ?, endReason = ?
                WHERE id = ?
                """,
                arguments: [ts, ts, activeSeconds, endReason.rawValue, sessionId.uuidString.lowercased()]
            )
        }
    }

    public func recoverOrphanedActiveSessions(at recoveredAt: Date = Date()) async throws -> Int {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                UPDATE ReadingSessions
                SET endedAtUtc = lastHeartbeatUtc, endReason = ?
                WHERE endReason = ?
                """,
                arguments: [SessionEndReason.appCrashRecovered.rawValue, SessionEndReason.active.rawValue]
            )
            return db.changesCount
        }
    }

    public func fetchRecent(limit: Int = 20) async throws -> [ReadingSession] {
        try await dbWriter.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM ReadingSessions ORDER BY startedAtUtc DESC LIMIT ?",
                arguments: [limit]
            )
            return rows.compactMap(Self.mapSession)
        }
    }

    fileprivate static func mapSession(_ row: Row) -> ReadingSession? {
        guard let idStr: String = row["id"],
              let id = UUID(uuidString: idStr),
              let volStr: String = row["volumeId"],
              let volId = UUID(uuidString: volStr),
              let startedStr: String = row["startedAtUtc"],
              let heartbeatStr: String = row["lastHeartbeatUtc"],
              let activeSeconds: Int = row["activeSeconds"],
              let reasonRaw: String = row["endReason"],
              let reason = SessionEndReason(rawValue: reasonRaw)
        else { return nil }

        return ReadingSession(
            id: id,
            volumeId: volId,
            startedAtUtc: ISO8601Codec.date(from: startedStr),
            lastHeartbeatUtc: ISO8601Codec.date(from: heartbeatStr),
            endedAtUtc: ISO8601Codec.optionalDate(from: row["endedAtUtc"]),
            activeSeconds: activeSeconds,
            endReason: reason
        )
    }
}

// MARK: - Preferences Repository

public final class GRDBPreferencesRepository: PreferencesRepository, @unchecked Sendable {
    private let dbWriter: any DatabaseWriter

    public init(dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
    }

    public func fetchValue(for key: String) async throws -> PreferenceEntry? {
        try await dbWriter.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT * FROM Preferences WHERE key = ?", arguments: [key])
            return row.flatMap(Self.mapEntry)
        }
    }

    public func fetchAll() async throws -> [PreferenceEntry] {
        try await dbWriter.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM Preferences ORDER BY key ASC").compactMap(Self.mapEntry)
        }
    }

    public func set(_ entry: PreferenceEntry) async throws {
        try await dbWriter.write { db in
            try db.execute(
                sql: """
                INSERT INTO Preferences (key, value, scope, updatedAtUtc)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(key) DO UPDATE SET
                    value = excluded.value,
                    scope = excluded.scope,
                    updatedAtUtc = excluded.updatedAtUtc
                """,
                arguments: [
                    entry.key,
                    entry.value,
                    entry.scope.rawValue,
                    ISO8601Codec.string(from: entry.updatedAtUtc)
                ]
            )
        }
    }

    private static func mapEntry(_ row: Row) -> PreferenceEntry? {
        guard let key: String = row["key"],
              let value: String = row["value"],
              let scopeRaw: String = row["scope"],
              let scope = PreferenceScope(rawValue: scopeRaw),
              let updatedStr: String = row["updatedAtUtc"]
        else { return nil }
        return PreferenceEntry(
            key: key,
            value: value,
            scope: scope,
            updatedAtUtc: ISO8601Codec.date(from: updatedStr)
        )
    }
}

// MARK: - Stats Repository (Zero Double Counting)

public final class GRDBStatsRepository: StatsRepository, @unchecked Sendable {
    private let dbWriter: any DatabaseWriter

    public init(dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
    }

    public func fetchSummary(recentSessionsLimit: Int = 20) async throws -> ReadingStatsSummary {
        try await dbWriter.read { db in
            let totalsRow = try Row.fetchOne(
                db,
                sql: "SELECT COALESCE(SUM(activeSeconds), 0) AS totalSeconds, COUNT(*) AS totalSessions FROM ReadingSessions"
            )
            let totalSeconds: Int = totalsRow?["totalSeconds"] ?? 0
            let totalSessions: Int = totalsRow?["totalSessions"] ?? 0

            let collectionRows = try Row.fetchAll(
                db,
                sql: """
                SELECT
                    c.id AS collectionId,
                    COALESCE(c.name, 'Sin colección') AS collectionName,
                    COALESCE(SUM(rs.activeSeconds), 0) AS totalActiveSeconds,
                    COUNT(rs.id) AS sessionCount
                FROM ReadingSessions rs
                INNER JOIN Volumes v ON v.id = rs.volumeId
                INNER JOIN Series s ON s.id = v.seriesId
                LEFT JOIN Collections c ON c.id = s.collectionId
                GROUP BY c.id, COALESCE(c.name, 'Sin colección')
                ORDER BY totalActiveSeconds DESC
                """
            )
            let byCollection = collectionRows.map { row in
                let colStr: String? = row["collectionId"]
                return CollectionStatsRow(
                    collectionId: colStr.flatMap(UUID.init(uuidString:)),
                    collectionName: row["collectionName"] ?? "Sin colección",
                    totalActiveSeconds: row["totalActiveSeconds"] ?? 0,
                    sessionCount: row["sessionCount"] ?? 0
                )
            }

            let seriesRows = try Row.fetchAll(
                db,
                sql: """
                SELECT
                    s.id AS seriesId,
                    s.title AS seriesTitle,
                    s.collectionId AS collectionId,
                    COALESCE(SUM(rs.activeSeconds), 0) AS totalActiveSeconds,
                    COUNT(rs.id) AS sessionCount
                FROM ReadingSessions rs
                INNER JOIN Volumes v ON v.id = rs.volumeId
                INNER JOIN Series s ON s.id = v.seriesId
                GROUP BY s.id, s.title, s.collectionId
                ORDER BY totalActiveSeconds DESC
                """
            )
            let bySeries: [SeriesStatsRow] = seriesRows.compactMap { row in
                guard let idStr: String = row["seriesId"],
                      let seriesId = UUID(uuidString: idStr),
                      let title: String = row["seriesTitle"]
                else { return nil }
                let colStr: String? = row["collectionId"]
                return SeriesStatsRow(
                    seriesId: seriesId,
                    seriesTitle: title,
                    collectionId: colStr.flatMap(UUID.init(uuidString:)),
                    totalActiveSeconds: row["totalActiveSeconds"] ?? 0,
                    sessionCount: row["sessionCount"] ?? 0
                )
            }

            let recentRows = try Row.fetchAll(
                db,
                sql: "SELECT * FROM ReadingSessions ORDER BY startedAtUtc DESC LIMIT ?",
                arguments: [recentSessionsLimit]
            )
            let recentSessions = recentRows.compactMap(GRDBReadingSessionRepository.mapSession)

            return ReadingStatsSummary(
                totalActiveSeconds: totalSeconds,
                totalSessions: totalSessions,
                byCollection: byCollection,
                bySeries: bySeries,
                recentSessions: recentSessions
            )
        }
    }
}
