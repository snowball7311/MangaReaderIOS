import Auth
import Core
import Data
import Documents
import Foundation
import GRDB
import Observation
import SwiftUI
import Sync
import UIKit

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
    public var warmFilterIntensity: Double = 0.25
    public var warmFilterFadeDurationMs: Int = 250

    // Reading Preferences
    public var autoOpenNextVolume: Bool = false
    public var pageTurnAnimationEnabled: Bool = true
    public var defaultDirection: ReadingDirection = .rtl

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

    // UI Status
    public var isLoading: Bool = false
    public var isImporting: Bool = false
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

        if let config = GoogleAuthConfiguration.fromBundle() {
            self.authService = GoogleAuthService(configuration: config)
        }
    }

    public func bootstrap() async {
        guard dbManager == nil else { return }
        do {
            let manager = try ProfileDatabaseManager(rootDirectoryURL: storageRootURL)
            self.dbManager = manager
            let (profile, pool) = try await manager.switchToGuestProfile()
            await attachActiveDatabase(profile: profile, pool: pool)
            _ = try? await sessionRepo?.recoverOrphanedActiveSessions(at: Date())
            await refreshAll()
        } catch {
            await LocalErrorLogger.shared.log("Bootstrap falló: \(error.localizedDescription)", context: "AppState")
            errorAlertMessage = "No se pudo inicializar la base de datos: \(error.localizedDescription)"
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
            statsSummary = try await statsRepo.fetchSummary(recentSessionsLimit: 25)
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
        activityMonitor.stop(reason: .closed)
        activeReaderVolume = nil
        activeReaderOpeningCover = nil
        Task { await refreshAll() }
    }

    // MARK: Preferences

    private func loadPreferences() async {
        guard let preferencesRepo else { return }
        guard let entries = try? await preferencesRepo.fetchAll() else { return }
        for entry in entries {
            switch entry.key {
            case "themeMode":
                if let mode = AppThemeMode(rawValue: entry.value) { themeMode = mode }
            case "warmFilterIntensity":
                if let val = Double(entry.value) { warmFilterIntensity = min(max(val, 0), 1) }
            case "warmFilterFadeDurationMs":
                if let val = Int(entry.value) { warmFilterFadeDurationMs = min(max((val / 50) * 50, 0), 1000) }
            case "autoOpenNextVolume":
                autoOpenNextVolume = (entry.value == "true")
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
        case .active:
            activityMonitor.registerUserInteraction()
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
            await refreshAll()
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
        do {
            let (profile, pool) = try await dbManager.switchToGuestProfile()
            await attachActiveDatabase(profile: profile, pool: pool)
            await refreshAll()
        } catch {
            errorAlertMessage = "No se pudo volver al perfil Invitado: \(error.localizedDescription)"
        }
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
        seriesList.first(where: { $0.id == volume.seriesId })?.defaultDirection ?? defaultDirection
    }

    public var continueReadingEntries: [ActiveReadingEntry] {
        volumes.compactMap { vol -> ActiveReadingEntry? in
            guard let p = progressByVolumeId[vol.id],
                  p.isStarted,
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
