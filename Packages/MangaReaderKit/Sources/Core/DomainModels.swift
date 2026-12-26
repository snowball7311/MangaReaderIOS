import Foundation

// MARK: - Domain Enums

public enum ReadingDirection: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case rtl = "RTL"
    case ltr = "LTR"
}

public enum DocumentFormat: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case cbz = "CBZ"
    case cbr = "CBR"
    case pdf = "PDF"
    case unknown = "UNKNOWN"
}

public enum ReadingEventType: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case opened = "Opened"
    case validReadStarted = "ValidReadStarted"
    case pageChanged = "PageChanged"
    case completed = "Completed"
}

public enum SessionEndReason: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case active = "Active"
    case closed = "Closed"
    case switchedVolume = "SwitchedVolume"
    case idleTimeout = "IdleTimeout"
    case appCrashRecovered = "AppCrashRecovered"
    case signedOut = "SignedOut"
}

public enum PreferenceScope: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case global = "Global"
    case deviceLocal = "DeviceLocal"
}

public enum AuthProvider: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case guest = "Guest"
    case google = "Google"
}

// MARK: - Sync Metadata

public struct SyncMetadata: Sendable, Equatable, Hashable, Codable {
    public var updatedAtUtc: Date
    public var deletedAtUtc: Date?
    public var lastModifiedByDeviceId: String
    public var syncVersion: Int

    public init(
        updatedAtUtc: Date = Date(),
        deletedAtUtc: Date? = nil,
        lastModifiedByDeviceId: String = "local-device",
        syncVersion: Int = 1
    ) {
        self.updatedAtUtc = updatedAtUtc
        self.deletedAtUtc = deletedAtUtc
        self.lastModifiedByDeviceId = lastModifiedByDeviceId
        self.syncVersion = syncVersion
    }

    public var isDeleted: Bool {
        deletedAtUtc != nil
    }
}

// MARK: - Profiles & Library Entities

public struct UserProfile: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: UUID
    public var provider: AuthProvider
    public var externalSubjectId: String?
    public var displayName: String
    public var email: String?
    public var bio: String?
    public var avatarPath: String?
    public var storageFolderName: String
    public var createdAtUtc: Date
    public var lastUsedAtUtc: Date

    public init(
        id: UUID = UUID(),
        provider: AuthProvider,
        externalSubjectId: String? = nil,
        displayName: String,
        email: String? = nil,
        bio: String? = nil,
        avatarPath: String? = nil,
        storageFolderName: String,
        createdAtUtc: Date = Date(),
        lastUsedAtUtc: Date = Date()
    ) {
        self.id = id
        self.provider = provider
        self.externalSubjectId = externalSubjectId
        self.displayName = displayName
        self.email = email
        self.bio = bio
        self.avatarPath = avatarPath
        self.storageFolderName = storageFolderName
        self.createdAtUtc = createdAtUtc
        self.lastUsedAtUtc = lastUsedAtUtc
    }
}

public struct CollectionItem: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: UUID
    public var name: String
    public var description: String?
    public var parentCollectionId: UUID?
    public var createdAtUtc: Date
    public var sync: SyncMetadata

    public init(
        id: UUID = UUID(),
        name: String,
        description: String? = nil,
        parentCollectionId: UUID? = nil,
        createdAtUtc: Date = Date(),
        sync: SyncMetadata = SyncMetadata()
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.parentCollectionId = parentCollectionId
        self.createdAtUtc = createdAtUtc
        self.sync = sync
    }
}

public struct Series: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: UUID
    public var title: String
    public var collectionId: UUID?
    public var defaultDirection: ReadingDirection
    public var createdAtUtc: Date
    public var sync: SyncMetadata

    public init(
        id: UUID = UUID(),
        title: String,
        collectionId: UUID? = nil,
        defaultDirection: ReadingDirection = .rtl,
        createdAtUtc: Date = Date(),
        sync: SyncMetadata = SyncMetadata()
    ) {
        self.id = id
        self.title = title
        self.collectionId = collectionId
        self.defaultDirection = defaultDirection
        self.createdAtUtc = createdAtUtc
        self.sync = sync
    }
}

public struct Volume: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: UUID
    public var seriesId: UUID
    public var title: String
    public var displayOrder: Double
    public var volumeLabel: String?
    public var localBookmarkData: Data?
    public var localPath: String?
    public var fileHash: String
    public var contentHash: String
    public var pageHashesJson: String?
    public var perceptualHashesJson: String?
    public var format: DocumentFormat
    public var pageCount: Int
    public var needsOrderReview: Bool
    public var isMissing: Bool
    public var coverPath: String?
    public var thumbnailPath: String?
    public var sync: SyncMetadata

    public init(
        id: UUID = UUID(),
        seriesId: UUID,
        title: String,
        displayOrder: Double,
        volumeLabel: String? = nil,
        localBookmarkData: Data? = nil,
        localPath: String? = nil,
        fileHash: String,
        contentHash: String = "",
        pageHashesJson: String? = nil,
        perceptualHashesJson: String? = nil,
        format: DocumentFormat,
        pageCount: Int = 0,
        needsOrderReview: Bool = false,
        isMissing: Bool = false,
        coverPath: String? = nil,
        thumbnailPath: String? = nil,
        sync: SyncMetadata = SyncMetadata()
    ) {
        self.id = id
        self.seriesId = seriesId
        self.title = title
        self.displayOrder = displayOrder
        self.volumeLabel = volumeLabel
        self.localBookmarkData = localBookmarkData
        self.localPath = localPath
        self.fileHash = fileHash
        self.contentHash = contentHash
        self.pageHashesJson = pageHashesJson
        self.perceptualHashesJson = perceptualHashesJson
        self.format = format
        self.pageCount = pageCount
        self.needsOrderReview = needsOrderReview
        self.isMissing = isMissing
        self.coverPath = coverPath
        self.thumbnailPath = thumbnailPath
        self.sync = sync
    }
}

// MARK: - Progress, Events & Sessions

public struct ReadingProgress: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: UUID
    public let volumeId: UUID
    public var lastPageIndex: Int
    public var highestPageReached: Int
    public var totalPages: Int
    public var completionPercent: Double
    public var isStarted: Bool
    public var firstValidReadAtUtc: Date?
    public var lastReadAtUtc: Date?
    public var sync: SyncMetadata

    public init(
        id: UUID = UUID(),
        volumeId: UUID,
        lastPageIndex: Int = 0,
        highestPageReached: Int = 0,
        totalPages: Int = 0,
        completionPercent: Double = 0,
        isStarted: Bool = false,
        firstValidReadAtUtc: Date? = nil,
        lastReadAtUtc: Date? = nil,
        sync: SyncMetadata = SyncMetadata()
    ) {
        self.id = id
        self.volumeId = volumeId
        self.lastPageIndex = lastPageIndex
        self.highestPageReached = highestPageReached
        self.totalPages = totalPages
        self.completionPercent = completionPercent
        self.isStarted = isStarted
        self.firstValidReadAtUtc = firstValidReadAtUtc
        self.lastReadAtUtc = lastReadAtUtc
        self.sync = sync
    }

    public var formattedCompletionLabel: String {
        let rounded = Int(completionPercent.rounded())
        return "Completado: \(rounded) %"
    }
}

public struct ReadingEvent: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: UUID
    public let volumeId: UUID
    public let eventType: ReadingEventType
    public let pageIndex: Int
    public let occurredAtUtc: Date
    public let deviceId: String

    public init(
        id: UUID = UUID(),
        volumeId: UUID,
        eventType: ReadingEventType,
        pageIndex: Int,
        occurredAtUtc: Date = Date(),
        deviceId: String = "local-device"
    ) {
        self.id = id
        self.volumeId = volumeId
        self.eventType = eventType
        self.pageIndex = pageIndex
        self.occurredAtUtc = occurredAtUtc
        self.deviceId = deviceId
    }
}

public struct ReadingSession: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: UUID
    public let volumeId: UUID
    public var startedAtUtc: Date
    public var lastHeartbeatUtc: Date
    public var endedAtUtc: Date?
    public var activeSeconds: Int
    public var endReason: SessionEndReason

    public init(
        id: UUID = UUID(),
        volumeId: UUID,
        startedAtUtc: Date = Date(),
        lastHeartbeatUtc: Date = Date(),
        endedAtUtc: Date? = nil,
        activeSeconds: Int = 0,
        endReason: SessionEndReason = .active
    ) {
        self.id = id
        self.volumeId = volumeId
        self.startedAtUtc = startedAtUtc
        self.lastHeartbeatUtc = lastHeartbeatUtc
        self.endedAtUtc = endedAtUtc
        self.activeSeconds = activeSeconds
        self.endReason = endReason
    }
}

public struct PreferenceEntry: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: String { key }
    public let key: String
    public var value: String
    public var scope: PreferenceScope
    public var updatedAtUtc: Date

    public init(
        key: String,
        value: String,
        scope: PreferenceScope = .deviceLocal,
        updatedAtUtc: Date = Date()
    ) {
        self.key = key
        self.value = value
        self.scope = scope
        self.updatedAtUtc = updatedAtUtc
    }
}

// MARK: - Read Models & Stats

public struct ActiveReadingEntry: Identifiable, Sendable, Equatable, Hashable {
    public var id: UUID { volume.id }
    public let volume: Volume
    public let seriesTitle: String
    public let progress: ReadingProgress

    public init(volume: Volume, seriesTitle: String, progress: ReadingProgress) {
        self.volume = volume
        self.seriesTitle = seriesTitle
        self.progress = progress
    }
}

public struct CollectionStatsRow: Sendable, Equatable, Hashable, Codable {
    public let collectionId: UUID?
    public let collectionName: String
    public let totalActiveSeconds: Int
    public let sessionCount: Int

    public init(
        collectionId: UUID?,
        collectionName: String,
        totalActiveSeconds: Int,
        sessionCount: Int
    ) {
        self.collectionId = collectionId
        self.collectionName = collectionName
        self.totalActiveSeconds = totalActiveSeconds
        self.sessionCount = sessionCount
    }
}

public struct SeriesStatsRow: Sendable, Equatable, Hashable, Codable {
    public let seriesId: UUID
    public let seriesTitle: String
    public let collectionId: UUID?
    public let totalActiveSeconds: Int
    public let sessionCount: Int

    public init(
        seriesId: UUID,
        seriesTitle: String,
        collectionId: UUID?,
        totalActiveSeconds: Int,
        sessionCount: Int
    ) {
        self.seriesId = seriesId
        self.seriesTitle = seriesTitle
        self.collectionId = collectionId
        self.totalActiveSeconds = totalActiveSeconds
        self.sessionCount = sessionCount
    }
}

public struct ReadingStatsSummary: Sendable, Equatable, Hashable, Codable {
    public let totalActiveSeconds: Int
    public let totalSessions: Int
    public let byCollection: [CollectionStatsRow]
    public let bySeries: [SeriesStatsRow]
    public let recentSessions: [ReadingSession]

    public init(
        totalActiveSeconds: Int,
        totalSessions: Int,
        byCollection: [CollectionStatsRow],
        bySeries: [SeriesStatsRow],
        recentSessions: [ReadingSession]
    ) {
        self.totalActiveSeconds = totalActiveSeconds
        self.totalSessions = totalSessions
        self.byCollection = byCollection
        self.bySeries = bySeries
        self.recentSessions = recentSessions
    }
}
