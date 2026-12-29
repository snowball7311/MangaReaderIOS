import Core
import SwiftUI

public struct SettingsView: View {
    @Environment(AppState.self) private var appState

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        ScrollViewReader { proxy in
            Form {
                // #7 Redesigned Account & Profile Header (Apple-style, matching sketch)
                Section {
                    accountHeaderCard
                }
                .id(SettingsFocusTarget.accountAndProfile)

                Section("Apariencia") {
                    Picker("Tema", selection: Binding(
                        get: { appState.themeMode },
                        set: { newMode in
                            HapticManager.selection(enabled: appState.hapticsEnabled)
                            withAnimation(.easeInOut(duration: 0.25)) {
                                appState.themeMode = newMode
                            }
                            appState.savePreference(key: "themeMode", value: newMode.rawValue)
                        }
                    )) {
                        ForEach(AppThemeMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    // #9 Haptic feedback toggle (enabled by default)
                    Toggle("Respuesta háptica", isOn: Binding(
                        get: { appState.hapticsEnabled },
                        set: {
                            appState.hapticsEnabled = $0
                            appState.savePreference(key: "hapticsEnabled", value: String($0))
                            if $0 { HapticManager.light(enabled: true) }
                        }
                    ))
                }

                // #6 Collapsible Warm Filter panel (closed when off, expanded when on)
                Section("Filtro cálido (modo lectura)") {
                    Toggle("Activar filtro cálido", isOn: Binding(
                        get: { appState.warmFilterEnabled },
                        set: { newVal in
                            HapticManager.light(enabled: appState.hapticsEnabled)
                            withAnimation(.easeInOut(duration: 0.24)) {
                                appState.warmFilterEnabled = newVal
                            }
                            appState.savePreference(key: "warmFilterEnabled", value: String(newVal))
                        }
                    ))

                    if appState.warmFilterEnabled {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Intensidad")
                                Spacer()
                                Text("\(Int((appState.warmFilterIntensity * 100).rounded())) %")
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: Binding(
                                get: { appState.warmFilterIntensity },
                                set: {
                                    appState.warmFilterIntensity = $0
                                    appState.savePreference(key: "warmFilterIntensity", value: String($0))
                                }
                            ), in: 0...1)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Duración del fade")
                                Spacer()
                                Text("\(appState.warmFilterFadeDurationMs) ms")
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: Binding(
                                get: { Double(appState.warmFilterFadeDurationMs) },
                                set: {
                                    let snapped = Int(($0 / 50).rounded()) * 50
                                    appState.warmFilterFadeDurationMs = snapped
                                    appState.savePreference(key: "warmFilterFadeDurationMs", value: String(snapped))
                                }
                            ), in: 0...1000, step: 50)
                        }

                        Text("Se aplica con transición suave al entrar al lector y se desactiva al salir.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                // #10 Reading Direction & Preferences
                Section("Lectura") {
                    Picker("Dirección predeterminada", selection: Binding(
                        get: { appState.defaultDirection },
                        set: { newDir in
                            HapticManager.selection(enabled: appState.hapticsEnabled)
                            appState.defaultDirection = newDir
                            appState.savePreference(key: "defaultDirection", value: newDir.rawValue, scope: .global)
                            appState.markPendingSync()
                        }
                    )) {
                        Text("Derecha a izquierda (Manga)").tag(ReadingDirection.rtl)
                        Text("Izquierda a derecha (Cómic)").tag(ReadingDirection.ltr)
                    }

                    Toggle("Animación de paso de hoja (3D sutil)", isOn: Binding(
                        get: { appState.pageTurnAnimationEnabled },
                        set: {
                            HapticManager.light(enabled: appState.hapticsEnabled)
                            appState.pageTurnAnimationEnabled = $0
                            appState.savePreference(key: "pageTurnAnimationEnabled", value: String($0))
                        }
                    ))

                    Toggle("Abrir siguiente tomo automáticamente", isOn: Binding(
                        get: { appState.autoOpenNextVolume },
                        set: {
                            HapticManager.light(enabled: appState.hapticsEnabled)
                            appState.autoOpenNextVolume = $0
                            appState.savePreference(key: "autoOpenNextVolume", value: String($0))
                        }
                    ))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Ocultar controles automáticamente")
                            Spacer()
                            Text(appState.controlsAutoHideMs == 0 ? "Nunca" : "\(appState.controlsAutoHideMs) ms")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: Binding(
                            get: { Double(appState.controlsAutoHideMs) },
                            set: {
                                let snapped = Int(($0 / 500).rounded()) * 500
                                appState.controlsAutoHideMs = snapped
                                appState.savePreference(key: "controlsAutoHideMs", value: String(snapped))
                            }
                        ), in: 0...10000, step: 500)
                    }
                }

                // #8 Storage section (iOS "Espacio en iPhone" style)
                Section("Almacenamiento") {
                    NavigationLink {
                        StorageSettingsView()
                    } label: {
                        Label("Espacio de almacenamiento", systemImage: "internaldrive")
                    }
                }

                // #14-#16 Sync & Cellular Data toggle
                Section("Sincronización en la nube") {
                    Toggle("Sincronizar automáticamente con datos móviles", isOn: Binding(
                        get: { appState.autoSyncOnCellular },
                        set: { newVal in
                            HapticManager.light(enabled: appState.hapticsEnabled)
                            appState.autoSyncOnCellular = newVal
                            appState.savePreference(key: "autoSyncOnCellular", value: String(newVal))
                            if newVal && appState.hasPendingSync {
                                Task { await appState.syncWithGoogleDrive(force: false) }
                            }
                        }
                    ))

                    if appState.currentProfile?.provider == .google {
                        if appState.isSyncPausedForCellular {
                            Label("Sincronización pausada: estás utilizando datos móviles", systemImage: "antenna.radiowaves.left.and.right")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        if let lastSync = appState.lastSyncDate {
                            LabeledContent("Última sincronización", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                        } else {
                            LabeledContent("Estado", value: appState.hasPendingSync ? "Pendiente" : "Sin sincronizar aún")
                        }

                        if let status = appState.lastSyncStatusMessage, !status.isEmpty {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Button {
                            HapticManager.light(enabled: appState.hapticsEnabled)
                            Task { await appState.syncWithGoogleDrive(force: true) }
                        } label: {
                            HStack {
                                if appState.isSyncing {
                                    ProgressView()
                                        .padding(.trailing, 4)
                                }
                                Text(appState.isSyncing ? "Sincronizando..." : "Sincronizar ahora")
                            }
                        }
                        .disabled(appState.isSyncing)
                    } else {
                        Text("Iniciá sesión con Google para sincronizar estadísticas, progreso e historial con la app de Windows mediante Google Drive (appDataFolder).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Ajustes")
            .onChange(of: state.settingsFocusTarget) { _, target in
                if let target {
                    withAnimation { proxy.scrollTo(target, anchor: .top) }
                    appState.settingsFocusTarget = nil
                }
            }
            .onAppear {
                if let target = appState.settingsFocusTarget {
                    withAnimation { proxy.scrollTo(target, anchor: .top) }
                    appState.settingsFocusTarget = nil
                }
            }
        }
    }

    @ViewBuilder
    private var accountHeaderCard: some View {
        let profile = appState.currentProfile
        let isGoogle = profile?.provider == .google
        let name = profile?.displayName ?? "Invitado"
        let email = profile?.email ?? ""

        HStack(alignment: .center, spacing: 20) {
            VStack(spacing: 8) {
                avatarView(path: profile?.avatarPath, initial: String(name.prefix(1)).uppercased())
                    .frame(width: 78, height: 78)

                Button("Editar perfil") {
                    HapticManager.light(enabled: appState.hapticsEnabled)
                    appState.openProfile()
                }
                .font(.footnote.weight(.medium))
                .buttonStyle(.borderless)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)

                Text("Cuenta: \(isGoogle ? "de Google" : "local")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if !email.isEmpty {
                    Text(email)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if isGoogle {
                    Button("Cerrar sesión", role: .destructive) {
                        HapticManager.warning(enabled: appState.hapticsEnabled)
                        Task { await appState.signOutGoogle() }
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.top, 4)
                    .buttonStyle(.borderless)
                } else {
                    Button("Iniciar sesión con Google") {
                        HapticManager.light(enabled: appState.hapticsEnabled)
                        Task { await appState.signInWithGoogle() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 4)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func avatarView(path: String?, initial: String) -> some View {
        if let path, let uiImage = appState.coverCache.image(for: path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 1))
        } else {
            Circle()
                .fill(LinearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    Text(initial)
                        .font(.title.weight(.semibold))
                        .foregroundStyle(.white)
                }
        }
    }
}

// MARK: - #8 StorageSettingsView (iOS "Espacio en iPhone" style)

private struct StorageBreakdown {
    let volumesBytes: Int64
    let coversBytes: Int64
    let databaseAndOtherBytes: Int64
    let seriesRows: [StorageRow]

    var totalBytes: Int64 {
        volumesBytes + coversBytes + databaseAndOtherBytes
    }
}

private struct StorageRow: Identifiable {
    let id: UUID
    let title: String
    let subtitle: String
    let bytes: Int64
    let coverPath: String?
    let color: Color
}

private enum StorageCalculator {
    static let seriesPalette: [Color] = [
        .red, .indigo, .teal, .green, .purple, .pink, .cyan, .mint, .brown, .yellow
    ]

    static func directorySize(url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    static func fileBytes(path: String?) -> Int64 {
        guard let path, !path.isEmpty else { return 0 }
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func quickTotalBytes(rootURL: URL) -> Int64 {
        directorySize(url: rootURL)
    }

    static func computeBreakdown(
        rootURL: URL,
        seriesList: [Series],
        volumes: [Volume],
        resolveLocalInfo: (Volume) -> (path: String, bytes: Int64)?
    ) -> StorageBreakdown {
        let coversDir = rootURL.appendingPathComponent("Covers", isDirectory: true)
        let thumbsDir = rootURL.appendingPathComponent("Thumbnails", isDirectory: true)
        let profilesDir = rootURL.appendingPathComponent("profiles", isDirectory: true)

        // Track unique local file paths to avoid double counting
        var countedPaths = Set<String>()
        var seriesBytes: [UUID: Int64] = [:]
        var seriesLocalCount: [UUID: Int] = [:]
        var seriesSyncedOnlyCount: [UUID: Int] = [:]
        var totalVolumesBytes: Int64 = 0

        for vol in volumes {
            if let info = resolveLocalInfo(vol) {
                if !countedPaths.contains(info.path) {
                    countedPaths.insert(info.path)
                    totalVolumesBytes += info.bytes
                }
                seriesBytes[vol.seriesId, default: 0] += info.bytes
                seriesLocalCount[vol.seriesId, default: 0] += 1
            } else {
                seriesSyncedOnlyCount[vol.seriesId, default: 0] += 1
            }
        }

        let coversBytes = directorySize(url: coversDir) + directorySize(url: thumbsDir)
        let dbBytes = directorySize(url: profilesDir)

        let rawRows = seriesList.compactMap { s -> (id: UUID, title: String, subtitle: String, bytes: Int64, coverPath: String?)? in
            let bytes = seriesBytes[s.id] ?? 0
            let local = seriesLocalCount[s.id] ?? 0
            let syncedOnly = seriesSyncedOnlyCount[s.id] ?? 0
            guard local > 0 || syncedOnly > 0 else { return nil }
            let cover = volumes.first(where: { $0.seriesId == s.id && ($0.thumbnailPath != nil || $0.coverPath != nil) })
            let sub: String
            if syncedOnly > 0 && local > 0 {
                sub = "\(local) locales · \(syncedOnly) sincronizados"
            } else if syncedOnly > 0 {
                sub = syncedOnly == 1 ? "1 sincronizado (sin archivo local)" : "\(syncedOnly) sincronizados (sin archivo local)"
            } else {
                sub = local == 1 ? "1 tomo local" : "\(local) tomos locales"
            }
            return (
                id: s.id,
                title: s.title,
                subtitle: sub,
                bytes: bytes,
                coverPath: cover?.thumbnailPath ?? cover?.coverPath
            )
        }
        .sorted { $0.bytes > $1.bytes }

        let rows: [StorageRow] = rawRows.enumerated().map { idx, item in
            StorageRow(
                id: item.id,
                title: item.title,
                subtitle: item.subtitle,
                bytes: item.bytes,
                coverPath: item.coverPath,
                color: item.bytes > 0 ? seriesPalette[idx % seriesPalette.count] : Color.secondary.opacity(0.45)
            )
        }

        return StorageBreakdown(
            volumesBytes: totalVolumesBytes,
            coversBytes: coversBytes,
            databaseAndOtherBytes: dbBytes,
            seriesRows: rows
        )
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(bytes, 0))
    }
}

public struct StorageSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var breakdown: StorageBreakdown?

    public init() {}

    public var body: some View {
        List {
            if let breakdown {
                let localRows = breakdown.seriesRows.filter { $0.bytes > 0 }

                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("MangaReader")
                                .font(.headline)
                            Spacer()
                            Text("\(StorageCalculator.formatBytes(breakdown.totalBytes)) en uso")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        // Multi-color segmented bar divided by manga folder + metadata
                        GeometryReader { geo in
                            let total = max(Double(breakdown.totalBytes), 1)
                            HStack(spacing: 2) {
                                ForEach(localRows) { row in
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(row.color)
                                        .frame(width: max(geo.size.width * CGFloat(Double(row.bytes) / total), 6))
                                }
                                if breakdown.coversBytes > 0 {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color.orange)
                                        .frame(width: max(geo.size.width * CGFloat(Double(breakdown.coversBytes) / total), 4))
                                }
                                if breakdown.databaseAndOtherBytes > 0 {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color.blue)
                                        .frame(width: max(geo.size.width * CGFloat(Double(breakdown.databaseAndOtherBytes) / total), 4))
                                }
                                Spacer(minLength: 0)
                            }
                            .background(Color.secondary.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                        }
                        .frame(height: 16)
                        .clipShape(RoundedRectangle(cornerRadius: 5))

                        // Legend: one entry per local manga folder + covers + database & history
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(localRows) { row in
                                legendRow(color: row.color, title: row.title, value: row.bytes)
                            }
                            legendRow(color: .orange, title: "Portadas y miniaturas", value: breakdown.coversBytes)
                            legendRow(color: .blue, title: "Base de datos e historial", value: breakdown.databaseAndOtherBytes)
                        }
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 6)
                }

                Section("Mangas por tamaño") {
                    if breakdown.seriesRows.isEmpty {
                        Text("No hay tomos locales todavía.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(breakdown.seriesRows) { row in
                            HStack(spacing: 12) {
                                CoverImageView(path: row.coverPath)
                                    .aspectRatio(2 / 3, contentMode: .fill)
                                    .frame(width: 34, height: 50)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        if row.bytes > 0 {
                                            Circle()
                                                .fill(row.color)
                                                .frame(width: 7, height: 7)
                                        }
                                        Text(row.title)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                    Text(row.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(row.bytes > 0 ? StorageCalculator.formatBytes(row.bytes) : "Sincronizado")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                HStack {
                    ProgressView()
                    Text("Calculando espacio...")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Almacenamiento")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            recompute()
        }
        .refreshable {
            recompute()
        }
    }

    private func legendRow(color: Color, title: String, value: Int64) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(StorageCalculator.formatBytes(value))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func recompute() {
        breakdown = StorageCalculator.computeBreakdown(
            rootURL: appState.storageRootURL,
            seriesList: appState.seriesList,
            volumes: appState.volumes,
            resolveLocalInfo: { appState.resolveLocalFileInfo(for: $0) }
        )
    }
}
