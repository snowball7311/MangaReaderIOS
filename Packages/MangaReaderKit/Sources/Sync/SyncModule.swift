import Core
import Foundation

/// Default offline-first no-op sync service used until optional Google Drive `appDataFolder` sync is enabled.
public struct DisabledSyncService: SyncServiceProtocol {
    public var isAvailable: Bool { false }

    public init() {}

    public func syncNow() async throws {
        // Intentionally offline-first no-op in Phase 2.
    }
}
