import Core
import SwiftUI
import UniformTypeIdentifiers

// MARK: - HomeView (Top 5 Active Readings)

public struct HomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var showAllCompleted = false

    public init() {}

    private var continueEntries: [ActiveReadingEntry] {
        appState.continueReadingEntries
    }

    private var completedEntries: [ActiveReadingEntry] {
        appState.completedEntries
    }

    private var hasAnyReading: Bool {
        appState.featuredEntry != nil || !continueEntries.isEmpty || !completedEntries.isEmpty
    }

    public var body: some View {
        GeometryReader { geometry in
            let columnWidth = min(max(geometry.size.width * 0.80, 260), 380)

            ScrollView(.vertical, showsIndicators: false) {
                if !hasAnyReading {
                    ContentUnavailableView(
                        "Sin lecturas activas",
                        systemImage: "book.open",
                        description: Text("Abrí un tomo y pasá a la segunda página para verlo acá.")
                    )
                    .padding(.top, max(geometry.size.height * 0.16, 48))
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared || reduceMotion ? 0 : 12)
                } else {
                    VStack(alignment: .leading, spacing: 26) {
                        let heroEntries = continueEntries.isEmpty ? appState.activeTop5 : continueEntries
                        if !heroEntries.isEmpty {
                            let heroHeight = min(max(geometry.size.height * 0.56, 360), 460)
                            let heroWidth = min(heroHeight * (2.0 / 3.0), max(geometry.size.width * 0.78, 240))
                            featuredHeroCarousel(entries: heroEntries, cardWidth: heroWidth, cardHeight: heroHeight)
                                .opacity(appeared ? 1 : 0)
                                .offset(y: appeared || reduceMotion ? 0 : 10)
                        }

                        // #15 Cellular paused sync banner + manual sync button right below the carousel
                        if appState.isSyncPausedForCellular {
                            HStack(spacing: 10) {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                                    .foregroundStyle(.orange)
                                Text("Sincronización pausada: estás utilizando datos móviles")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 4)
                                Button("Sincronizar ahora") {
                                    HapticManager.light(enabled: appState.hapticsEnabled)
                                    Task { await appState.syncWithGoogleDrive(force: true) }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(.horizontal, 16)
                        }

                        if !continueEntries.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Continúa Leyendo")
                                    .font(.title2.weight(.bold))
                                    .padding(.horizontal, 16)

                                horizontalTwoRowShelf(entries: continueEntries, columnWidth: columnWidth)
                            }
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared || reduceMotion ? 0 : 14)
                        }

                        if !completedEntries.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("Completado")
                                        .font(.title2.weight(.bold))
                                    Spacer()
                                    Button("Ver Todo") {
                                        showAllCompleted = true
                                    }
                                    .font(.subheadline.weight(.medium))
                                }
                                .padding(.horizontal, 16)

                                horizontalTwoRowShelf(entries: completedEntries, columnWidth: columnWidth)
                            }
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared || reduceMotion ? 0 : 18)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
        }
        .navigationTitle("Leyendo")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProfileMenuButton()
            }
        }
        .sheet(isPresented: $showAllCompleted) {
            CompletedListSheet(entries: completedEntries)
                .environment(appState)
        }
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                    appeared = true
                }
            }
        }
    }

    private func featuredHeroCarousel(entries: [ActiveReadingEntry], cardWidth: CGFloat, cardHeight: CGFloat) -> some View {
        let allowScale = !reduceMotion
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 16) {
                ForEach(entries) { entry in
                    Button {
                        appState.openReader(for: entry.volume)
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            ZStack {
                                Color(.secondarySystemBackground)

                                CoverImageView(path: entry.volume.coverPath ?? entry.volume.thumbnailPath)
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: cardWidth, height: cardHeight)
                            }
                            .frame(width: cardWidth, height: cardHeight)
                            .overlay(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.72),
                                        .init(color: .black.opacity(0.62), location: 1.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                            VStack(alignment: .leading, spacing: 10) {
                                Text(entryDisplayTitle(entry))
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                ProgressView(value: min(max(entry.progress.completionPercent / 100.0, 0), 1))
                                    .tint(.white)
                                    .background(.white.opacity(0.30), in: Capsule())
                            }
                            .padding(16)
                        }
                        .frame(width: cardWidth, height: cardHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: .black.opacity(0.20), radius: 12, x: 0, y: 6)
                    }
                    .buttonStyle(CoverCardPressStyle(reduceMotion: reduceMotion))
                    .contextMenu {
                        Button {
                            appState.openReader(for: entry.volume)
                        } label: {
                            Label("Leer", systemImage: "book.open")
                        }
                        Button {
                            appState.dismissFromContinueReading(entry.volume.id)
                        } label: {
                            Label("Quitar de lectura activa", systemImage: "minus.circle")
                        }
                    }
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        content
                            .scaleEffect(allowScale ? (phase.isIdentity ? 1.0 : 0.96) : 1.0)
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .scrollTargetBehavior(.viewAligned)
    }

    private func horizontalTwoRowShelf(entries: [ActiveReadingEntry], columnWidth: CGFloat) -> some View {
        let columns = stride(from: 0, to: entries.count, by: 2).map {
            Array(entries[$0..<min($0 + 2, entries.count)])
        }

        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, pair in
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(pair) { entry in
                            readingShelfRow(entry: entry)
                        }
                    }
                    .frame(width: columnWidth, alignment: .leading)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 16)
        }
        .scrollTargetBehavior(.viewAligned)
    }

    private func readingShelfRow(entry: ActiveReadingEntry) -> some View {
        Button {
            appState.openReader(for: entry.volume)
        } label: {
            HStack(spacing: 14) {
                CoverImageView(path: entry.volume.thumbnailPath ?? entry.volume.coverPath)
                    .aspectRatio(2 / 3, contentMode: .fill)
                    .frame(width: 66, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .shadow(color: .black.opacity(0.20), radius: 6, x: 0, y: 3)

                VStack(alignment: .leading, spacing: 4) {
                    Text(entryDisplayTitle(entry))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text(relativeDateLabel(entry.progress.lastReadAtUtc))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text("\(Int(entry.progress.completionPercent.rounded()))%")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CoverCardPressStyle(reduceMotion: reduceMotion))
        .contextMenu {
            Button {
                appState.openReader(for: entry.volume)
            } label: {
                Label("Leer", systemImage: "book.open")
            }
            Button {
                appState.dismissFromContinueReading(entry.volume.id)
            } label: {
                Label("Quitar de lectura activa", systemImage: "minus.circle")
            }
        }
    }

    private func entryDisplayTitle(_ entry: ActiveReadingEntry) -> String {
        let base = entry.seriesTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let label = entry.volume.volumeLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
              !label.isEmpty
        else {
            return base.isEmpty ? entry.volume.title : base
        }
        let lowerBase = base.lowercased()
        let lowerLabel = label.lowercased()
        if lowerBase.contains(lowerLabel) || lowerBase.contains("tomo") || lowerBase.contains("vol") {
            return base
        }
        return "\(base) - \(label)"
    }

    private func relativeDateLabel(_ date: Date?) -> String {
        guard let date else { return "Reciente" }
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days <= 0 { return "Hoy" }
        if days == 1 { return "Hace 1 Día" }
        return "Hace \(days) Días"
    }
}

private struct CompletedListSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let entries: [ActiveReadingEntry]

    var body: some View {
        NavigationStack {
            List(entries) { entry in
                Button {
                    dismiss()
                    appState.openReader(for: entry.volume)
                } label: {
                    HStack(spacing: 12) {
                        CoverImageView(path: entry.volume.thumbnailPath ?? entry.volume.coverPath)
                            .aspectRatio(2 / 3, contentMode: .fill)
                            .frame(width: 48, height: 70)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.seriesTitle)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(entry.volume.volumeLabel ?? entry.volume.title)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text("100%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Completados")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo") { dismiss() }
                }
            }
        }
    }
}

public struct SearchView: View {
    @Environment(AppState.self) private var appState
    @State private var query: String = ""

    public init() {}

    private var matchingVolumes: [Volume] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return appState.volumes }
        return appState.volumes.filter { vol in
            let series = appState.seriesTitle(for: vol).lowercased()
            return vol.title.lowercased().contains(trimmed)
                || (vol.volumeLabel?.lowercased().contains(trimmed) ?? false)
                || series.contains(trimmed)
        }
    }

    public var body: some View {
        List {
            if matchingVolumes.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ForEach(matchingVolumes) { volume in
                    let pct = Int((appState.progressByVolumeId[volume.id]?.completionPercent ?? 0).rounded())
                    Button {
                        appState.openReader(for: volume)
                    } label: {
                        HStack(spacing: 12) {
                            CoverImageView(path: volume.thumbnailPath ?? volume.coverPath)
                                .aspectRatio(2 / 3, contentMode: .fill)
                                .frame(width: 46, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(appState.seriesTitle(for: volume))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(volume.volumeLabel ?? volume.title)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if pct > 0 {
                                    Text("\(pct)%")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                    }
                }
            }
        }
        .navigationTitle("Buscar")
        .searchable(text: $query, prompt: "Series, tomos o colecciones")
    }
}

private struct CoverCardPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

// MARK: - Explorer-Style Library Helpers (Details sheet + stacked covers)

private struct LibraryItemDetails: Identifiable {
    let id = UUID()
    let title: String
    let kind: String
    let sizeBytes: Int64
    let importedAt: Date?
    let readingSeconds: Int
    let extraLabel: String
    let extraValue: String
    let coverPath: String?
}

private func fileSizeBytes(for path: String?) -> Int64 {
    guard let path, !path.isEmpty else { return 0 }
    let attrs = try? FileManager.default.attributesOfItem(atPath: path)
    return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
}

private func formatByteSize(_ bytes: Int64) -> String {
    guard bytes > 0 else { return "No local" }
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useMB, .useGB, .useKB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: bytes)
}

private struct StackedFolderCover: View {
    let coverPaths: [String?]

    var body: some View {
        let back1 = coverPaths.count > 1 ? coverPaths[1] : nil
        let back2 = coverPaths.count > 2 ? coverPaths[2] : back1
        let front = coverPaths.first ?? nil

        ZStack {
            if back2 != nil {
                CoverImageView(path: back2)
                    .aspectRatio(2 / 3, contentMode: .fill)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .scaleEffect(0.88)
                    .offset(y: -10)
                    .opacity(0.65)
            }
            if back1 != nil {
                CoverImageView(path: back1)
                    .aspectRatio(2 / 3, contentMode: .fill)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .scaleEffect(0.94)
                    .offset(y: -5)
                    .opacity(0.85)
            }
            CoverImageView(path: front)
                .aspectRatio(2 / 3, contentMode: .fill)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 8, x: 0, y: 4)
        }
    }
}

private struct LibraryDetailsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let details: LibraryItemDetails

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 16) {
                        CoverImageView(path: details.coverPath)
                            .aspectRatio(2 / 3, contentMode: .fill)
                            .frame(width: 68, height: 100)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(details.title)
                                .font(.headline)
                            Text(details.kind)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Información") {
                    LabeledContent("Peso", value: formatByteSize(details.sizeBytes))
                    LabeledContent("Fecha de importación", value: details.importedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Desconocida")
                    LabeledContent("Tiempo de lectura", value: formatCompactDuration(details.readingSeconds))
                    LabeledContent(details.extraLabel, value: details.extraValue)
                }
            }
            .navigationTitle("Detalles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - LibraryView (File-Explorer Grid with Stacked Folders & Long-Press Context Menus)

public struct LibraryView: View {
    @Environment(AppState.self) private var appState
    @State private var searchText: String = ""
    @State private var newCollectionName: String = ""
    @State private var showNewCollectionAlert = false
    @State private var selectedDetails: LibraryItemDetails?
    @State private var collectionToDelete: CollectionItem?

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    public init() {}

    private var visibleCollections: [CollectionItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.collections.filter { col in
            q.isEmpty || col.name.lowercased().contains(q)
        }
    }

    private var rootSeries: [Series] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.seriesList.filter { s in
            s.collectionId == nil && (q.isEmpty || s.title.lowercased().contains(q))
        }
    }

    public var body: some View {
        ScrollView {
            if visibleCollections.isEmpty && rootSeries.isEmpty {
                ContentUnavailableView(
                    "Biblioteca vacía",
                    systemImage: "books.vertical",
                    description: Text("Copiá archivos CBZ, CBR o PDF en la carpeta Importar o usá la pestaña Importar.")
                )
                .padding(.top, 80)
            } else {
                LazyVGrid(columns: columns, spacing: 22) {
                    // Folders (Collections) — if a collection has only 1 series, open its volumes directly (no redundant nested folder)
                    ForEach(visibleCollections) { col in
                        let colSeries = appState.seriesList.filter { $0.collectionId == col.id }
                        let colSeriesIds = Set(colSeries.map(\.id))
                        let colVolumes = appState.volumes.filter { colSeriesIds.contains($0.seriesId) }
                        let covers = colVolumes.prefix(3).map { $0.coverPath ?? $0.thumbnailPath }

                        NavigationLink {
                            if colSeries.count == 1, let singleSeries = colSeries.first {
                                SeriesVolumesGridView(series: singleSeries)
                            } else {
                                CollectionExplorerView(collection: col)
                            }
                        } label: {
                            folderTile(title: col.name, count: colVolumes.count, isCollection: true, covers: covers)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                selectedDetails = LibraryItemDetails(
                                    title: col.name,
                                    kind: "Carpeta / Colección",
                                    sizeBytes: colVolumes.reduce(0) { $0 + appState.localFileSizeBytes(for: $1) },
                                    importedAt: col.createdAtUtc,
                                    readingSeconds: totalReadingSeconds(for: colVolumes.map(\.id)),
                                    extraLabel: "Títulos",
                                    extraValue: "\(colVolumes.count)",
                                    coverPath: covers.first ?? nil
                                )
                            } label: {
                                Label("Ver detalles", systemImage: "info.circle")
                            }

                            Divider()

                            Button(role: .destructive) {
                                collectionToDelete = col
                            } label: {
                                Label("Eliminar carpeta", systemImage: "trash")
                            }
                        }
                    }

                    // Ungrouped Series (Mangas) as stacked folders
                    ForEach(rootSeries) { series in
                        let vols = appState.volumes
                            .filter { $0.seriesId == series.id }
                            .sorted(by: { $0.displayOrder < $1.displayOrder })
                        let covers = vols.prefix(3).map { $0.coverPath ?? $0.thumbnailPath }

                        NavigationLink {
                            SeriesVolumesGridView(series: series)
                        } label: {
                            folderTile(title: series.title, count: vols.count, isCollection: false, covers: covers)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                selectedDetails = LibraryItemDetails(
                                    title: series.title,
                                    kind: "Manga / Serie",
                                    sizeBytes: vols.reduce(0) { $0 + appState.localFileSizeBytes(for: $1) },
                                    importedAt: series.createdAtUtc,
                                    readingSeconds: totalReadingSeconds(for: vols.map(\.id)),
                                    extraLabel: "Tomos",
                                    extraValue: "\(vols.count)",
                                    coverPath: covers.first ?? nil
                                )
                            } label: {
                                Label("Ver detalles", systemImage: "info.circle")
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
        }
        .searchable(text: $searchText, prompt: "Buscar manga o carpeta")
        .navigationTitle("Biblioteca")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ImportView()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .accessibilityLabel("Importar mangas")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNewCollectionAlert = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .accessibilityLabel("Nueva carpeta")
            }
            ToolbarItem(placement: .topBarTrailing) {
                ProfileMenuButton()
            }
        }
        .alert("Nueva carpeta / colección", isPresented: $showNewCollectionAlert) {
            TextField("Nombre", text: $newCollectionName)
            Button("Cancelar", role: .cancel) { newCollectionName = "" }
            Button("Crear") {
                let name = newCollectionName
                newCollectionName = ""
                Task { await appState.createCollection(name: name) }
            }
        }
        .confirmationDialog(
            "¿Eliminar carpeta?",
            isPresented: Binding(get: { collectionToDelete != nil }, set: { if !$0 { collectionToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Eliminar carpeta (conserva los tomos)", role: .destructive) {
                if let col = collectionToDelete {
                    Task { await appState.deleteCollection(col) }
                }
                collectionToDelete = nil
            }
            Button("Cancelar", role: .cancel) { collectionToDelete = nil }
        }
        .sheet(item: $selectedDetails) { details in
            LibraryDetailsSheet(details: details)
        }
    }

    private func folderTile(title: String, count: Int, isCollection: Bool, covers: [String?]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            StackedFolderCover(coverPaths: covers)
                .frame(maxWidth: .infinity)
                .aspectRatio(2 / 3, contentMode: .fit)
                .padding(.top, 10)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text(count == 1 ? "1 título" : "\(count) títulos")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func totalReadingSeconds(for volumeIds: [UUID]) -> Int {
        let idSet = Set(volumeIds)
        return appState.statsSummary.recentSessions
            .filter { idSet.contains($0.volumeId) }
            .reduce(0) { $0 + $1.activeSeconds }
    }
}

private struct CollectionExplorerView: View {
    @Environment(AppState.self) private var appState
    let collection: CollectionItem
    @State private var selectedDetails: LibraryItemDetails?

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    private var seriesInCollection: [Series] {
        appState.seriesList.filter { $0.collectionId == collection.id }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 22) {
                ForEach(seriesInCollection) { series in
                    let vols = appState.volumes
                        .filter { $0.seriesId == series.id }
                        .sorted(by: { $0.displayOrder < $1.displayOrder })
                    let covers = vols.prefix(3).map { $0.coverPath ?? $0.thumbnailPath }

                    NavigationLink {
                        SeriesVolumesGridView(series: series)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            StackedFolderCover(coverPaths: covers)
                                .aspectRatio(2 / 3, contentMode: .fit)
                                .padding(.top, 10)
                            Text(series.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(vols.count == 1 ? "1 título" : "\(vols.count) títulos")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            let idSet = Set(vols.map(\.id))
                            let secs = appState.statsSummary.recentSessions
                                .filter { idSet.contains($0.volumeId) }
                                .reduce(0) { $0 + $1.activeSeconds }
                            selectedDetails = LibraryItemDetails(
                                title: series.title,
                                kind: "Manga / Serie",
                                sizeBytes: vols.reduce(0) { $0 + appState.localFileSizeBytes(for: $1) },
                                importedAt: series.createdAtUtc,
                                readingSeconds: secs,
                                extraLabel: "Tomos",
                                extraValue: "\(vols.count)",
                                coverPath: covers.first ?? nil
                            )
                        } label: {
                            Label("Ver detalles", systemImage: "info.circle")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .navigationTitle(collection.name)
        .sheet(item: $selectedDetails) { details in
            LibraryDetailsSheet(details: details)
        }
    }
}

private struct SeriesVolumesGridView: View {
    @Environment(AppState.self) private var appState
    let series: Series
    @State private var selectedDetails: LibraryItemDetails?
    @State private var volumeToDelete: Volume?
    @State private var volumeToRelink: Volume?
    @State private var volumeToReorder: Volume?
    @State private var manualOrderText: String = ""
    @State private var showRelinkImporter = false

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    private var volumes: [Volume] {
        appState.volumes
            .filter { $0.seriesId == series.id }
            .sorted(by: { $0.displayOrder < $1.displayOrder })
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 22) {
                ForEach(volumes) { volume in
                    let size = appState.localFileSizeBytes(for: volume)
                    let sizeLabel = size > 0 ? formatByteSize(size) : "Sincronizado (sin archivo local)"
                    let pagesLabel = volume.pageCount > 0 ? "\(volume.pageCount) páginas" : volume.format.rawValue

                    Button {
                        appState.openReader(for: volume)
                    } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            CoverImageView(path: volume.coverPath ?? volume.thumbnailPath)
                                .aspectRatio(2 / 3, contentMode: .fill)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .shadow(color: .black.opacity(0.22), radius: 7, x: 0, y: 4)

                            Text(volume.volumeLabel ?? volume.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            Text("\(sizeLabel) · \(pagesLabel)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            appState.openReader(for: volume)
                        } label: {
                            Label("Leer", systemImage: "book.open")
                        }

                        Button {
                            let secs = appState.statsSummary.recentSessions
                                .filter { $0.volumeId == volume.id }
                                .reduce(0) { $0 + $1.activeSeconds }
                            selectedDetails = LibraryItemDetails(
                                title: volume.volumeLabel ?? volume.title,
                                kind: "Tomo (\(volume.format.rawValue))",
                                sizeBytes: size,
                                importedAt: volume.sync.updatedAtUtc,
                                readingSeconds: secs,
                                extraLabel: "Páginas",
                                extraValue: "\(volume.pageCount)",
                                coverPath: volume.coverPath ?? volume.thumbnailPath
                            )
                        } label: {
                            Label("Ver detalles", systemImage: "info.circle")
                        }

                        Menu("Asignar a carpeta") {
                            Button("Sin carpeta") {
                                Task { await appState.assignVolume(volume, toCollectionId: nil) }
                            }
                            ForEach(appState.collections) { col in
                                Button(col.name) {
                                    Task { await appState.assignVolume(volume, toCollectionId: col.id) }
                                }
                            }
                        }

                        Button {
                            volumeToRelink = volume
                            showRelinkImporter = true
                        } label: {
                            Label("Reubicar archivo", systemImage: "folder")
                        }

                        Button {
                            volumeToReorder = volume
                            manualOrderText = String(volume.displayOrder)
                        } label: {
                            Label("Corregir orden", systemImage: "arrow.up.arrow.down")
                        }

                        Button {
                            Task { await appState.copyToManagedLibrary(volume) }
                        } label: {
                            Label("Copiar a biblioteca administrada", systemImage: "doc.on.doc")
                        }

                        Divider()

                        Button(role: .destructive) {
                            volumeToDelete = volume
                        } label: {
                            Label("Eliminar de la biblioteca", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .navigationTitle(series.title)
        .sheet(item: $selectedDetails) { details in
            LibraryDetailsSheet(details: details)
        }
        .confirmationDialog(
            "¿Eliminar de la biblioteca?",
            isPresented: Binding(get: { volumeToDelete != nil }, set: { if !$0 { volumeToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Eliminar (no borra el archivo original)", role: .destructive) {
                if let vol = volumeToDelete {
                    Task { await appState.deleteVolume(vol) }
                }
                volumeToDelete = nil
            }
            Button("Cancelar", role: .cancel) { volumeToDelete = nil }
        }
        .alert("Corregir orden numérico", isPresented: Binding(get: { volumeToReorder != nil }, set: { if !$0 { volumeToReorder = nil } })) {
            TextField("Número de orden (ej. 12.5)", text: $manualOrderText)
                .keyboardType(.decimalPad)
            Button("Cancelar", role: .cancel) { volumeToReorder = nil }
            Button("Guardar") {
                if let vol = volumeToReorder, let parsed = Double(manualOrderText.replacingOccurrences(of: ",", with: ".")) {
                    Task { await appState.updateVolumeOrder(vol, newOrder: parsed, label: "Tomo \(parsed)") }
                }
                volumeToReorder = nil
            }
        }
        .fileImporter(
            isPresented: $showRelinkImporter,
            allowedContentTypes: [.pdf, .zip, .data],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first, let vol = volumeToRelink else { return }
            Task { await appState.relinkVolume(vol, newURL: url) }
            volumeToRelink = nil
        }
    }
}

// MARK: - ImportView

public struct ImportView: View {
    @Environment(AppState.self) private var appState
    @State private var showFileImporter = false
    @State private var showFolderImporter = false
    @State private var includeSubfolders = true
    @State private var selectedCollectionId: UUID?

    public init() {}

    public var body: some View {
        Form {
            Section("Opciones de importación") {
                Toggle("Incluir subcarpetas", isOn: $includeSubfolders)

                Picker("Colección destino", selection: $selectedCollectionId) {
                    Text("Automática (nombre de carpeta)").tag(UUID?.none)
                    ForEach(appState.collections) { col in
                        Text(col.name).tag(Optional(col.id))
                    }
                }
            }

            Section("Origen") {
                Button {
                    showFileImporter = true
                } label: {
                    Label("Importar archivos (CBZ, CBR, PDF)", systemImage: "doc.badge.plus")
                }
                .disabled(appState.isImporting)

                Button {
                    showFolderImporter = true
                } label: {
                    Label("Importar carpeta completa", systemImage: "folder.badge.plus")
                }
                .disabled(appState.isImporting)
            }

            if appState.isImporting {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Importando y generando portadas JPEG…")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let report = appState.lastImportReport {
                Section("Último resultado") {
                    LabeledContent("Importados / detectados", value: "\(report.results.count)")
                    let dupes = report.results.filter(\.isDuplicate).count
                    if dupes > 0 {
                        LabeledContent("Duplicados omitidos", value: "\(dupes)")
                    }
                    if !report.errors.isEmpty {
                        ForEach(Array(report.errors.enumerated()), id: \.offset) { _, err in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(err.fileName).font(.subheadline.weight(.semibold))
                                Text(err.message).font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Importar")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProfileMenuButton()
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.pdf, .zip, .data],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { await appState.importURLs(urls, targetCollectionId: selectedCollectionId, includeSubfolders: false) }
            }
        }
        .fileImporter(
            isPresented: $showFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result {
                Task { await appState.importURLs(urls, targetCollectionId: selectedCollectionId, includeSubfolders: includeSubfolders) }
            }
        }
    }
}

// MARK: - Shared Cover View

struct CoverImageView: View {
    @Environment(AppState.self) private var appState
    let path: String?

    var body: some View {
        if let uiImage = appState.coverCache.image(for: path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
        } else {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "book.closed")
                        .foregroundStyle(.secondary)
                }
        }
    }
}
