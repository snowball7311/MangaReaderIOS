import Core
import PhotosUI
import SwiftUI
import UIKit

// MARK: - Top-right Liquid Glass Profile Menu Button (exact 3 options)

public struct ProfileMenuButton: View {
    @Environment(AppState.self) private var appState

    public init() {}

    public var body: some View {
        Menu {
            Button {
                appState.openProfile()
            } label: {
                Label("Administrar perfil", systemImage: "person.crop.circle")
            }

            Button {
                appState.openStats()
            } label: {
                Label("Estadísticas de lectura", systemImage: "chart.bar")
            }

            Button {
                appState.openAccountSettings()
            } label: {
                Label("Configuración de la cuenta", systemImage: "gearshape")
            }
        } label: {
            avatarLabel
                .frame(width: 34, height: 34)
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .accessibilityLabel("Perfil")
    }

    @ViewBuilder
    private var avatarLabel: some View {
        if let path = appState.currentProfile?.avatarPath,
           let uiImage = appState.coverCache.image(for: path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .clipShape(Circle())
        } else {
            let initial = String((appState.currentProfile?.displayName ?? "I").prefix(1)).uppercased()
            ZStack(alignment: .bottomTrailing) {
                Text(initial)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Circle()
                    .fill(appState.currentProfile?.provider == .google ? Color.blue : Color.secondary)
                    .frame(width: 9, height: 9)
                    .offset(x: 3, y: 3)
            }
        }
    }
}

// MARK: - Dedicated ProfileView (NOT in TabView)

public struct ProfileView: View {
    @Environment(AppState.self) private var appState
    @State private var displayName: String = ""
    @State private var bio: String = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var localAvatarPath: String?

    public init() {}

    public var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    avatarPreview
                        .frame(width: 72, height: 72)

                    VStack(alignment: .leading, spacing: 8) {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Text("Cambiar foto")
                        }
                        .buttonStyle(.glass)

                        if localAvatarPath != nil || appState.currentProfile?.avatarPath != nil {
                            Button("Quitar foto", role: .destructive) {
                                localAvatarPath = ""
                            }
                            .font(.footnote)
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            Section("Perfil personal") {
                TextField("Nombre visible", text: $displayName)
                TextField("Descripción / bio", text: $bio, axis: .vertical)
                    .lineLimit(3...6)
            }

            Section("Cuenta") {
                LabeledContent("Proveedor", value: appState.currentProfile?.provider == .google ? "Google" : "Invitado")
                if let email = appState.currentProfile?.email, !email.isEmpty {
                    LabeledContent("Correo", value: email)
                }
            }

            Section {
                Button("Guardar cambios") {
                    Task {
                        let resolvedAvatar: String? = (localAvatarPath == "") ? nil : (localAvatarPath ?? appState.currentProfile?.avatarPath)
                        await appState.updateLocalProfile(displayName: displayName, bio: bio, avatarPath: resolvedAvatar)
                    }
                }
                .buttonStyle(.glassProminent)
            }
        }
        .navigationTitle("Administrar perfil")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            displayName = appState.currentProfile?.displayName ?? "Invitado"
            bio = appState.currentProfile?.bio ?? ""
            localAvatarPath = appState.currentProfile?.avatarPath
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let folder = appState.currentProfile?.storageFolderName ?? "guest"
                    let avatarsDir = appState.storageRootURL
                        .appendingPathComponent("profiles", isDirectory: true)
                        .appendingPathComponent(folder, isDirectory: true)
                    try? FileManager.default.createDirectory(at: avatarsDir, withIntermediateDirectories: true)
                    let filename = "avatar_\(Int(Date().timeIntervalSince1970)).jpg"
                    let targetURL = avatarsDir.appendingPathComponent(filename)
                    try? data.write(to: targetURL, options: [.atomic])
                    localAvatarPath = targetURL.path
                }
            }
        }
    }

    @ViewBuilder
    private var avatarPreview: some View {
        let activePath = (localAvatarPath?.isEmpty == false) ? localAvatarPath : appState.currentProfile?.avatarPath
        if let path = activePath, let uiImage = appState.coverCache.image(for: path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .clipShape(Circle())
        } else {
            Circle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "person.fill")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
        }
    }
}

// MARK: - Dedicated StatsView (NOT in TabView)

public struct StatsView: View {
    @Environment(AppState.self) private var appState

    public init() {}

    private var groupedSessions: [(title: String, sessions: [ReadingSession])] {
        let calendar = Calendar.current
        let now = Date()
        var today: [ReadingSession] = []
        var thisWeek: [ReadingSession] = []
        var thisMonth: [ReadingSession] = []
        var older: [ReadingSession] = []

        for session in appState.statsSummary.recentSessions.sorted(by: { $0.startedAtUtc > $1.startedAtUtc }) {
            if calendar.isDateInToday(session.startedAtUtc) {
                today.append(session)
            } else if calendar.isDate(session.startedAtUtc, equalTo: now, toGranularity: .weekOfYear) {
                thisWeek.append(session)
            } else if calendar.isDate(session.startedAtUtc, equalTo: now, toGranularity: .month) {
                thisMonth.append(session)
            } else {
                older.append(session)
            }
        }

        var result: [(String, [ReadingSession])] = []
        if !today.isEmpty { result.append(("Hoy", today)) }
        if !thisWeek.isEmpty { result.append(("Esta semana", thisWeek)) }
        if !thisMonth.isEmpty { result.append(("Este mes", thisMonth)) }
        if !older.isEmpty { result.append(("Anteriores", older)) }
        return result
    }

    public var body: some View {
        List {
            Section("Resumen") {
                LabeledContent("Tiempo total de lectura", value: formatDuration(appState.statsSummary.totalActiveSeconds))
                LabeledContent("Sesiones registradas", value: "\(appState.statsSummary.totalSessions)")
            }

            if !appState.statsSummary.byCollection.isEmpty {
                Section("Por colección / carpeta") {
                    ForEach(appState.statsSummary.byCollection, id: \.collectionName) { row in
                        LabeledContent(row.collectionName) {
                            Text("\(formatDuration(row.totalActiveSeconds)) · \(row.sessionCount) ses.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !appState.statsSummary.bySeries.isEmpty {
                Section("Por manga / serie") {
                    ForEach(appState.statsSummary.bySeries, id: \.seriesId) { row in
                        let seriesCover = coverPath(forSeriesId: row.seriesId)
                        HStack(spacing: 12) {
                            statsCoverThumb(path: seriesCover)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.seriesTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text("\(row.sessionCount) ses.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(formatDuration(row.totalActiveSeconds))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            ForEach(groupedSessions, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.sessions) { session in
                        let volume = appState.volumes.first(where: { $0.id == session.volumeId })
                        let title = volume.map { appState.seriesTitle(for: $0) } ?? "Tomo"
                        let subtitle = volume?.volumeLabel ?? session.startedAtUtc.formatted(date: .abbreviated, time: .shortened)
                        HStack(spacing: 12) {
                            statsCoverThumb(path: volume?.thumbnailPath ?? volume?.coverPath)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text("\(subtitle) · \(session.startedAtUtc.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(formatDuration(session.activeSeconds))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Estadísticas de lectura")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await appState.refreshAll()
            if appState.currentProfile?.provider == .google {
                await appState.syncWithGoogleDrive(force: false)
            }
        }
        .refreshable {
            if appState.currentProfile?.provider == .google {
                await appState.syncWithGoogleDrive(force: true)
            }
            await appState.refreshAll()
        }
    }

    @ViewBuilder
    private func statsCoverThumb(path: String?) -> some View {
        CoverImageView(path: path)
            .aspectRatio(2 / 3, contentMode: .fill)
            .frame(width: 34, height: 50)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func coverPath(forSeriesId seriesId: UUID) -> String? {
        let vol = appState.volumes.first(where: { $0.seriesId == seriesId && ($0.thumbnailPath != nil || $0.coverPath != nil) })
        return vol?.thumbnailPath ?? vol?.coverPath
    }

    private func formatDuration(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        if h > 0 { return "\(h) h \(m) min" }
        if m > 0 { return "\(m) min" }
        return "\(seconds) s"
    }
}
