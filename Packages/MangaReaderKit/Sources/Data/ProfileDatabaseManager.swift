import Core
import CryptoKit
import Foundation
import GRDB

public struct LegacyMigrationReport: Sendable, Equatable {
    public let copied: Bool
    public let integrityCheckResult: String
    public let sourceRowCounts: [String: Int]
    public let destinationRowCounts: [String: Int]

    public init(
        copied: Bool,
        integrityCheckResult: String,
        sourceRowCounts: [String: Int],
        destinationRowCounts: [String: Int]
    ) {
        self.copied = copied
        self.integrityCheckResult = integrityCheckResult
        self.sourceRowCounts = sourceRowCounts
        self.destinationRowCounts = destinationRowCounts
    }
}

public enum ProfileDatabaseManagerError: Error, Sendable {
    case integrityCheckFailed(String)
    case rowCountMismatch(table: String, source: Int, destination: Int)
    case legacyDatabaseMissing(URL)
    case invalidProfileStorageFolderName(String)
}

public actor ProfileDatabaseManager {
    public let rootDirectoryURL: URL
    public let appDatabaseURL: URL
    public let appDatabase: DatabasePool
    public let profileRegistry: GRDBProfileRegistryRepository

    private let encryptionProvider: any DatabaseEncryptionProviding
    private var activeProfile: UserProfile?
    private var activeDatabase: DatabasePool?

    public static let guestFolderName = "guest"
    private static let monitoredTables = [
        "Collections",
        "Series",
        "Volumes",
        "ReadingProgress",
        "ReadingEvents",
        "ReadingSessions",
        "Preferences"
    ]

    public init(
        rootDirectoryURL: URL,
        encryptionProvider: any DatabaseEncryptionProviding = NoOpDatabaseEncryptionProvider()
    ) throws {
        self.rootDirectoryURL = rootDirectoryURL
        self.encryptionProvider = encryptionProvider
        self.appDatabaseURL = rootDirectoryURL.appendingPathComponent("app.db", isDirectory: false)

        try FileManager.default.createDirectory(at: rootDirectoryURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: rootDirectoryURL.appendingPathComponent("profiles", isDirectory: true),
            withIntermediateDirectories: true
        )

        let appPool = try DatabaseConfigurationFactory.openDatabasePool(
            at: appDatabaseURL,
            encryptionProvider: encryptionProvider,
            label: "app.db"
        )
        try MangaMigrations.appRegistryMigrator().migrate(appPool)
        DatabaseConfigurationFactory.applyFileProtection(to: appDatabaseURL)

        self.appDatabase = appPool
        self.profileRegistry = GRDBProfileRegistryRepository(dbWriter: appPool)
    }

    public static func computeStorageFolderName(
        provider: AuthProvider,
        externalSubjectId: String?
    ) -> String {
        switch provider {
        case .guest:
            return guestFolderName
        case .google:
            let seed = "google:\(externalSubjectId ?? "anonymous")"
            let digest = SHA256.hash(data: Data(seed.utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
    }

    public func databaseURL(forStorageFolderName folderName: String) throws -> URL {
        let trimmed = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("/"),
              !trimmed.contains(".."),
              !trimmed.contains("\\")
        else {
            throw ProfileDatabaseManagerError.invalidProfileStorageFolderName(folderName)
        }
        return rootDirectoryURL
            .appendingPathComponent("profiles", isDirectory: true)
            .appendingPathComponent(trimmed, isDirectory: true)
            .appendingPathComponent("mangareader.db", isDirectory: false)
    }

    public func currentProfile() -> UserProfile? { activeProfile }
    public func currentDatabase() -> DatabasePool? { activeDatabase }

    public func openProfile(_ profile: UserProfile) async throws -> DatabasePool {
        if let activeProfile, activeProfile.id == profile.id, let activeDatabase {
            return activeDatabase
        }

        // Release previous DB handle before switching profiles to ensure strict isolation.
        self.activeDatabase = nil
        self.activeProfile = nil

        let dbURL = try databaseURL(forStorageFolderName: profile.storageFolderName)
        let pool = try DatabaseConfigurationFactory.openDatabasePool(
            at: dbURL,
            encryptionProvider: encryptionProvider,
            label: "profile-\(profile.storageFolderName)"
        )
        try MangaMigrations.profileDatabaseMigrator().migrate(pool)
        DatabaseConfigurationFactory.applyFileProtection(to: dbURL)

        var updatedProfile = profile
        updatedProfile.lastUsedAtUtc = Date()
        try await profileRegistry.upsert(updatedProfile)

        self.activeProfile = updatedProfile
        self.activeDatabase = pool
        return pool
    }

    public func switchToGuestProfile(displayName: String = "Invitado") async throws -> (profile: UserProfile, database: DatabasePool) {
        if let existing = try await profileRegistry.fetchByFolderName(Self.guestFolderName) {
            let db = try await openProfile(existing)
            return (existing, db)
        }

        let now = Date()
        let guest = UserProfile(
            id: UUID(),
            provider: .guest,
            externalSubjectId: nil,
            displayName: displayName,
            email: nil,
            bio: nil,
            avatarPath: nil,
            storageFolderName: Self.guestFolderName,
            createdAtUtc: now,
            lastUsedAtUtc: now
        )
        try await profileRegistry.upsert(guest)
        let db = try await openProfile(guest)
        return (guest, db)
    }

    public func switchToGoogleProfile(
        externalSubjectId: String,
        displayName: String,
        email: String? = nil,
        avatarPath: String? = nil
    ) async throws -> (profile: UserProfile, database: DatabasePool) {
        let folderName = Self.computeStorageFolderName(
            provider: .google,
            externalSubjectId: externalSubjectId
        )

        if var existing = try await profileRegistry.fetchByFolderName(folderName) {
            existing.displayName = displayName
            existing.email = email ?? existing.email
            existing.avatarPath = avatarPath ?? existing.avatarPath
            existing.lastUsedAtUtc = Date()
            try await profileRegistry.upsert(existing)
            let db = try await openProfile(existing)
            return (existing, db)
        }

        let now = Date()
        let profile = UserProfile(
            id: UUID(),
            provider: .google,
            externalSubjectId: externalSubjectId,
            displayName: displayName,
            email: email,
            bio: nil,
            avatarPath: avatarPath,
            storageFolderName: folderName,
            createdAtUtc: now,
            lastUsedAtUtc: now
        )
        try await profileRegistry.upsert(profile)
        let db = try await openProfile(profile)
        return (profile, db)
    }

    /// Migrates a legacy SQLite DB into `destinationURL` verifying integrity and row counts
    /// without ever modifying, overwriting, or deleting the original file.
    public func migrateLegacyDatabaseIfNeeded(
        from legacyURL: URL,
        to destinationURL: URL
    ) throws -> LegacyMigrationReport {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: legacyURL.path) else {
            throw ProfileDatabaseManagerError.legacyDatabaseMissing(legacyURL)
        }

        if fileManager.fileExists(atPath: destinationURL.path) {
            let existingPool = try DatabaseConfigurationFactory.openDatabasePool(
                at: destinationURL,
                readOnly: true,
                encryptionProvider: encryptionProvider
            )
            let check = try Self.runIntegrityCheck(on: existingPool)
            let counts = try Self.fetchTableRowCounts(on: existingPool)
            return LegacyMigrationReport(
                copied: false,
                integrityCheckResult: check,
                sourceRowCounts: [:],
                destinationRowCounts: counts
            )
        }

        let tempDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("mangareader-legacy-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: tempDirectory) }

        let stagedURL = tempDirectory.appendingPathComponent("mangareader.db", isDirectory: false)
        try fileManager.copyItem(at: legacyURL, to: stagedURL)
        for suffix in ["-wal", "-shm"] {
            let src = URL(fileURLWithPath: legacyURL.path + suffix)
            if fileManager.fileExists(atPath: src.path) {
                try fileManager.copyItem(at: src, to: URL(fileURLWithPath: stagedURL.path + suffix))
            }
        }

        let prePool = try DatabaseConfigurationFactory.openDatabasePool(
            at: stagedURL,
            readOnly: true,
            encryptionProvider: encryptionProvider,
            label: "legacy-pre-check"
        )
        let preCheck = try Self.runIntegrityCheck(on: prePool)
        guard preCheck.lowercased() == "ok" else {
            throw ProfileDatabaseManagerError.integrityCheckFailed(preCheck)
        }
        let sourceCounts = try Self.fetchTableRowCounts(on: prePool)

        let writePool = try DatabaseConfigurationFactory.openDatabasePool(
            at: stagedURL,
            readOnly: false,
            encryptionProvider: encryptionProvider,
            label: "legacy-migrate"
        )
        try MangaMigrations.profileDatabaseMigrator().migrate(writePool)
        let postCheck = try Self.runIntegrityCheck(on: writePool)
        guard postCheck.lowercased() == "ok" else {
            throw ProfileDatabaseManagerError.integrityCheckFailed(postCheck)
        }
        let destCounts = try Self.fetchTableRowCounts(on: writePool)

        for (table, sourceCount) in sourceCounts {
            let destCount = destCounts[table] ?? 0
            if destCount != sourceCount {
                throw ProfileDatabaseManagerError.rowCountMismatch(
                    table: table,
                    source: sourceCount,
                    destination: destCount
                )
            }
        }

        try fileManager.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try fileManager.copyItem(at: stagedURL, to: destinationURL)
        DatabaseConfigurationFactory.applyFileProtection(to: destinationURL)

        return LegacyMigrationReport(
            copied: true,
            integrityCheckResult: postCheck,
            sourceRowCounts: sourceCounts,
            destinationRowCounts: destCounts
        )
    }

    private static func runIntegrityCheck(on pool: DatabasePool) throws -> String {
        try pool.read { db in
            try String.fetchOne(db, sql: "PRAGMA integrity_check") ?? "error"
        }
    }

    private static func fetchTableRowCounts(on pool: DatabasePool) throws -> [String: Int] {
        try pool.read { db in
            var counts: [String: Int] = [:]
            for table in monitoredTables {
                if try db.tableExists(table) {
                    counts[table] = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \"\(table)\"") ?? 0
                }
            }
            return counts
        }
    }
}
