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
                appState.openStarredPages()
            } label: {
                Label("Páginas destacadas", systemImage: "star.fill")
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

// MARK: - Stats Timeframe & Screen-Time Models

enum StatsTimeRange: String, CaseIterable, Identifiable {
    case day = "Día"
    case week = "Semana"
    case all = "Todo"

    var id: String { rawValue }
}

private struct ChartBarBucket: Identifiable {
    let id: Int
    let label: String
    let showLabel: Bool
    let seconds: Int
}

private struct VolumeUsageAggregate: Identifiable {
    let id: UUID
    let volume: Volume?
    let title: String
    let subtitle: String
    let coverPath: String?
    let totalSeconds: Int
    let sessions: [ReadingSession]
}

// MARK: - Dedicated StatsView (iOS Screen Time style)

public struct StatsView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedRange: StatsTimeRange = .week

    public init() {}

    private var filteredSessions: [ReadingSession] {
        let cal = Calendar.current
        let now = Date()
        return appState.statsSummary.recentSessions.filter { s in
            guard s.activeSeconds > 0 else { return false }
            switch selectedRange {
            case .day:
                return cal.isDateInToday(s.startedAtUtc)
            case .week:
                guard let sevenDaysAgo = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: now)) else {
                    return true
                }
                return s.startedAtUtc >= sevenDaysAgo
            case .all:
                return true
            }
        }
    }

    private var totalSecondsInRange: Int {
        filteredSessions.reduce(0) { $0 + $1.activeSeconds }
    }

    private var headerMetricLabel: String {
        switch selectedRange {
        case .day: return "Lectura de hoy"
        case .week: return "Promedio diario"
        case .all: return "Tiempo total"
        }
    }

    private var headerMetricValue: Int {
        switch selectedRange {
        case .day, .all:
            return totalSecondsInRange
        case .week:
            return totalSecondsInRange / 7
        }
    }

    private var chartBuckets: [ChartBarBucket] {
        buildBuckets(for: filteredSessions, range: selectedRange)
    }

    private var averageLineSeconds: Double {
        switch selectedRange {
        case .day:
            let activeHours = chartBuckets.filter { $0.seconds > 0 }
            guard !activeHours.isEmpty else { return 0 }
            return Double(totalSecondsInRange) / Double(activeHours.count)
        case .week:
            return Double(totalSecondsInRange) / 7.0
        case .all:
            let nonZero = chartBuckets.filter { $0.seconds > 0 }
            guard !nonZero.isEmpty else { return 0 }
            return Double(nonZero.reduce(0) { $0 + $1.seconds }) / Double(nonZero.count)
        }
    }

    private var groupedByVolume: [VolumeUsageAggregate] {
        let byVol = Dictionary(grouping: filteredSessions, by: \.volumeId)
        return byVol.compactMap { (volId, sessions) in
            let total = sessions.reduce(0) { $0 + $1.activeSeconds }
            let volume = appState.volumes.first(where: { $0.id == volId })
            let seriesName = volume.map { appState.seriesTitle(for: $0) } ?? "Tomo"
            let label = volume?.volumeLabel ?? volume?.title ?? "Lectura"
            return VolumeUsageAggregate(
                id: volId,
                volume: volume,
                title: seriesName,
                subtitle: label,
                coverPath: volume?.thumbnailPath ?? volume?.coverPath,
                totalSeconds: total,
                sessions: sessions.sorted(by: { $0.startedAtUtc > $1.startedAtUtc })
            )
        }
        .sorted(by: { $0.totalSeconds > $1.totalSeconds })
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Intervalo", selection: $selectedRange) {
                    ForEach(StatsTimeRange.allCases) { range in
                        Text(range.rawValue).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                Text("Tiempo de lectura")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 2)

                // Screen-Time style summary & bar chart card
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headerMetricLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(formatCompactDuration(headerMetricValue))
                            .font(.system(size: 34, weight: .bold))
                            .monospacedDigit()
                    }

                    ScreenTimeBarChart(
                        buckets: chartBuckets,
                        averageSeconds: averageLineSeconds
                    )
                    .frame(height: 170)

                    Divider()

                    HStack {
                        Text("Tiempo de lectura total")
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(formatCompactDuration(totalSecondsInRange))
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)

                Text("Última actualización: \(Date().formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)

                // Grouped list (one row per volume, tap to see hourly usage detail)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Más leídos")
                        .font(.title3.weight(.semibold))
                        .padding(.horizontal, 20)

                    if groupedByVolume.isEmpty {
                        ContentUnavailableView(
                            "Sin lectura en este período",
                            systemImage: "clock",
                            description: Text("Abrí un tomo para empezar a registrar tu tiempo.")
                        )
                        .padding(.vertical, 28)
                    } else {
                        let maxSec = max(groupedByVolume.first?.totalSeconds ?? 1, 1)
                        VStack(spacing: 0) {
                            ForEach(Array(groupedByVolume.enumerated()), id: \.element.id) { index, item in
                                NavigationLink {
                                    VolumeUsageDetailView(
                                        item: item,
                                        range: selectedRange
                                    )
                                } label: {
                                    HStack(spacing: 12) {
                                        CoverImageView(path: item.coverPath)
                                            .aspectRatio(2 / 3, contentMode: .fill)
                                            .frame(width: 36, height: 52)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                                        VStack(alignment: .leading, spacing: 6) {
                                            Text("\(item.title) · \(item.subtitle)")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)

                                            HStack(spacing: 8) {
                                                GeometryReader { geo in
                                                    ZStack(alignment: .leading) {
                                                        Capsule()
                                                            .fill(Color.secondary.opacity(0.18))
                                                        Capsule()
                                                            .fill(Color.blue)
                                                            .frame(width: max(geo.size.width * CGFloat(item.totalSeconds) / CGFloat(maxSec), 4))
                                                    }
                                                }
                                                .frame(height: 6)

                                                Text(formatCompactDuration(item.totalSeconds))
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                    .fixedSize()
                                            }
                                        }

                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if index < groupedByVolume.count - 1 {
                                    Divider().padding(.leading, 64)
                                }
                            }
                        }
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Estadísticas")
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
}

// MARK: - Volume Usage Detail View (Hourly / Daily breakdown for a single volume)

private struct VolumeUsageDetailView: View {
    let item: VolumeUsageAggregate
    let range: StatsTimeRange

    private var detailBuckets: [ChartBarBucket] {
        buildBuckets(for: item.sessions, range: range)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    CoverImageView(path: item.coverPath)
                        .aspectRatio(2 / 3, contentMode: .fill)
                        .frame(width: 58, height: 86)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.headline)
                        Text(item.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(formatCompactDuration(item.totalSeconds))
                            .font(.title2.weight(.bold).monospacedDigit())
                            .padding(.top, 2)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 12) {
                    Text(range == .day ? "Actividad por hora" : "Actividad del período")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    ScreenTimeBarChart(
                        buckets: detailBuckets,
                        averageSeconds: 0
                    )
                    .frame(height: 160)
                }
                .padding(18)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Sesiones registradas (\(item.sessions.count))")
                        .font(.headline)
                        .padding(.horizontal, 20)

                    VStack(spacing: 0) {
                        ForEach(Array(item.sessions.enumerated()), id: \.element.id) { idx, s in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.startedAtUtc.formatted(date: .abbreviated, time: .omitted))
                                        .font(.subheadline.weight(.medium))
                                    Text(s.startedAtUtc.formatted(date: .omitted, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(formatCompactDuration(s.activeSeconds))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)

                            if idx < item.sessions.count - 1 {
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 14)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(item.subtitle)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - StarredPagesView (Synced Favorites)

public struct StarredPagesView: View {
    @Environment(AppState.self) private var appState

    public init() {}

    public var body: some View {
        let items = appState.activeStarredPages

        Group {
            if items.isEmpty {
                ContentUnavailableView(
                    "Sin páginas destacadas",
                    systemImage: "star",
                    description: Text("Tocá la estrella mientras leés para guardar tus páginas favoritas y sincronizarlas entre tus dispositivos.")
                )
            } else {
                List {
                    ForEach(items, id: \.id) { item in
                        let matchedVolume = appState.volumes.first(where: {
                            (!item.fileHash.isEmpty && $0.fileHash.lowercased() == item.fileHash.lowercased())
                            || $0.id.uuidString.lowercased() == item.volumeId.lowercased()
                        })

                        Button {
                            if let matchedVolume {
                                appState.openReader(for: matchedVolume)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "star.fill")
                                    .foregroundStyle(.yellow)
                                    .font(.title3)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.seriesTitle.isEmpty ? "Manga" : item.seriesTitle)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    HStack(spacing: 6) {
                                        if let lbl = item.volumeLabel, !lbl.isEmpty {
                                            Text(lbl)
                                        }
                                        Text("Página \(item.pageIndex + 1)")
                                    }
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)

                                    Text(item.updatedAtUtc.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }

                                Spacer()

                                if matchedVolume == nil {
                                    Text("Sincronizado")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(matchedVolume == nil)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                if let matchedVolume {
                                    appState.toggleStarredPage(volume: matchedVolume, pageIndex: item.pageIndex)
                                }
                            } label: {
                                Label("Quitar", systemImage: "star.slash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Páginas destacadas")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Reusable Screen-Time Bar Chart

private struct ScreenTimeBarChart: View {
    let buckets: [ChartBarBucket]
    let averageSeconds: Double

    private var maxValue: Double {
        let m = Double(buckets.map(\.seconds).max() ?? 0)
        return max(m, 60.0)
    }

    var body: some View {
        let topScale = maxValue
        let midScale = topScale / 2.0

        HStack(alignment: .bottom, spacing: 8) {
            GeometryReader { geo in
                let barAreaHeight = max(geo.size.height - 22, 40)
                ZStack(alignment: .bottom) {
                    // Horizontal gridlines
                    VStack(spacing: 0) {
                        Divider().opacity(0.35)
                        Spacer()
                        Divider().opacity(0.35)
                        Spacer()
                        Divider().opacity(0.35)
                    }
                    .frame(height: barAreaHeight)
                    .padding(.bottom, 22)

                    // Average dashed line
                    if averageSeconds > 0 {
                        let ratio = min(max(averageSeconds / topScale, 0), 1)
                        let yOffset = CGFloat(ratio) * barAreaHeight
                        HStack(spacing: 4) {
                            Rectangle()
                                .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                .foregroundStyle(.secondary.opacity(0.7))
                                .frame(height: 1)
                        }
                        .padding(.bottom, 22 + yOffset)
                    }

                    // Bars
                    HStack(alignment: .bottom, spacing: buckets.count > 12 ? 3 : 10) {
                        ForEach(buckets) { b in
                            VStack(spacing: 6) {
                                Spacer(minLength: 0)
                                let ratio = CGFloat(Double(b.seconds) / topScale)
                                RoundedRectangle(cornerRadius: buckets.count > 12 ? 2 : 5, style: .continuous)
                                    .fill(b.seconds > 0 ? Color.blue : Color.secondary.opacity(0.14))
                                    .frame(height: b.seconds > 0 ? max(ratio * barAreaHeight, 4) : 2)
                                Text(b.showLabel ? b.label : " ")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .frame(height: 16)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }

            // Right-side Y-axis scale labels
            VStack(alignment: .leading) {
                Text(formatAxisLabel(Int(topScale)))
                Spacer()
                Text(formatAxisLabel(Int(midScale)))
                Spacer()
                Text("0 seg.")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(width: 44)
            .padding(.bottom, 22)
        }
    }

    private func formatAxisLabel(_ seconds: Int) -> String {
        if seconds >= 3600 {
            return "\(seconds / 3600) h"
        }
        if seconds >= 60 {
            return "\(seconds / 60) m"
        }
        return "\(seconds) s"
    }
}

private func buildBuckets(for sessions: [ReadingSession], range: StatsTimeRange) -> [ChartBarBucket] {
    let cal = Calendar.current
    let now = Date()

    switch range {
    case .day:
        var hours = Array(repeating: 0, count: 24)
        for s in sessions {
            let h = cal.component(.hour, from: s.startedAtUtc)
            if (0..<24).contains(h) {
                hours[h] += s.activeSeconds
            }
        }
        return (0..<24).map { h in
            ChartBarBucket(
                id: h,
                label: "\(h)",
                showLabel: h % 6 == 0,
                seconds: hours[h]
            )
        }

    case .week:
        let weekdayLetters = ["D", "L", "M", "M", "J", "V", "S"]
        var days: [(date: Date, seconds: Int)] = []
        for offset in stride(from: 6, through: 0, by: -1) {
            if let d = cal.date(byAdding: .day, value: -offset, to: cal.startOfDay(for: now)) {
                days.append((d, 0))
            }
        }
        for s in sessions {
            let sDay = cal.startOfDay(for: s.startedAtUtc)
            if let idx = days.firstIndex(where: { cal.isDate($0.date, inSameDayAs: sDay) }) {
                days[idx].seconds += s.activeSeconds
            }
        }
        return days.enumerated().map { idx, entry in
            let w = cal.component(.weekday, from: entry.date) // 1 = Sun ... 7 = Sat
            return ChartBarBucket(
                id: idx,
                label: weekdayLetters[(w - 1) % 7],
                showLabel: true,
                seconds: entry.seconds
            )
        }

    case .all:
        let grouped = Dictionary(grouping: sessions) { cal.startOfDay(for: $0.startedAtUtc) }
        let sortedDays = grouped.keys.sorted().suffix(7)
        let fmt = DateFormatter()
        fmt.dateFormat = "d/M"
        if sortedDays.isEmpty {
            return (0..<7).map { i in ChartBarBucket(id: i, label: "-", showLabel: true, seconds: 0) }
        }
        return sortedDays.enumerated().map { idx, day in
            let secs = (grouped[day] ?? []).reduce(0) { $0 + $1.activeSeconds }
            return ChartBarBucket(id: idx, label: fmt.string(from: day), showLabel: true, seconds: secs)
        }
    }
}

func formatCompactDuration(_ seconds: Int) -> String {
    let h = seconds / 3600
    let m = (seconds % 3600) / 60
    let s = seconds % 60
    if h > 0 { return "\(h) h \(m) min" }
    if m > 0 { return "\(m) min" }
    return "\(s) seg."
}
