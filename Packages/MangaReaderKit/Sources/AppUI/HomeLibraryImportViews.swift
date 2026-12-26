import Core
import SwiftUI
import UniformTypeIdentifiers

// MARK: - HomeView (Top 5 Active Readings)

public struct HomeView: View {
    @Environment(AppState.self) private var appState

    private let columns = [
        GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 16)
    ]

    public init() {}

    public var body: some View {
        ScrollView {
            if appState.activeTop5.isEmpty {
                ContentUnavailableView(
                    "Sin lecturas activas",
                    systemImage: "book.open",
                    description: Text("Abrí un tomo y pasá a la segunda página para verlo acá.")
                )
                .padding(.top, 80)
            } else {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(appState.activeTop5) { entry in
                        Button {
                            appState.openReader(for: entry.volume)
                        } label: {
                            VStack(spacing: 8) {
                                CoverImageView(path: entry.volume.thumbnailPath ?? entry.volume.coverPath)
                                    .aspectRatio(2 / 3, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                Text(entry.progress.formattedCompletionLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .center)

                                VStack(spacing: 2) {
                                    Text(entry.seriesTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(entry.volume.volumeLabel ?? entry.volume.title)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Inicio")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProfileMenuButton()
            }
        }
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
