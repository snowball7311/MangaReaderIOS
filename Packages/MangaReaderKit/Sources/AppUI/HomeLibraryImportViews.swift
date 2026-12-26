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
                        // Top Featured Horizontal Cover Carousel (matches tall crisp portrait cards)
                        let heroEntries = continueEntries.isEmpty ? appState.activeTop5 : continueEntries
                        if !heroEntries.isEmpty {
                            let heroWidth = min(max(geometry.size.width * 0.82, 260), 390)
                            let heroHeight = min(heroWidth * 1.38, max(geometry.size.height * 0.60, 340))
                            featuredHeroCarousel(entries: heroEntries, cardWidth: heroWidth, cardHeight: heroHeight)
                                .opacity(appeared ? 1 : 0)
                                .offset(y: appeared || reduceMotion ? 0 : 10)
                        }

                        // Section: Continúa Leyendo (2-row horizontal peeking columns)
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

                        // Section: Completado (2-row horizontal peeking columns + Ver Todo)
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
                            CoverImageView(path: entry.volume.coverPath ?? entry.volume.thumbnailPath)
                                .aspectRatio(contentMode: .fill)
                                .frame(width: cardWidth, height: cardHeight)
                                .clipped()
                                .overlay(
                                    LinearGradient(
                                        stops: [
                                            .init(color: .clear, location: 0.58),
                                            .init(color: .black.opacity(0.86), location: 1.0)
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
                        .shadow(color: .black.opacity(0.24), radius: 14, x: 0, y: 8)
                    }
                    .buttonStyle(CoverCardPressStyle(reduceMotion: reduceMotion))
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        content
                            .scaleEffect(allowScale ? (phase.isIdentity ? 1.0 : 0.96) : 1.0)
                            .opacity(phase.isIdentity ? 1.0 : 0.88)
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

// MARK: - LibraryView

public struct LibraryView: View {
    @Environment(AppState.self) private var appState
    @State private var searchText: String = ""
    @State private var selectedCollectionId: UUID?
    @State private var newCollectionName: String = ""
    @State private var showNewCollectionAlert = false
    @State private var volumeToDelete: Volume?
    @State private var volumeToRelink: Volume?
    @State private var volumeToReorder: Volume?
    @State private var manualOrderText: String = ""
    @State private var showRelinkImporter = false

    public init() {}

    private var filteredVolumes: [Volume] {
        appState.volumes.filter { vol in
            let series = appState.seriesList.first { $0.id == vol.seriesId }
            if let selectedCollectionId, series?.collectionId != selectedCollectionId {
                return false
            }
            if searchText.isEmpty { return true }
            let query = searchText.lowercased()
            return vol.title.lowercased().contains(query)
                || (vol.volumeLabel?.lowercased().contains(query) ?? false)
                || (series?.title.lowercased().contains(query) ?? false)
                || (vol.localPath?.lowercased().contains(query) ?? false)
        }
    }

    public var body: some View {
        List {
            if !appState.collections.isEmpty {
                Section("Colecciones") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            collectionChip(title: "Todas", id: nil)
                            ForEach(appState.collections) { col in
                                collectionChip(title: col.name, id: col.id)
                                    .contextMenu {
                                        Button("Eliminar colección", role: .destructive) {
                                            Task { await appState.deleteCollection(col) }
                                        }
                                    }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
            }

            Section("Tomos (\(filteredVolumes.count))") {
                ForEach(filteredVolumes) { volume in
                    volumeRow(volume)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            appState.openReader(for: volume)
                        }
                        .contextMenu {
                            Button {
                                appState.openReader(for: volume)
                            } label: {
                                Label("Leer", systemImage: "book.open")
                            }

                            Menu("Asignar a colección") {
                                Button("Sin colección") {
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
        }
        .searchable(text: $searchText, prompt: "Buscar obra, tomo o archivo")
        .navigationTitle("Biblioteca")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNewCollectionAlert = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                ProfileMenuButton()
            }
        }
        .alert("Nueva colección", isPresented: $showNewCollectionAlert) {
            TextField("Nombre", text: $newCollectionName)
            Button("Cancelar", role: .cancel) { newCollectionName = "" }
            Button("Crear") {
                let name = newCollectionName
                newCollectionName = ""
                Task { await appState.createCollection(name: name) }
            }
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

    private func collectionChip(title: String, id: UUID?) -> some View {
        let isSelected = selectedCollectionId == id
        return Button(title) {
            selectedCollectionId = id
        }
        .font(.subheadline.weight(isSelected ? .semibold : .regular))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12), in: Capsule())
        .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
    }

    private func volumeRow(_ volume: Volume) -> some View {
        HStack(spacing: 12) {
            CoverImageView(path: volume.thumbnailPath ?? volume.coverPath)
                .frame(width: 44, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(appState.seriesTitle(for: volume))
                    .font(.subheadline.weight(.semibold))
                Text(volume.volumeLabel ?? volume.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text(volume.format.rawValue)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    if volume.isMissing {
                        Text("Archivo faltante")
                            .font(.caption2)
                            .foregroundStyle(.red)
                    } else if volume.needsOrderReview {
                        Text("Revisar orden")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }

            Spacer()

            if let prog = appState.progressByVolumeId[volume.id] {
                Text("\(Int(prog.completionPercent.rounded())) %")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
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
