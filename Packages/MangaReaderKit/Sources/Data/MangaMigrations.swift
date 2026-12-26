import Core
import Foundation
import GRDB

public enum MangaMigrations {
    public static func appRegistryMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_create_profiles") { db in
            try db.create(table: "Profiles") { t in
                t.column("id", .text).primaryKey()
                t.column("provider", .text).notNull()
                t.column("externalSubjectId", .text)
                t.column("displayName", .text).notNull()
                t.column("email", .text)
                t.column("bio", .text)
                t.column("avatarPath", .text)
                t.column("storageFolderName", .text).notNull().unique()
                t.column("createdAtUtc", .text).notNull()
                t.column("lastUsedAtUtc", .text).notNull()
            }

            try db.execute(sql: """
                CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_provider_subject
                ON Profiles (provider, externalSubjectId)
                WHERE externalSubjectId IS NOT NULL
                """)

            try db.create(
                index: "idx_profiles_last_used",
                on: "Profiles",
                columns: ["lastUsedAtUtc"]
            )
        }

        return migrator
    }

    public static func profileDatabaseMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_create_mangareader_schema") { db in
            try db.create(table: "Collections") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("description", .text)
                t.column("parentCollectionId", .text)
                    .references("Collections", column: "id", onDelete: .setNull)
                t.column("createdAtUtc", .text).notNull()
                t.column("updatedAtUtc", .text).notNull()
                t.column("deletedAtUtc", .text)
                t.column("lastModifiedByDeviceId", .text).notNull()
                t.column("syncVersion", .integer).notNull().defaults(to: 1)
            }

            try db.create(table: "Series") { t in
                t.column("id", .text).primaryKey()
                t.column("title", .text).notNull()
                t.column("collectionId", .text)
                    .references("Collections", column: "id", onDelete: .setNull)
                t.column("defaultDirection", .text).notNull().defaults(to: ReadingDirection.rtl.rawValue)
                t.column("createdAtUtc", .text).notNull()
                t.column("updatedAtUtc", .text).notNull()
                t.column("deletedAtUtc", .text)
                t.column("lastModifiedByDeviceId", .text).notNull()
                t.column("syncVersion", .integer).notNull().defaults(to: 1)
            }

            try db.create(table: "Volumes") { t in
                t.column("id", .text).primaryKey()
                t.column("seriesId", .text).notNull()
                    .references("Series", column: "id", onDelete: .cascade)
                t.column("title", .text).notNull()
                t.column("displayOrder", .double).notNull()
                t.column("volumeLabel", .text)
                t.column("localBookmarkData", .blob)
                t.column("localPath", .text)
                t.column("fileHash", .text).notNull()
                t.column("format", .text).notNull().defaults(to: DocumentFormat.unknown.rawValue)
                t.column("pageCount", .integer).notNull().defaults(to: 0)
                t.column("needsOrderReview", .boolean).notNull().defaults(to: false)
                t.column("isMissing", .boolean).notNull().defaults(to: false)
                t.column("coverPath", .text)
                t.column("thumbnailPath", .text)
                t.column("updatedAtUtc", .text).notNull()
                t.column("deletedAtUtc", .text)
                t.column("lastModifiedByDeviceId", .text).notNull()
                t.column("syncVersion", .integer).notNull().defaults(to: 1)
            }

            try db.create(table: "ReadingProgress") { t in
                t.column("id", .text).primaryKey()
                t.column("volumeId", .text).notNull().unique()
                    .references("Volumes", column: "id", onDelete: .cascade)
                t.column("lastPageIndex", .integer).notNull().defaults(to: 0)
                t.column("highestPageReached", .integer).notNull().defaults(to: 0)
                t.column("totalPages", .integer).notNull().defaults(to: 0)
                t.column("completionPercent", .double).notNull().defaults(to: 0)
                t.column("isStarted", .boolean).notNull().defaults(to: false)
                t.column("firstValidReadAtUtc", .text)
                t.column("lastReadAtUtc", .text)
                t.column("updatedAtUtc", .text).notNull()
                t.column("deletedAtUtc", .text)
                t.column("lastModifiedByDeviceId", .text).notNull()
                t.column("syncVersion", .integer).notNull().defaults(to: 1)
            }

            try db.create(table: "ReadingEvents") { t in
                t.column("id", .text).primaryKey()
                t.column("volumeId", .text).notNull()
                    .references("Volumes", column: "id", onDelete: .cascade)
                t.column("eventType", .text).notNull()
                t.column("pageIndex", .integer).notNull()
                t.column("occurredAtUtc", .text).notNull()
                t.column("deviceId", .text).notNull()
            }

            try db.create(table: "ReadingSessions") { t in
                t.column("id", .text).primaryKey()
                t.column("volumeId", .text).notNull()
                    .references("Volumes", column: "id", onDelete: .cascade)
                t.column("startedAtUtc", .text).notNull()
                t.column("lastHeartbeatUtc", .text).notNull()
                t.column("endedAtUtc", .text)
                t.column("activeSeconds", .integer).notNull().defaults(to: 0)
                t.column("endReason", .text).notNull().defaults(to: SessionEndReason.active.rawValue)
            }

            try db.create(table: "Preferences") { t in
                t.column("key", .text).primaryKey()
                t.column("value", .text).notNull()
                t.column("scope", .text).notNull().defaults(to: PreferenceScope.deviceLocal.rawValue)
                t.column("updatedAtUtc", .text).notNull()
            }

            try db.create(index: "idx_collections_parent", on: "Collections", columns: ["parentCollectionId"])
            try db.create(index: "idx_collections_deleted", on: "Collections", columns: ["deletedAtUtc"])
            try db.create(index: "idx_series_collection", on: "Series", columns: ["collectionId"])
            try db.create(index: "idx_series_deleted", on: "Series", columns: ["deletedAtUtc"])
            try db.create(index: "idx_volumes_series_display_order", on: "Volumes", columns: ["seriesId", "displayOrder"])
            try db.create(index: "idx_volumes_file_hash", on: "Volumes", columns: ["fileHash"])
            try db.create(index: "idx_volumes_deleted", on: "Volumes", columns: ["deletedAtUtc"])

            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_reading_progress_top5
                ON ReadingProgress (isStarted, deletedAtUtc, lastReadAtUtc DESC)
                """)
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_reading_events_volume_time
                ON ReadingEvents (volumeId, occurredAtUtc DESC)
                """)
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_reading_sessions_volume_started
                ON ReadingSessions (volumeId, startedAtUtc DESC)
                """)
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_reading_sessions_end_reason_heartbeat
                ON ReadingSessions (endReason, lastHeartbeatUtc DESC)
                """)
            try db.create(index: "idx_preferences_scope", on: "Preferences", columns: ["scope"])
        }

        migrator.registerMigration("v2_add_content_fingerprints") { db in
            let cols = try Row.fetchAll(db, sql: "PRAGMA table_info(Volumes)").compactMap { $0["name"] as String? }
            if !cols.contains("contentHash") {
                try db.execute(sql: "ALTER TABLE Volumes ADD COLUMN contentHash TEXT NOT NULL DEFAULT ''")
            }
            if !cols.contains("pageHashesJson") {
                try db.execute(sql: "ALTER TABLE Volumes ADD COLUMN pageHashesJson TEXT")
            }
            if !cols.contains("perceptualHashesJson") {
                try db.execute(sql: "ALTER TABLE Volumes ADD COLUMN perceptualHashesJson TEXT")
            }
            try db.execute(sql: "CREATE INDEX IF NOT EXISTS idx_volumes_content_hash ON Volumes (contentHash)")
        }

        return migrator
    }
}
