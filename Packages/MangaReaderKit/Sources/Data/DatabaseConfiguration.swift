import Core
import Foundation
import GRDB

public struct NoOpDatabaseEncryptionProvider: DatabaseEncryptionProviding, Sendable {
    public var isEncryptionEnabled: Bool { false }

    public init() {}

    public func fetchDatabaseKey() throws -> Data? {
        nil
    }
}

public enum DatabaseConfigurationFactory {
    public static func makeConfiguration(
        readOnly: Bool = false,
        encryptionProvider: (any DatabaseEncryptionProviding)? = nil,
        label: String? = nil
    ) -> Configuration {
        var configuration = Configuration()
        configuration.readonly = readOnly
        configuration.foreignKeysEnabled = true
        configuration.label = label
        configuration.qos = .userInitiated

        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            try db.execute(sql: "PRAGMA busy_timeout = 5000")

            if !readOnly {
                if let keyData = try encryptionProvider?.fetchDatabaseKey(), !keyData.isEmpty {
                    let hexKey = keyData.map { String(format: "%02x", $0) }.joined()
                    try db.execute(sql: "PRAGMA key = \"x'\(hexKey)'\"")
                }
                // SQLite silently keeps "memory" for pure in-memory connections.
                try db.execute(sql: "PRAGMA journal_mode = WAL")
                try db.execute(sql: "PRAGMA synchronous = NORMAL")
            }
        }

        return configuration
    }

    public static func openDatabasePool(
        at databaseURL: URL,
        readOnly: Bool = false,
        encryptionProvider: (any DatabaseEncryptionProviding)? = NoOpDatabaseEncryptionProvider(),
        label: String? = nil
    ) throws -> DatabasePool {
        let directoryURL = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        let configuration = makeConfiguration(
            readOnly: readOnly,
            encryptionProvider: encryptionProvider,
            label: label ?? databaseURL.lastPathComponent
        )
        let pool = try DatabasePool(path: databaseURL.path, configuration: configuration)
        applyFileProtection(to: databaseURL)
        return pool
    }

    public static func openInMemoryQueue(
        encryptionProvider: (any DatabaseEncryptionProviding)? = NoOpDatabaseEncryptionProvider(),
        label: String = "mangareader-in-memory"
    ) throws -> DatabaseQueue {
        let configuration = makeConfiguration(
            readOnly: false,
            encryptionProvider: encryptionProvider,
            label: label
        )
        return try DatabaseQueue(configuration: configuration)
    }

    public static func applyFileProtection(to databaseURL: URL) {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        let fileManager = FileManager.default
        let candidatePaths = [
            databaseURL.path,
            databaseURL.path + "-wal",
            databaseURL.path + "-shm"
        ]
        for path in candidatePaths where fileManager.fileExists(atPath: path) {
            try? fileManager.setAttributes(
                [.protectionKey: FileProtectionType.completeUnlessOpen],
                ofItemAtPath: path
            )
        }
        #endif
    }
}
