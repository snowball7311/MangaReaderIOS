import Auth
import Core
import Data
import Documents
import Foundation
import GRDB
import Network
import Observation
import SwiftUI
import Sync
import UIKit

@MainActor
public enum HapticManager {
    public static func light(enabled: Bool) {
        guard enabled else { return }
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.prepare()
        gen.impactOccurred()
    }

    public static func medium(enabled: Bool) {
        guard enabled else { return }
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.prepare()
        gen.impactOccurred()
    }

    public static func selection(enabled: Bool) {
        guard enabled else { return }
        let gen = UISelectionFeedbackGenerator()
        gen.prepare()
        gen.selectionChanged()
    }

    public static func warning(enabled: Bool) {
        guard enabled else { return }
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(.warning)
    }
}

public enum RootTab: Hashable, Sendable {
    case home
    case library
    case importFiles
    case settings
    case search
}

public enum HomeRoute: Hashable, Sendable {
    case profile
    case stats
    case starredPages
}

public enum AppThemeMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: "Seguir sistema"
        case .light: "Claro"
        case .dark: "Oscuro"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

public enum SettingsFocusTarget: Hashable, Sendable {
    case accountAndProfile
}

// MARK: - CoverMemoryCache (prevents blank frames when reopening the same volume)

@MainActor
public final class CoverMemoryCache {
    private let cache = NSCache<NSString, UIImage>()

    public init(countLimit: Int = 80, totalCostLimit: Int = 48 * 1024 * 1024) {
        cache.countLimit = countLimit
        cache.totalCostLimit = totalCostLimit
    }

    public func image(for path: String?) -> UIImage? {
        guard let path, !path.isEmpty else { return nil }
        if let cached = cache.object(forKey: path as NSString) {
            return cached
        }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let uiImage = UIImage(data: data) else {
            return nil
        }
        let cost = Int(uiImage.size.width * uiImage.size.height * uiImage.scale * uiImage.scale * 4)
        cache.setObject(uiImage, forKey: path as NSString, cost: max(cost, 1))
        return uiImage
    }

    public func remove(path: String?) {
        guard let path else { return }
        cache.removeObject(forKey: path as NSString)
    }

    public func clear() {
        cache.removeAllObjects()
    }
}

// MARK: - ReadingActivityMonitor (15s heartbeat + 2min inactivity pause)

@MainActor
@Observable
public final class ReadingActivityMonitor {
    public private(set) var isTracking: Bool = false
    public private(set) var isPausedDueToInactivity: Bool = false
    public private(set) var currentSessionId: UUID?
    public private(set) var activeSeconds: Int = 0

    private let heartbeatIntervalSeconds: Int = 15
    private let inactivityTimeoutSeconds: TimeInterval = 120
    private var lastInteractionDate: Date = Date()
    private var heartbeatTask: Task<Void, Never>?
    private var sessionRepo: (any ReadingSessionRepository)?

    public init() {}

    public func start(volumeId: UUID, sessionRepo: any ReadingSessionRepository) {
        stop(reason: .switchedVolume)

        let sessionId = UUID()
        let now = Date()
        self.currentSessionId = sessionId
        self.sessionRepo = sessionRepo
        self.activeSeconds = 0
        self.lastInteractionDate = now
        self.isPausedDueToInactivity = false
        self.isTracking = true

        let session = ReadingSession(
            id: sessionId,
            volumeId: volumeId,
            startedAtUtc: now,
            lastHeartbeatUtc: now,
            endedAtUtc: nil,
            activeSeconds: 0,
            endReason: .active
        )
        Task {
            try? await sessionRepo.startSession(session)
        }

        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self else { break }
                await self.tick()
            }
        }
    }

    public func registerUserInteraction() {
        guard isTracking else { return }
        lastInteractionDate = Date()
        if isPausedDueToInactivity {
            isPausedDueToInactivity = false
        }
    }

    public func stop(reason: SessionEndReason) {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        guard isTracking, let sessionId = currentSessionId, let repo = sessionRepo else {
            isTracking = false
            return
        }
        let finalSeconds = activeSeconds
        self.isTracking = false
        self.isPausedDueToInactivity = false
        self.currentSessionId = nil
        self.sessionRepo = nil
        Task {
            try? await repo.endSession(sessionId: sessionId, activeSeconds: finalSeconds, endReason: reason, at: Date())
        }
    }

    private func tick() async {
        guard isTracking, let sessionId = currentSessionId, let repo = sessionRepo else { return }
        let idle = Date().timeIntervalSince(lastInteractionDate)
        if idle >= inactivityTimeoutSeconds {
            isPausedDueToInactivity = true
            return
        }
        isPausedDueToInactivity = false
        activeSeconds += heartbeatIntervalSeconds
        try? await repo.updateHeartbeat(sessionId: sessionId, activeSeconds: activeSeconds, at: Date())
    }
}

// MARK: - AppState

@MainActor
@Observable
public final class AppState {
    // Navigation
    public var selectedTab: RootTab = .home
    public var homePath: [HomeRoute] = []
    public var settingsFocusTarget: SettingsFocusTarget?
    public var activeReaderVolume: Volume?
    public var activeReaderOpeningCover: UIImage?

    // Theme & Comfort
    public var themeMode: AppThemeMode = .system
    public var warmFilterEnabled: Bool = false
    public var warmFilterIntensity: Double = 0.25
    public var warmFilterFadeDurationMs: Int = 250
    public var hapticsEnabled: Bool = true

    // Reading Preferences
    public var autoOpenNextVolume: Bool = false
    public var pageTurnAnimationEnabled: Bool = true
    public var defaultDirection: ReadingDirection = .rtl
    public var controlsAutoHideMs: Int = 3500

    // Sync & Network
    public var autoSyncOnCellular: Bool = false
    public var isOnCellular: Bool = false
    public var isNetworkConnected: Bool = true
    private var pathMonitor: NWPathMonitor?
    private var syncLoopTask: Task<Void, Never>?
    public var dismissedActiveVolumeIds: Set<UUID> = []

    public var isSyncPausedForCellular: Bool {
        currentProfile?.provider == .google && isOnCellular && !autoSyncOnCellular && hasPendingSync
    }

    // Domain Data
    public var currentProfile: UserProfile?
    public var collections: [CollectionItem] = []
    public var seriesList: [Series] = []
    public var volumes: [Volume] = []
    public var activeTop5: [ActiveReadingEntry] = []
    public var progressByVolumeId: [UUID: ReadingProgress] = [:]
    public var statsSummary: ReadingStatsSummary = ReadingStatsSummary(
        totalActiveSeconds: 0,
        totalSessions: 0,
        byCollection: [],
        bySeries: [],
        recentSessions: []
    )
    public var starredPages: [SyncStarredPageDTO] = []

    // UI Status
    public var isLoading: Bool = false
    public var isImporting: Bool = false
    public var isSyncing: Bool = false
    public var hasPendingSync: Bool = false
    public var lastSyncDate: Date? = nil
    public var lastSyncStatusMessage: String? = nil
    public var lastImportReport: ImportBatchReport?
    public var errorAlertMessage: String?

    // Services & Repos
    public let storageRootURL: URL
    public let coverCache = CoverMemoryCache()
    public let imageCache = ImageCacheActor()
    public let activityMonitor = ReadingActivityMonitor()

    public private(set) var dbManager: ProfileDatabaseManager?
    public private(set) var collectionRepo: GRDBCollectionRepository?
    public private(set) var seriesRepo: GRDBSeriesRepository?
    public private(set) var volumeRepo: GRDBVolumeRepository?
    public private(set) var progressRepo: GRDBReadingProgressRepository?
    public private(set) var eventRepo: GRDBReadingEventRepository?
    public private(set) var sessionRepo: GRDBReadingSessionRepository?
    public private(set) var preferencesRepo: GRDBPreferencesRepository?
    public private(set) var statsRepo: GRDBStatsRepository?
    public private(set) var importService: ImportService?
    public private(set) var authService: GoogleAuthService?

    public init() {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        self.storageRootURL = appSupport.appendingPathComponent("MangaReader", isDirectory: true)
        self.hasPendingSync = UserDefaults.standard.bool(forKey: "mangareader.hasPendingSync")
        if let raw = UserDefaults.standard.stringArray(forKey: "mangareader.dismissedActiveVolumeIds") {
            self.dismissedActiveVolumeIds = Set(raw.compactMap(UUID.init(uuidString:)))
        }

        if let config = GoogleAuthConfiguration.fromBundle() {
            self.authService = GoogleAuthService(configuration: config)
        }
        startNetworkMonitor()
        startForegroundSyncLoop()
    }

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasConnected = self.isNetworkConnected
                self.isNetworkConnected = (path.status == .satisfied)
                self.isOnCellular = path.usesInterfaceType(.cellular) && !path.usesInterfaceType(.wifi)
                if !wasConnected && self.isNetworkConnected && self.hasPendingSync {
                    if !self.isOnCellular || self.autoSyncOnCellular {
                        await self.syncWithGoogleDrive(force: false)
                    }
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "mangareader.network.monitor"))
        self.pathMonitor = monitor
    }

    public func startForegroundSyncLoop() {
        syncLoopTask?.cancel()
        syncLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, let self else { break }
                guard self.currentProfile?.provider == .google,
                      self.hasPendingSync,
                      !self.isSyncing,
                      self.isNetworkConnected
                else { continue }
                if self.isOnCellular && !self.autoSyncOnCellular { continue }
                await self.syncWithGoogleDrive(force: false)
            }
        }
    }

    public func stopForegroundSyncLoop() {
        syncLoopTask?.cancel()
        syncLoopTask = nil
    }

    public func markPendingSync() {
        hasPendingSync = true
        UserDefaults.standard.set(true, forKey: "mangareader.hasPendingSync")
    }

    public func clearPendingSync() {
        hasPendingSync = false
        UserDefaults.standard.set(false, forKey: "mangareader.hasPendingSync")
    }

    public func dismissFromContinueReading(_ volumeId: UUID) {
        HapticManager.light(enabled: hapticsEnabled)
        dismissedActiveVolumeIds.insert(volumeId)
        UserDefaults.standard.set(
            dismissedActiveVolumeIds.map(\.uuidString),
            forKey: "mangareader.dismissedActiveVolumeIds"
        )
    }

    // MARK: - Starred Pages (Cloud Synced)

    public var activeStarredPages: [SyncStarredPageDTO] {
        starredPages
            .filter { $0.deletedAtUtc == nil }
            .sorted { $0.updatedAtUtc > $1.updatedAtUtc }
    }

    nonisolated private static func starredPagesStorageKey(for profileId: String) -> String {
        "mangareader.starredPages.\(profileId.lowercased())"
    }

    nonisolated private static func loadStarredPages(for profileId: String) -> [SyncStarredPageDTO] {
        guard let data = UserDefaults.standard.data(forKey: starredPagesStorageKey(for: profileId)) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SyncStarredPageDTO].self, from: data)) ?? []
    }

    nonisolated private static func saveStarredPages(_ items: [SyncStarredPageDTO], for profileId: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(items) {
            UserDefaults.standard.set(data, forKey: starredPagesStorageKey(for: profileId))
        }
    }

    private func starredKey(volume: Volume, pageIndex: Int) -> String {
        let volKey: String
        if !volume.contentHash.isEmpty {
            volKey = "c:\(volume.contentHash.lowercased())"
        } else if !volume.fileHash.isEmpty {
            volKey = "f:\(volume.fileHash.lowercased())"
        } else {
            volKey = "id:\(volume.id.uuidString.lowercased())"
        }
        return "\(volKey)#p\(pageIndex)"
    }

    private func starredKey(for item: SyncStarredPageDTO) -> String {
        let volKey: String
        if let ch = item.contentHash, !ch.isEmpty {
            volKey = "c:\(ch.lowercased())"
        } else if !item.fileHash.isEmpty {
            volKey = "f:\(item.fileHash.lowercased())"
        } else {
            volKey = "id:\(item.volumeId.lowercased())"
        }
        return "\(volKey)#p\(item.pageIndex)"
    }

    public func loadStarredPages() {
        guard let pid = currentProfile?.id.uuidString else {
            starredPages = []
            return
        }
        starredPages = Self.loadStarredPages(for: pid)
    }

    public func isPageStarred(volume: Volume, pageIndex: Int) -> Bool {
        let key = starredKey(volume: volume, pageIndex: pageIndex)
        return starredPages.contains { starredKey(for: $0) == key && $0.deletedAtUtc == nil }
    }

    public func toggleStarredPage(volume: Volume, pageIndex: Int) {
        HapticManager.light(enabled: hapticsEnabled)
        let key = starredKey(volume: volume, pageIndex: pageIndex)
        let now = Date()
        let deviceId = localDeviceId()

        if let idx = starredPages.firstIndex(where: { starredKey(for: $0) == key }) {
            let existing = starredPages[idx]
            let newDeleted: Date? = (existing.deletedAtUtc == nil) ? now : nil
            starredPages[idx] = SyncStarredPageDTO(
                id: existing.id,
                volumeId: volume.id.uuidString.lowercased(),
                fileHash: volume.fileHash.lowercased(),
                contentHash: volume.contentHash.isEmpty ? nil : volume.contentHash.lowercased(),
                seriesTitle: seriesTitle(for: volume),
                volumeLabel: volume.volumeLabel ?? volume.title,
                pageIndex: pageIndex,
                createdAtUtc: existing.createdAtUtc,
                updatedAtUtc: now,
                deletedAtUtc: newDeleted,
                lastModifiedByDeviceId: deviceId,
                syncVersion: existing.syncVersion + 1
            )
        } else {
            starredPages.append(
                SyncStarredPageDTO(
                    id: UUID().uuidString.lowercased(),
                    volumeId: volume.id.uuidString.lowercased(),
                    fileHash: volume.fileHash.lowercased(),
                    contentHash: volume.contentHash.isEmpty ? nil : volume.contentHash.lowercased(),
                    seriesTitle: seriesTitle(for: volume),
                    volumeLabel: volume.volumeLabel ?? volume.title,
                    pageIndex: pageIndex,
                    createdAtUtc: now,
                    updatedAtUtc: now,
                    deletedAtUtc: nil,
                    lastModifiedByDeviceId: deviceId,
                    syncVersion: 1
                )
            )
        }

        if let pid = currentProfile?.id.uuidString {
            Self.saveStarredPages(starredPages, for: pid)
        }
        if currentProfile?.provider == .google {
            markPendingSync()
            Task { await syncWithGoogleDrive(force: false) }
        }
    }

    public func openStarredPages() {
        selectedTab = .home
        homePath = [.starredPages]
    }

    public func bootstrap() async {
        guard dbManager == nil else { return }
        do {
            let manager = try ProfileDatabaseManager(rootDirectoryURL: storageRootURL)
            self.dbManager = manager

            var restoredGoogle: (profile: UserProfile, pool: DatabasePool)? = nil
            if let authService, authService.hasPersistedSession() {
                let profiles = (try? await manager.profileRegistry.fetchAll()) ?? []
                if let lastGoogle = profiles
                    .filter({ $0.provider == .google })
                    .sorted(by: { $0.lastUsedAtUtc > $1.lastUsedAtUtc })
                    .first {
                    if let pool = try? await manager.openProfile(lastGoogle) {
                        restoredGoogle = (lastGoogle, pool)
                    }
                }
            }

            if let restoredGoogle {
                await attachActiveDatabase(profile: restoredGoogle.profile, pool: restoredGoogle.pool)
                _ = try? await sessionRepo?.recoverOrphanedActiveSessions(at: Date())
                await refreshAll()
                await repairCoverPathsIfNeeded()
                Task { [weak self] in
                    await self?.refreshGoogleAvatarIfNeeded()
                    await self?.syncWithGoogleDrive(force: true)
                    await self?.scanDropFolderIfNeeded()
                }
            } else {
                let (profile, pool) = try await manager.switchToGuestProfile()
                await attachActiveDatabase(profile: profile, pool: pool)
                _ = try? await sessionRepo?.recoverOrphanedActiveSessions(at: Date())
                await refreshAll()
                await repairCoverPathsIfNeeded()
                Task { [weak self] in
                    await self?.scanDropFolderIfNeeded()
                }
            }
        } catch {
            await LocalErrorLogger.shared.log("Bootstrap falló: \(error.localizedDescription)", context: "AppState")
            errorAlertMessage = "No se pudo inicializar la base de datos: \(error.localizedDescription)"
        }
    }

    /// Reapunta automáticamente rutas de carátulas, miniaturas y archivos locales
    /// cuando iOS cambia el UUID del contenedor de la app tras una actualización.
    public func repairCoverPathsIfNeeded() async {
        guard let volumeRepo else { return }
        let fm = FileManager.default
        let coversDir = storageRootURL.appendingPathComponent("Covers", isDirectory: true)
        let thumbsDir = storageRootURL.appendingPathComponent("Thumbnails", isDirectory: true)
        let libraryDir = storageRootURL.appendingPathComponent("Library", isDirectory: true)

        var changed = false
        for var vol in volumes {
            var updated = false

            if let oldCover = vol.coverPath, !oldCover.isEmpty, !fm.fileExists(atPath: oldCover) {
                let fileName = URL(fileURLWithPath: oldCover).lastPathComponent
                let candidate = coversDir.appendingPathComponent(fileName)
                if fm.fileExists(atPath: candidate.path) {
                    vol.coverPath = candidate.path
                    updated = true
                }
            }

            if let oldThumb = vol.thumbnailPath, !oldThumb.isEmpty, !fm.fileExists(atPath: oldThumb) {
                let fileName = URL(fileURLWithPath: oldThumb).lastPathComponent
                let candidate = thumbsDir.appendingPathComponent(fileName)
                if fm.fileExists(atPath: candidate.path) {
                    vol.thumbnailPath = candidate.path
                    updated = true
                }
            }

            if let oldLocal = vol.localPath, !oldLocal.isEmpty, !fm.fileExists(atPath: oldLocal) {
                let fileName = URL(fileURLWithPath: oldLocal).lastPathComponent
                let candidate = libraryDir.appendingPathComponent(fileName)
                if fm.fileExists(atPath: candidate.path) {
                    vol.localPath = candidate.path
                    vol.isMissing = false
                    updated = true
                }
            }

            if updated {
                try? await volumeRepo.upsert(vol)
                changed = true
            }
        }

        if changed {
            await refreshAll()
        }
    }

    /// Resuelve la ubicación física real de un tomo en este iPhone (incluyendo
    /// bookmarks con security-scope de Archivos / iCloud Drive y cambios de UUID del contenedor)
    /// y devuelve su ruta estandarizada y tamaño real en bytes, o `nil` si solo existe el registro sincronizado.
    public func resolveLocalFileInfo(for volume: Volume) -> (path: String, bytes: Int64)? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let bookmark = volume.localBookmarkData {
            var isStale = false
            if let resolved = try? URL(
                resolvingBookmarkData: bookmark,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                candidates.append(resolved)
            }
        }

        if let path = volume.localPath, !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            candidates.append(url)
            let libraryFallback = storageRootURL
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent(url.lastPathComponent)
            candidates.append(libraryFallback)
        }

        let ext = volume.format.rawValue.lowercased()
        let uuidFallback = storageRootURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("\(volume.id.uuidString.lowercased()).\(ext)")
        candidates.append(uuidFallback)

        var seen = Set<String>()
        for url in candidates {
            let normalized = url.standardizedFileURL.path
            guard seen.insert(normalized).inserted else { continue }

            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

            guard fm.fileExists(atPath: url.path) else { continue }

            let sizeFromResource = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
            let sizeFromAttrs = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value
            let bytes = sizeFromResource ?? sizeFromAttrs ?? 0
            return (normalized, bytes)
        }

        return nil
    }

    public func localFileSizeBytes(for volume: Volume) -> Int64 {
        resolveLocalFileInfo(for: volume)?.bytes ?? 0
    }

    public func scanDropFolderIfNeeded() async {
        guard let importService else { return }
        await importService.ensureDropFolderExists()
        let report = await importService.scanDropFolder(defaultDirection: defaultDirection)
        let importedOrLinked = report.results.filter { !$0.isDuplicate && $0.possibleMatchMessage == nil }
        if !importedOrLinked.isEmpty {
            await refreshAll()
            if currentProfile?.provider == .google {
                await syncWithGoogleDrive(force: true)
            }
        }
    }

    private func attachActiveDatabase(profile: UserProfile, pool: DatabasePool) async {
        self.currentProfile = profile
        let cRepo = GRDBCollectionRepository(dbWriter: pool)
        let sRepo = GRDBSeriesRepository(dbWriter: pool)
        let vRepo = GRDBVolumeRepository(dbWriter: pool)
        let pRepo = GRDBReadingProgressRepository(dbWriter: pool)
        let eRepo = GRDBReadingEventRepository(dbWriter: pool)
        let sessRepo = GRDBReadingSessionRepository(dbWriter: pool)
        let prefRepo = GRDBPreferencesRepository(dbWriter: pool)
        let stRepo = GRDBStatsRepository(dbWriter: pool)

        self.collectionRepo = cRepo
        self.seriesRepo = sRepo
        self.volumeRepo = vRepo
        self.progressRepo = pRepo
        self.eventRepo = eRepo
        self.sessionRepo = sessRepo
        self.preferencesRepo = prefRepo
        self.statsRepo = stRepo
        self.importService = ImportService(
            volumeRepo: vRepo,
            seriesRepo: sRepo,
            collectionRepo: cRepo,
            storageRootURL: storageRootURL
        )

        await loadPreferences()
    }

    public func refreshAll() async {
        guard let collectionRepo, let seriesRepo, let volumeRepo, let progressRepo, let statsRepo else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            collections = try await collectionRepo.fetchAll(includeDeleted: false)
            seriesList = try await seriesRepo.fetchAll(collectionId: nil, includeDeleted: false)

            var allVolumes: [Volume] = []
            for series in seriesList {
                let vols = try await volumeRepo.fetchBySeries(seriesId: series.id, includeDeleted: false)
                allVolumes.append(contentsOf: vols)
            }
            volumes = allVolumes

            var progressMap: [UUID: ReadingProgress] = [:]
            for vol in allVolumes {
                if let p = try await progressRepo.fetch(volumeId: vol.id) {
                    progressMap[vol.id] = p
                }
            }
            progressByVolumeId = progressMap

            activeTop5 = try await progressRepo.fetchActiveTop(limit: 5)
            statsSummary = try await statsRepo.fetchSummary(recentSessionsLimit: 100_000)
            loadStarredPages()
        } catch {
            await LocalErrorLogger.shared.log(error.localizedDescription, context: "AppState.refreshAll")
            errorAlertMessage = "No se pudieron actualizar los datos: \(error.localizedDescription)"
        }
    }

    // MARK: Navigation

    public func resetHomeAndSelect() {
        homePath.removeAll()
        selectedTab = .home
    }

    public func openProfile() {
        selectedTab = .home
        homePath = [.profile]
    }

    public func openStats() {
        selectedTab = .home
        homePath = [.stats]
    }

    public func openAccountSettings() {
        settingsFocusTarget = .accountAndProfile
        selectedTab = .settings
    }

    public func openReader(for volume: Volume) {
        activeReaderOpeningCover = coverCache.image(for: volume.coverPath ?? volume.thumbnailPath)
        activeReaderVolume = volume
    }

    public func closeReader() {
        HapticManager.light(enabled: hapticsEnabled)
        activityMonitor.stop(reason: .closed)
        withAnimation(.easeOut(duration: 0.24)) {
            activeReaderVolume = nil
            activeReaderOpeningCover = nil
        }
        if currentProfile?.provider == .google {
            markPendingSync()
        }
        Task { [weak self] in
            guard let self else { return }
            await self.refreshAll()
            if self.currentProfile?.provider == .google {
                await self.syncWithGoogleDrive(force: true)
            }
        }
    }

    // MARK: Preferences

    private func loadPreferences() async {
        guard let preferencesRepo else { return }
        guard let entries = try? await preferencesRepo.fetchAll() else { return }
        for entry in entries {
            switch entry.key {
            case "themeMode":
                if let mode = AppThemeMode(rawValue: entry.value) { themeMode = mode }
            case "warmFilterEnabled":
                warmFilterEnabled = (entry.value == "true")
            case "warmFilterIntensity":
                if let val = Double(entry.value) { warmFilterIntensity = min(max(val, 0), 1) }
            case "warmFilterFadeDurationMs":
                if let val = Int(entry.value) { warmFilterFadeDurationMs = min(max((val / 50) * 50, 0), 1000) }
            case "hapticsEnabled":
                hapticsEnabled = (entry.value != "false")
            case "autoSyncOnCellular":
                autoSyncOnCellular = (entry.value == "true")
            case "autoOpenNextVolume":
                autoOpenNextVolume = (entry.value == "true")
            case "controlsAutoHideMs":
                if let val = Int(entry.value) { controlsAutoHideMs = min(max(val, 0), 10000) }
            case "pageTurnAnimationEnabled":
                pageTurnAnimationEnabled = (entry.value == "true")
            case "defaultDirection":
                if let dir = ReadingDirection(rawValue: entry.value) { defaultDirection = dir }
            default:
                break
            }
        }
    }

    public func savePreference(key: String, value: String, scope: PreferenceScope = .deviceLocal) {
        guard let preferencesRepo else { return }
        Task {
            try? await preferencesRepo.set(PreferenceEntry(key: key, value: value, scope: scope))
        }
    }

    // MARK: Scene Phase & OAuth URL

    public func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .inactive, .background:
            activityMonitor.stop(reason: .closed)
            stopForegroundSyncLoop()
            if currentProfile?.provider == .google {
                markPendingSync()
            }
        case .active:
            activityMonitor.registerUserInteraction()
            startForegroundSyncLoop()
            Task { [weak self] in
                await self?.scanDropFolderIfNeeded()
                if self?.currentProfile?.provider == .google {
                    await self?.syncWithGoogleDrive(force: false)
                }
            }
        @unknown default:
            break
        }
    }

    public func handleOpenURL(_ url: URL) {
        authService?.handleCallback(url: url)
    }

    // MARK: Profile & Auth

    public func updateLocalProfile(displayName: String, bio: String, avatarPath: String?) async {
        guard var profile = currentProfile, let dbManager else { return }
        profile.displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        if let avatarPath { profile.avatarPath = avatarPath }
        profile.lastUsedAtUtc = Date()
        do {
            try await dbManager.profileRegistry.upsert(profile)
            self.currentProfile = profile
        } catch {
            errorAlertMessage = "No se pudo guardar el perfil: \(error.localizedDescription)"
        }
    }

    public func signInWithGoogle() async {
        guard let authService, let dbManager else {
            errorAlertMessage = "Falta configurar GOOGLE_CLIENT_ID en Config/Local.xcconfig."
            return
        }
        do {
            let result = try await authService.signIn()
            activityMonitor.stop(reason: .signedOut)
            coverCache.clear()
            let (profile, pool) = try await dbManager.switchToGoogleProfile(
                externalSubjectId: result.subjectId,
                displayName: result.displayName,
                email: result.email,
                avatarPath: nil
            )
            await attachActiveDatabase(profile: profile, pool: pool)
            if let avatarURL = result.avatarURL {
                await downloadAndCacheGoogleAvatar(from: avatarURL, for: profile)
            }
            await refreshAll()
            await syncWithGoogleDrive(force: true)
        } catch {
            await LocalErrorLogger.shared.log("Google Sign-In error: \(error.localizedDescription)", context: "Auth")
            errorAlertMessage = error.localizedDescription
        }
    }

    public func signOutGoogle() async {
        guard let dbManager else { return }
        activityMonitor.stop(reason: .signedOut)
        authService?.signOut()
        coverCache.clear()
        lastSyncDate = nil
        lastSyncStatusMessage = nil
        hasPendingSync = false
        do {
            let (profile, pool) = try await dbManager.switchToGuestProfile()
            await attachActiveDatabase(profile: profile, pool: pool)
            await refreshAll()
        } catch {
            errorAlertMessage = "No se pudo volver al perfil Invitado: \(error.localizedDescription)"
        }
    }

    // MARK: - Google Avatar Cache

    private func refreshGoogleAvatarIfNeeded() async {
        guard let profile = currentProfile, profile.provider == .google, let authService else { return }
        if let existing = profile.avatarPath, FileManager.default.fileExists(atPath: existing) {
            return
        }
        guard let info = await authService.refreshUserProfile(), let url = info.avatarURL else { return }
        await downloadAndCacheGoogleAvatar(from: url, for: profile)
    }

    private func downloadAndCacheGoogleAvatar(from url: URL, for profile: UserProfile) async {
        guard let dbManager else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty,
                  UIImage(data: data) != nil
            else { return }

            let avatarsDir = storageRootURL
                .appendingPathComponent("profiles", isDirectory: true)
                .appendingPathComponent(profile.storageFolderName, isDirectory: true)
            try FileManager.default.createDirectory(at: avatarsDir, withIntermediateDirectories: true)
            let targetURL = avatarsDir.appendingPathComponent("google_avatar.jpg")
            try data.write(to: targetURL, options: [.atomic])

            var updated = profile
            updated.avatarPath = targetURL.path
            updated.lastUsedAtUtc = Date()
            try await dbManager.profileRegistry.upsert(updated)
            if currentProfile?.id == updated.id {
                currentProfile = updated
            }
        } catch {
            await LocalErrorLogger.shared.log("No se pudo cachear la foto de Google: \(error.localizedDescription)", context: "Avatar")
        }
    }

    // MARK: - Cross-Platform Google Drive appDataFolder Sync

    private static let deviceIdDefaultsKey = "mangareader.deviceId"

    private func localDeviceId() -> String {
        if let existing = UserDefaults.standard.string(forKey: Self.deviceIdDefaultsKey), !existing.isEmpty {
            return existing
        }
        let generated = UUID().uuidString.lowercased()
        UserDefaults.standard.set(generated, forKey: Self.deviceIdDefaultsKey)
        return generated
    }

    public func syncWithGoogleDrive(force: Bool = false) async {
        guard !isSyncing,
              let profile = currentProfile,
              profile.provider == .google,
              let authService,
              let dbManager,
              let pool = await dbManager.currentDatabase()
        else { return }

        if !force && !hasPendingSync, let last = lastSyncDate, Date().timeIntervalSince(last) < 120 {
            return
        }

        isSyncing = true
        defer { isSyncing = false }

        let deviceId = localDeviceId()
        let profileId = currentProfile?.id.uuidString ?? "guest"
        let service = GoogleDriveSyncService(
            accessTokenProvider: { await authService.validAccessToken() },
            localSnapshotProvider: {
                try await Self.buildSyncSnapshot(from: pool, deviceId: deviceId, profileId: profileId)
            },
            applyMergedSnapshot: { merged in
                try await Self.applyMergedSnapshot(merged, to: pool, profileId: profileId)
            }
        )

        do {
            try await service.syncNow()
            lastSyncDate = Date()
            hasPendingSync = false
            lastSyncStatusMessage = "Sincronizado con Google Drive."
            await refreshAll()
        } catch {
            hasPendingSync = true
            lastSyncStatusMessage = "Sin conexión o error al sincronizar; se reintentará automáticamente."
            await LocalErrorLogger.shared.log("Sync error: \(error.localizedDescription)", context: "Sync")
        }
    }

    private static func buildSyncSnapshot(from pool: DatabasePool, deviceId: String, profileId: String) async throws -> SyncPayloadV1 {
        try await pool.read { db in
            let colRows = try Row.fetchAll(db, sql: "SELECT * FROM Collections")
            let collections: [SyncCollectionDTO] = colRows.compactMap { row in
                guard let idStr: String = row["id"], let id = UUID(uuidString: idStr) else { return nil }
                let item = CollectionItem(
                    id: id,
                    name: row["name"] ?? "",
                    description: row["description"],
                    parentCollectionId: (row["parentCollectionId"] as String?).flatMap(UUID.init(uuidString:)),
                    createdAtUtc: parseISODate(row["createdAtUtc"]) ?? Date(),
                    sync: SyncMetadata(
                        updatedAtUtc: parseISODate(row["updatedAtUtc"]) ?? Date(),
                        deletedAtUtc: parseISODate(row["deletedAtUtc"]),
                        lastModifiedByDeviceId: row["lastModifiedByDeviceId"] ?? deviceId,
                        syncVersion: row["syncVersion"] ?? 1
                    )
                )
                return SyncCollectionDTO(from: item)
            }

            let seriesRows = try Row.fetchAll(db, sql: "SELECT * FROM Series")
            let series: [SyncSeriesDTO] = seriesRows.compactMap { row in
                guard let idStr: String = row["id"], let id = UUID(uuidString: idStr) else { return nil }
                let dir = ReadingDirection(rawValue: row["defaultDirection"] ?? "RTL") ?? .rtl
                let item = Series(
                    id: id,
                    title: row["title"] ?? "",
                    collectionId: (row["collectionId"] as String?).flatMap(UUID.init(uuidString:)),
                    defaultDirection: dir,
                    createdAtUtc: parseISODate(row["createdAtUtc"]) ?? Date(),
                    sync: SyncMetadata(
                        updatedAtUtc: parseISODate(row["updatedAtUtc"]) ?? Date(),
                        deletedAtUtc: parseISODate(row["deletedAtUtc"]),
                        lastModifiedByDeviceId: row["lastModifiedByDeviceId"] ?? deviceId,
                        syncVersion: row["syncVersion"] ?? 1
                    )
                )
                return SyncSeriesDTO(from: item)
            }

            let volumeRows = try Row.fetchAll(db, sql: "SELECT * FROM Volumes")
            var hashByVolumeId: [String: String] = [:]
            var contentHashByVolumeId: [String: String] = [:]
            let volumes: [SyncVolumeDTO] = volumeRows.compactMap { row in
                guard let idStr: String = row["id"], let id = UUID(uuidString: idStr),
                      let sStr: String = row["seriesId"], let sId = UUID(uuidString: sStr) else { return nil }
                let fileHash = ((row["fileHash"] as String?) ?? "").lowercased()
                let contentHash = ((row["contentHash"] as String?) ?? "").lowercased()
                hashByVolumeId[idStr.lowercased()] = fileHash
                contentHashByVolumeId[idStr.lowercased()] = contentHash
                let item = Volume(
                    id: id,
                    seriesId: sId,
                    title: row["title"] ?? "",
                    displayOrder: row["displayOrder"] ?? 0,
                    volumeLabel: row["volumeLabel"],
                    fileHash: fileHash,
                    contentHash: contentHash,
                    pageHashesJson: row["pageHashesJson"],
                    perceptualHashesJson: row["perceptualHashesJson"],
                    format: DocumentFormat(rawValue: row["format"] ?? "UNKNOWN") ?? .unknown,
                    pageCount: row["pageCount"] ?? 0,
                    needsOrderReview: row["needsOrderReview"] ?? false,
                    isMissing: row["isMissing"] ?? false,
                    sync: SyncMetadata(
                        updatedAtUtc: parseISODate(row["updatedAtUtc"]) ?? Date(),
                        deletedAtUtc: parseISODate(row["deletedAtUtc"]),
                        lastModifiedByDeviceId: row["lastModifiedByDeviceId"] ?? deviceId,
                        syncVersion: row["syncVersion"] ?? 1
                    )
                )
                return SyncVolumeDTO(from: item)
            }

            let progressRows = try Row.fetchAll(db, sql: "SELECT * FROM ReadingProgress")
            let progress: [SyncReadingProgressDTO] = progressRows.compactMap { row in
                guard let idStr: String = row["id"], let id = UUID(uuidString: idStr),
                      let vStr: String = row["volumeId"], let vId = UUID(uuidString: vStr) else { return nil }
                let hash = hashByVolumeId[vStr.lowercased()] ?? ""
                let ch = contentHashByVolumeId[vStr.lowercased()] ?? ""
                let item = ReadingProgress(
                    id: id,
                    volumeId: vId,
                    lastPageIndex: row["lastPageIndex"] ?? 0,
                    highestPageReached: row["highestPageReached"] ?? 0,
                    totalPages: row["totalPages"] ?? 0,
                    completionPercent: row["completionPercent"] ?? 0,
                    isStarted: row["isStarted"] ?? false,
                    firstValidReadAtUtc: parseISODate(row["firstValidReadAtUtc"]),
                    lastReadAtUtc: parseISODate(row["lastReadAtUtc"]),
                    sync: SyncMetadata(
                        updatedAtUtc: parseISODate(row["updatedAtUtc"]) ?? Date(),
                        deletedAtUtc: parseISODate(row["deletedAtUtc"]),
                        lastModifiedByDeviceId: row["lastModifiedByDeviceId"] ?? deviceId,
                        syncVersion: row["syncVersion"] ?? 1
                    )
                )
                return SyncReadingProgressDTO(from: item, fileHash: hash, contentHash: ch)
            }

            let sessionRows = try Row.fetchAll(db, sql: "SELECT * FROM ReadingSessions")
            let sessions: [SyncReadingSessionDTO] = sessionRows.compactMap { row in
                guard let idStr: String = row["id"], let id = UUID(uuidString: idStr),
                      let vStr: String = row["volumeId"], let vId = UUID(uuidString: vStr) else { return nil }
                let hash = hashByVolumeId[vStr.lowercased()] ?? ""
                let ch = contentHashByVolumeId[vStr.lowercased()] ?? ""
                let item = ReadingSession(
                    id: id,
                    volumeId: vId,
                    startedAtUtc: parseISODate(row["startedAtUtc"]) ?? Date(),
                    lastHeartbeatUtc: parseISODate(row["lastHeartbeatUtc"]) ?? Date(),
                    endedAtUtc: parseISODate(row["endedAtUtc"]),
                    activeSeconds: row["activeSeconds"] ?? 0,
                    endReason: SessionEndReason(rawValue: row["endReason"] ?? "Closed") ?? .closed
                )
                return SyncReadingSessionDTO(from: item, fileHash: hash, contentHash: ch)
            }

            return SyncPayloadV1(
                schemaVersion: 1,
                deviceId: deviceId,
                generatedAtUtc: Date(),
                collections: collections,
                series: series,
                volumes: volumes,
                progress: progress,
                sessions: sessions,
                starredPages: Self.loadStarredPages(for: profileId)
            )
        }
    }

    private static func applyMergedSnapshot(_ merged: SyncPayloadV1, to pool: DatabasePool, profileId: String) async throws {
        Self.saveStarredPages(merged.starredPages, for: profileId)
        try await pool.write { db in
            for c in merged.collections {
                try db.execute(sql: """
                    INSERT INTO Collections (id, name, description, parentCollectionId, createdAtUtc, updatedAtUtc, deletedAtUtc, lastModifiedByDeviceId, syncVersion)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name,
                        description = excluded.description,
                        parentCollectionId = excluded.parentCollectionId,
                        updatedAtUtc = excluded.updatedAtUtc,
                        deletedAtUtc = excluded.deletedAtUtc,
                        lastModifiedByDeviceId = excluded.lastModifiedByDeviceId,
                        syncVersion = excluded.syncVersion
                    WHERE excluded.updatedAtUtc >= Collections.updatedAtUtc
                    """,
                    arguments: [
                        c.id.lowercased(), c.name, c.description, c.parentCollectionId?.lowercased(),
                        formatISODate(c.createdAtUtc), formatISODate(c.updatedAtUtc),
                        c.deletedAtUtc.map(formatISODate), c.lastModifiedByDeviceId, c.syncVersion
                    ]
                )
            }

            for s in merged.series {
                try db.execute(sql: """
                    INSERT INTO Series (id, title, collectionId, defaultDirection, createdAtUtc, updatedAtUtc, deletedAtUtc, lastModifiedByDeviceId, syncVersion)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        title = excluded.title,
                        collectionId = excluded.collectionId,
                        defaultDirection = excluded.defaultDirection,
                        updatedAtUtc = excluded.updatedAtUtc,
                        deletedAtUtc = excluded.deletedAtUtc,
                        lastModifiedByDeviceId = excluded.lastModifiedByDeviceId,
                        syncVersion = excluded.syncVersion
                    WHERE excluded.updatedAtUtc >= Series.updatedAtUtc
                    """,
                    arguments: [
                        s.id.lowercased(), s.title, s.collectionId?.lowercased(), s.defaultDirection,
                        formatISODate(s.createdAtUtc), formatISODate(s.updatedAtUtc),
                        s.deletedAtUtc.map(formatISODate), s.lastModifiedByDeviceId, s.syncVersion
                    ]
                )
            }

            var volumeIdByContentHash: [String: String] = [:]
            var volumeIdByHash: [String: String] = [:]
            var volumeIdByRemoteId: [String: String] = [:]
            let existingVols = try Row.fetchAll(db, sql: "SELECT id, fileHash, contentHash FROM Volumes")
            for row in existingVols {
                if let id: String = row["id"] {
                    let h = ((row["fileHash"] as String?) ?? "").lowercased()
                    let ch = ((row["contentHash"] as String?) ?? "").lowercased()
                    volumeIdByRemoteId[id.lowercased()] = id
                    if !h.isEmpty { volumeIdByHash[h] = id }
                    if !ch.isEmpty { volumeIdByContentHash[ch] = id }
                }
            }

            for v in merged.volumes {
                let hashKey = v.fileHash.lowercased()
                let contentKey = (v.contentHash ?? "").lowercased()
                let pHashesJson: String?
                if let arr = v.perceptualHashes, !arr.isEmpty,
                   let data = try? JSONEncoder().encode(arr) {
                    pHashesJson = String(data: data, encoding: .utf8)
                } else {
                    pHashesJson = nil
                }

                let targetId = (!contentKey.isEmpty ? volumeIdByContentHash[contentKey] : nil)
                    ?? (!hashKey.isEmpty ? volumeIdByHash[hashKey] : nil)
                    ?? volumeIdByRemoteId[v.id.lowercased()]

                if let existingId = targetId {
                    try db.execute(sql: """
                        UPDATE Volumes SET
                            title = CASE WHEN updatedAtUtc <= ? THEN ? ELSE title END,
                            displayOrder = CASE WHEN updatedAtUtc <= ? THEN ? ELSE displayOrder END,
                            volumeLabel = CASE WHEN updatedAtUtc <= ? THEN ? ELSE volumeLabel END,
                            contentHash = CASE WHEN ? != '' AND contentHash = '' THEN ? ELSE contentHash END,
                            perceptualHashesJson = COALESCE(perceptualHashesJson, ?),
                            format = CASE WHEN updatedAtUtc <= ? THEN ? ELSE format END,
                            pageCount = CASE WHEN ? > 0 AND pageCount = 0 THEN ? WHEN updatedAtUtc <= ? THEN ? ELSE pageCount END,
                            needsOrderReview = CASE WHEN updatedAtUtc <= ? THEN ? ELSE needsOrderReview END,
                            updatedAtUtc = CASE WHEN updatedAtUtc <= ? THEN ? ELSE updatedAtUtc END,
                            deletedAtUtc = CASE WHEN updatedAtUtc <= ? THEN ? ELSE deletedAtUtc END,
                            lastModifiedByDeviceId = CASE WHEN updatedAtUtc <= ? THEN ? ELSE lastModifiedByDeviceId END,
                            syncVersion = CASE WHEN updatedAtUtc <= ? THEN ? ELSE syncVersion END
                        WHERE id = ?
                        """,
                        arguments: [
                            formatISODate(v.updatedAtUtc), v.title,
                            formatISODate(v.updatedAtUtc), v.displayOrder,
                            formatISODate(v.updatedAtUtc), v.volumeLabel,
                            contentKey, contentKey,
                            pHashesJson,
                            formatISODate(v.updatedAtUtc), v.format,
                            v.pageCount, v.pageCount, formatISODate(v.updatedAtUtc), v.pageCount,
                            formatISODate(v.updatedAtUtc), v.needsOrderReview,
                            formatISODate(v.updatedAtUtc), formatISODate(v.updatedAtUtc),
                            formatISODate(v.updatedAtUtc), v.deletedAtUtc.map(formatISODate),
                            formatISODate(v.updatedAtUtc), v.lastModifiedByDeviceId,
                            formatISODate(v.updatedAtUtc), v.syncVersion,
                            existingId
                        ]
                    )
                    volumeIdByRemoteId[v.id.lowercased()] = existingId
                    if !hashKey.isEmpty { volumeIdByHash[hashKey] = existingId }
                    if !contentKey.isEmpty { volumeIdByContentHash[contentKey] = existingId }
                } else {
                    let newId = v.id.lowercased()
                    try db.execute(sql: """
                        INSERT INTO Volumes (id, seriesId, title, displayOrder, volumeLabel, fileHash, contentHash, perceptualHashesJson, format, pageCount, needsOrderReview, isMissing, updatedAtUtc, deletedAtUtc, lastModifiedByDeviceId, syncVersion)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?)
                        """,
                        arguments: [
                            newId, v.seriesId.lowercased(), v.title, v.displayOrder, v.volumeLabel,
                            hashKey, contentKey, pHashesJson, v.format, v.pageCount, v.needsOrderReview,
                            formatISODate(v.updatedAtUtc), v.deletedAtUtc.map(formatISODate),
                            v.lastModifiedByDeviceId, v.syncVersion
                        ]
                    )
                    volumeIdByRemoteId[v.id.lowercased()] = newId
                    if !hashKey.isEmpty { volumeIdByHash[hashKey] = newId }
                    if !contentKey.isEmpty { volumeIdByContentHash[contentKey] = newId }
                }
            }

            for p in merged.progress {
                let hashKey = p.fileHash.lowercased()
                let contentKey = (p.contentHash ?? "").lowercased()
                guard let localVolId = (!contentKey.isEmpty ? volumeIdByContentHash[contentKey] : nil)
                    ?? (!hashKey.isEmpty ? volumeIdByHash[hashKey] : nil)
                    ?? volumeIdByRemoteId[p.volumeId.lowercased()] else {
                    continue
                }
                try db.execute(sql: """
                    INSERT INTO ReadingProgress (id, volumeId, lastPageIndex, highestPageReached, totalPages, completionPercent, isStarted, firstValidReadAtUtc, lastReadAtUtc, updatedAtUtc, deletedAtUtc, lastModifiedByDeviceId, syncVersion)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(volumeId) DO UPDATE SET
                        lastPageIndex = excluded.lastPageIndex,
                        highestPageReached = MAX(ReadingProgress.highestPageReached, excluded.highestPageReached),
                        totalPages = CASE WHEN excluded.totalPages > 0 THEN excluded.totalPages ELSE ReadingProgress.totalPages END,
                        completionPercent = excluded.completionPercent,
                        isStarted = CASE WHEN excluded.isStarted = 1 OR ReadingProgress.isStarted = 1 THEN 1 ELSE 0 END,
                        firstValidReadAtUtc = COALESCE(ReadingProgress.firstValidReadAtUtc, excluded.firstValidReadAtUtc),
                        lastReadAtUtc = excluded.lastReadAtUtc,
                        updatedAtUtc = excluded.updatedAtUtc,
                        deletedAtUtc = excluded.deletedAtUtc,
                        lastModifiedByDeviceId = excluded.lastModifiedByDeviceId,
                        syncVersion = excluded.syncVersion
                    WHERE excluded.updatedAtUtc >= ReadingProgress.updatedAtUtc
                    """,
                    arguments: [
                        p.id.lowercased(), localVolId, p.lastPageIndex, p.highestPageReached,
                        p.totalPages, p.completionPercent, p.isStarted,
                        p.firstValidReadAtUtc.map(formatISODate), p.lastReadAtUtc.map(formatISODate),
                        formatISODate(p.updatedAtUtc), p.deletedAtUtc.map(formatISODate),
                        p.lastModifiedByDeviceId, p.syncVersion
                    ]
                )
            }

            for sess in merged.sessions {
                let hashKey = sess.fileHash.lowercased()
                let contentKey = (sess.contentHash ?? "").lowercased()
                guard let localVolId = (!contentKey.isEmpty ? volumeIdByContentHash[contentKey] : nil)
                    ?? (!hashKey.isEmpty ? volumeIdByHash[hashKey] : nil)
                    ?? volumeIdByRemoteId[sess.volumeId.lowercased()] else {
                    continue
                }
                try db.execute(sql: """
                    INSERT INTO ReadingSessions (id, volumeId, startedAtUtc, lastHeartbeatUtc, endedAtUtc, activeSeconds, endReason)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        lastHeartbeatUtc = excluded.lastHeartbeatUtc,
                        endedAtUtc = COALESCE(excluded.endedAtUtc, ReadingSessions.endedAtUtc),
                        activeSeconds = MAX(ReadingSessions.activeSeconds, excluded.activeSeconds),
                        endReason = excluded.endReason
                    WHERE excluded.activeSeconds >= ReadingSessions.activeSeconds
                    """,
                    arguments: [
                        sess.id.lowercased(), localVolId,
                        formatISODate(sess.startedAtUtc), formatISODate(sess.lastHeartbeatUtc),
                        sess.endedAtUtc.map(formatISODate), sess.activeSeconds, sess.endReason
                    ]
                )
            }
        }
    }

    nonisolated private static func formatISODate(_ date: Date) -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt.string(from: date)
    }

    nonisolated private static func parseISODate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fractional.date(from: raw) { return d }
        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        return basic.date(from: raw)
    }

    // MARK: Collections, Volumes & Import

    public func createCollection(name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let collectionRepo else { return }
        try? await collectionRepo.upsert(CollectionItem(name: trimmed))
        await refreshAll()
    }

    public func deleteCollection(_ item: CollectionItem) async {
        guard let collectionRepo else { return }
        try? await collectionRepo.softDelete(id: item.id, at: Date(), deviceId: "local-device")
        await refreshAll()
    }

    public func assignVolume(_ volume: Volume, toCollectionId collectionId: UUID?) async {
        guard let seriesRepo, var series = seriesList.first(where: { $0.id == volume.seriesId }) else { return }
        series.collectionId = collectionId
        series.sync.updatedAtUtc = Date()
        series.sync.syncVersion += 1
        try? await seriesRepo.upsert(series)
        await refreshAll()
    }

    public func updateVolumeOrder(_ volume: Volume, newOrder: Double, label: String?) async {
        guard let volumeRepo else { return }
        try? await volumeRepo.updateDisplayOrder(id: volume.id, newOrder: newOrder, label: label, needsOrderReview: false, deviceId: "local-device")
        await refreshAll()
    }

    public func copyToManagedLibrary(_ volume: Volume) async {
        guard let importService else { return }
        do {
            _ = try await importService.copyToManagedLibrary(volume: volume)
            await refreshAll()
        } catch {
            errorAlertMessage = "No se pudo copiar a la biblioteca administrada: \(error.localizedDescription)"
        }
    }

    public func relinkVolume(_ volume: Volume, newURL: URL) async {
        guard let importService else { return }
        do {
            _ = try await importService.relinkVolume(volume, newURL: newURL)
            await refreshAll()
        } catch {
            errorAlertMessage = "No se pudo reubicar el archivo: \(error.localizedDescription)"
        }
    }

    public func deleteVolume(_ volume: Volume) async {
        guard let volumeRepo else { return }
        try? await volumeRepo.softDelete(id: volume.id, at: Date(), deviceId: "local-device")
        coverCache.remove(path: volume.coverPath)
        coverCache.remove(path: volume.thumbnailPath)
        await refreshAll()
    }

    public func importURLs(_ urls: [URL], targetCollectionId: UUID?, includeSubfolders: Bool) async {
        guard let importService, !urls.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }
        let report = await importService.importURLs(
            urls,
            targetCollectionId: targetCollectionId,
            defaultDirection: defaultDirection,
            includeSubfolders: includeSubfolders
        )
        lastImportReport = report
        await refreshAll()
    }

    public func seriesTitle(for volume: Volume) -> String {
        seriesList.first(where: { $0.id == volume.seriesId })?.title ?? volume.title
    }

    public func seriesDirection(for volume: Volume) -> ReadingDirection {
        defaultDirection
    }

    public var continueReadingEntries: [ActiveReadingEntry] {
        volumes.compactMap { vol -> ActiveReadingEntry? in
            guard !dismissedActiveVolumeIds.contains(vol.id),
                  let p = progressByVolumeId[vol.id],
                  p.isStarted,
                  (p.lastPageIndex >= 1 || p.highestPageReached >= 1),
                  p.completionPercent < 99.5
            else { return nil }
            return ActiveReadingEntry(volume: vol, seriesTitle: seriesTitle(for: vol), progress: p)
        }
        .sorted { ($0.progress.lastReadAtUtc ?? .distantPast) > ($1.progress.lastReadAtUtc ?? .distantPast) }
    }

    public var completedEntries: [ActiveReadingEntry] {
        volumes.compactMap { vol -> ActiveReadingEntry? in
            guard let p = progressByVolumeId[vol.id],
                  p.completionPercent >= 99.5
            else { return nil }
            return ActiveReadingEntry(volume: vol, seriesTitle: seriesTitle(for: vol), progress: p)
        }
        .sorted { ($0.progress.lastReadAtUtc ?? .distantPast) > ($1.progress.lastReadAtUtc ?? .distantPast) }
    }

    public var featuredEntry: ActiveReadingEntry? {
        continueReadingEntries.first ?? activeTop5.first
    }
}
