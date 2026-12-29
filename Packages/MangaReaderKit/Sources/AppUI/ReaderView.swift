import Core
import Documents
import SwiftUI
import UIKit

public struct ReaderView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassNamespace

    let volume: Volume
    let openingCover: UIImage?

    @State private var reader: (any ComicArchiveReader)?
    @State private var spreads: [PageSpread] = []
    @State private var currentSpreadIndex: Int = 0
    @State private var totalPages: Int = 0
    @State private var currentProgress: ReadingProgress
    @State private var direction: ReadingDirection = .rtl

    @State private var leftImage: UIImage?
    @State private var rightImage: UIImage?
    @State private var loadError: String?

    @State private var showControls: Bool = false
    @State private var fillScreen: Bool = false
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero
    @State private var dragTranslation: CGFloat = 0
    @State private var dismissOffsetY: CGFloat = 0
    @State private var pageFlipAngle: Double = 0
    @State private var pageFlipAnchor: UnitPoint = .leading

    // Opening cover animation states
    @State private var showOpeningOverlay: Bool = true
    @State private var openingScale: CGFloat = 0.58
    @State private var openingOpacity: Double = 1.0

    // Warm filter fade state
    @State private var activeWarmOpacity: Double = 0

    // Async tasks
    @State private var renderTask: Task<Void, Never>?
    @State private var progressDebounceTask: Task<Void, Never>?
    @State private var controlsAutoHideTask: Task<Void, Never>?

    public init(volume: Volume, openingCover: UIImage?) {
        self.volume = volume
        self.openingCover = openingCover
        _currentProgress = State(initialValue: ReadingProgress(volumeId: volume.id, totalPages: volume.pageCount))
    }

    public var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height

            ZStack {
                Color.black
                    .opacity(max(0.25, 1.0 - Double(dismissOffsetY / 420.0)))
                    .ignoresSafeArea()

                // Manga pages (NEVER Liquid Glass on pages)
                if let loadError {
                    ContentUnavailableView {
                        Label("No se pudo abrir el archivo", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(loadError)
                    } actions: {
                        Button {
                            dismissWithWarmFade()
                        } label: {
                            Text("Volver al inicio")
                                .fontWeight(.semibold)
                                .padding(.horizontal, 8)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .foregroundStyle(.white)
                    .tint(.blue)
                } else {
                    let liveAngle = appState.pageTurnAnimationEnabled && !reduceMotion
                        ? pageFlipAngle + Double(dragTranslation) * 0.14
                        : 0
                    let dismissScale = max(0.84, 1.0 - (dismissOffsetY / 1100.0))

                    spreadContent(isLandscape: isLandscape)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .scaleEffect(zoomScale * dismissScale)
                        .rotation3DEffect(
                            .degrees(liveAngle),
                            axis: (x: 0, y: 1, z: 0),
                            anchor: pageFlipAnchor,
                            perspective: 0.45
                        )
                        .shadow(color: .black.opacity(abs(liveAngle) > 1 ? 0.45 : 0), radius: 18, x: liveAngle > 0 ? -8 : 8, y: 0)
                        .offset(x: panOffset.width + (dragTranslation * 0.2), y: panOffset.height + dismissOffsetY)
                        .ignoresSafeArea()
                        .gesture(zoomGesture)
                        .simultaneousGesture(swipeOrPanGesture)
                        .onTapGesture(count: 2) { location in
                            HapticManager.light(enabled: appState.hapticsEnabled)
                            let targetScale: CGFloat = 2.2
                            withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82)) {
                                if zoomScale > 1.05 {
                                    zoomScale = 1.0
                                    panOffset = .zero
                                    lastPanOffset = .zero
                                } else {
                                    let cx = geometry.size.width / 2
                                    let cy = geometry.size.height / 2
                                    let dx = (cx - location.x) * (targetScale - 1.0)
                                    let dy = (cy - location.y) * (targetScale - 1.0)
                                    let maxX = (geometry.size.width * (targetScale - 1.0)) / 2
                                    let maxY = (geometry.size.height * (targetScale - 1.0)) / 2
                                    let clamped = CGSize(
                                        width: min(max(dx, -maxX), maxX),
                                        height: min(max(dy, -maxY), maxY)
                                    )
                                    zoomScale = targetScale
                                    panOffset = clamped
                                    lastPanOffset = clamped
                                }
                                lastZoomScale = zoomScale
                            }
                            appState.activityMonitor.registerUserInteraction()
                        }
                        .onTapGesture { location in
                            let width = geometry.size.width
                            appState.activityMonitor.registerUserInteraction()
                            if location.x < width * 0.28 {
                                direction == .rtl ? nextSpread() : previousSpread()
                            } else if location.x > width * 0.72 {
                                direction == .rtl ? previousSpread() : nextSpread()
                            } else {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86)) {
                                    showControls.toggle()
                                }
                            }
                        }
                }

                // Non-destructive warm filter overlay with configurable fade
                if appState.warmFilterEnabled && appState.warmFilterIntensity > 0 {
                    Color(red: 1.0, green: 0.82, blue: 0.42)
                        .opacity(activeWarmOpacity)
                        .allowsHitTesting(false)
                        .ignoresSafeArea()
                }

                // Floating Liquid Glass controls layer
                if showControls {
                    controlsOverlay(isLandscape: isLandscape)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }

                // Opening cover zoom animation overlay (responsive across all iPhone sizes)
                if showOpeningOverlay, let cover = openingCover {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        VStack(spacing: 24) {
                            Image(uiImage: cover)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: geometry.size.width * 0.72, maxHeight: geometry.size.height * 0.62)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .shadow(color: .black.opacity(0.45), radius: 20, y: 10)
                                .scaleEffect(openingScale)
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(1.1)
                        }
                        .padding()
                    }
                    .opacity(openingOpacity)
                    .allowsHitTesting(false)
                }
            }
            .onChange(of: isLandscape) { _, newLandscape in
                let anchorPage = spreads.indices.contains(currentSpreadIndex)
                    ? (spreads[currentSpreadIndex].pageIndices.first ?? currentProgress.lastPageIndex)
                    : currentProgress.lastPageIndex
                rebuildSpreads(doublePage: newLandscape)
                if let remapped = spreads.firstIndex(where: { $0.pageIndices.contains(anchorPage) }) {
                    currentSpreadIndex = remapped
                } else {
                    currentSpreadIndex = min(max(currentSpreadIndex, 0), max(spreads.count - 1, 0))
                }
                zoomScale = 1.0
                lastZoomScale = 1.0
                panOffset = .zero
                lastPanOffset = .zero
                renderTask?.cancel()
                renderTask = Task { await renderCurrentSpread() }
            }
            .onChange(of: showControls) { _, visible in
                controlsAutoHideTask?.cancel()
                controlsAutoHideTask = nil
                guard visible, appState.controlsAutoHideMs > 0 else { return }
                let delayMs = appState.controlsAutoHideMs
                controlsAutoHideTask = Task {
                    try? await Task.sleep(for: .milliseconds(delayMs))
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        showControls = false
                    }
                }
            }
            .task {
                direction = appState.seriesDirection(for: volume)
                startWarmFilterFadeIn()
                startOpeningAnimation()
                await openDocument(doublePage: isLandscape)
            }
            .onDisappear {
                controlsAutoHideTask?.cancel()
                renderTask?.cancel()
                progressDebounceTask?.cancel()
                guard loadError == nil, reader != nil else { return }
                let finalProgress = currentProgress
                Task {
                    try? await appState.progressRepo?.upsert(finalProgress)
                }
            }
            .focusable()
            .onKeyPress(.leftArrow) {
                direction == .rtl ? nextSpread() : previousSpread()
                return .handled
            }
            .onKeyPress(.rightArrow) {
                direction == .rtl ? previousSpread() : nextSpread()
                return .handled
            }
            .onKeyPress(.space) {
                nextSpread()
                return .handled
            }
            .onKeyPress("h") {
                withAnimation(.easeInOut(duration: 0.18)) { showControls.toggle() }
                return .handled
            }
            .onKeyPress(.escape) {
                dismissWithWarmFade()
                return .handled
            }
        }
        .statusBarHidden(!showControls)
    }

    // MARK: - Spread Content

    @ViewBuilder
    private func spreadContent(isLandscape: Bool) -> some View {
        let spread = spreads.indices.contains(currentSpreadIndex) ? spreads[currentSpreadIndex] : nil
        if let spread, spread.isDouble {
            HStack(spacing: 0) {
                pageSlot(image: leftImage, pageIndex: spread.leftPageIndex, badgeAlignment: .bottomLeading)
                // Subtle center book spine fold gradient
                LinearGradient(
                    colors: [.black.opacity(0.0), .black.opacity(0.28), .black.opacity(0.0)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 14)
                pageSlot(image: rightImage, pageIndex: spread.rightPageIndex, badgeAlignment: .bottomTrailing)
            }
        } else {
            let singleIndex = spread?.rightPageIndex ?? spread?.leftPageIndex ?? currentProgress.lastPageIndex
            let singleImage = spread?.rightPageIndex != nil ? rightImage : leftImage
            pageSlot(image: singleImage, pageIndex: singleIndex, badgeAlignment: .bottomTrailing)
        }
    }

    @ViewBuilder
    private func pageSlot(image: UIImage?, pageIndex: Int?, badgeAlignment: Alignment) -> some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: fillScreen ? .fill : .fit)
                    .overlay(alignment: badgeAlignment) {
                        if let pageIndex {
                            Text("\(pageIndex + 1)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .padding(8)
                        }
                    }
                    .clipped()
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Floating Liquid Glass Controls

    private func controlsOverlay(isLandscape: Bool) -> some View {
        VStack {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        dismissWithWarmFade()
                    } label: {
                        Image(systemName: "xmark")
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.glass)
                    .glassEffectID("close", in: glassNamespace)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(appState.seriesTitle(for: volume))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(headerIndicatorText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.clear, in: Capsule())
                    .glassEffectID("title", in: glassNamespace)

                    Spacer()

                    Button {
                        let currentIdx = currentProgress.lastPageIndex
                        appState.toggleStarredPage(volume: volume, pageIndex: currentIdx)
                    } label: {
                        let starred = appState.isPageStarred(volume: volume, pageIndex: currentProgress.lastPageIndex)
                        Image(systemName: starred ? "star.fill" : "star")
                            .foregroundStyle(starred ? .yellow : .primary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.glass)
                    .glassEffectID("star", in: glassNamespace)
                    .accessibilityLabel("Destacar página")

                    Button {
                        direction = (direction == .rtl) ? .ltr : .rtl
                        rebuildSpreads(doublePage: isLandscape)
                    } label: {
                        Text(direction.rawValue)
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                    }
                    .buttonStyle(.glass)
                    .glassEffectID("dir", in: glassNamespace)
                }
                .padding(.horizontal)
                .padding(.top, 8)
            }

            Spacer()

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Slider(
                        value: Binding(
                            get: { Double(currentSpreadIndex) },
                            set: { jumpToSpread(Int($0.rounded())) }
                        ),
                        in: 0...Double(max(spreads.count - 1, 0))
                    )
                    .tint(.white)

                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.84)) {
                            if zoomScale > 1.05 {
                                zoomScale = 1.0
                                lastZoomScale = 1.0
                                panOffset = .zero
                                lastPanOffset = .zero
                            } else {
                                fillScreen.toggle()
                            }
                        }
                        appState.activityMonitor.registerUserInteraction()
                    } label: {
                        Text(zoomScale > 1.05 ? "1x" : (fillScreen ? "Encajar" : "Llenar"))
                            .font(.caption.weight(.semibold))
                            .frame(minWidth: 52)
                    }
                    .buttonStyle(.glass)
                    .glassEffectID("fit", in: glassNamespace)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(.clear.interactive(), in: Capsule())
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
        }
    }

    private var headerIndicatorText: String {
        let safeTotal = max(totalPages, 1)
        let spread = spreads.indices.contains(currentSpreadIndex) ? spreads[currentSpreadIndex] : nil
        let pct = Int(ReadingSessionTracker.completionPercent(pageIndex: currentProgress.lastPageIndex, totalPages: safeTotal).rounded())
        if let spread, let left = spread.leftPageIndex, let right = spread.rightPageIndex {
            let low = min(left, right) + 1
            let high = max(left, right) + 1
            return "Páginas \(low)-\(high) / \(safeTotal) (\(pct) %)"
        }
        return "Página \(currentProgress.lastPageIndex + 1) / \(safeTotal) (\(pct) %)"
    }

    // MARK: - Gestures

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let newScale = min(max(lastZoomScale * value, 0.5), 4.0)
                zoomScale = newScale
            }
            .onEnded { _ in
                lastZoomScale = zoomScale
                if zoomScale <= 1.0 {
                    withAnimation(.easeOut(duration: 0.15)) {
                        zoomScale = 1.0
                        lastZoomScale = 1.0
                        panOffset = .zero
                        lastPanOffset = .zero
                    }
                }
                appState.activityMonitor.registerUserInteraction()
            }
    }

    private var swipeOrPanGesture: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .local)
            .onChanged { value in
                if zoomScale > 1.05 {
                    panOffset = CGSize(
                        width: lastPanOffset.width + value.translation.width,
                        height: lastPanOffset.height + value.translation.height
                    )
                    return
                }

                let dx = value.translation.width
                let dy = value.translation.height
                if dy > 0 && abs(dy) > abs(dx) {
                    // Pulling downward to close reader
                    dismissOffsetY = dy
                    dragTranslation = 0
                } else if abs(dx) > abs(dy) {
                    dismissOffsetY = 0
                    pageFlipAnchor = dx < 0 ? .leading : .trailing
                    dragTranslation = dx * 0.65
                }
            }
            .onEnded { value in
                if zoomScale > 1.05 {
                    lastPanOffset = panOffset
                    appState.activityMonitor.registerUserInteraction()
                    return
                }

                let dx = value.translation.width
                let dy = value.translation.height

                // Pull down to dismiss back to main menu
                if dy > 110 && abs(dy) > abs(dx) {
                    dismissWithWarmFade()
                    return
                }

                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    dismissOffsetY = 0
                    dragTranslation = 0
                }

                guard abs(dx) > 45 && abs(dx) > abs(dy) else { return }
                appState.activityMonitor.registerUserInteraction()
                if dx < 0 {
                    direction == .rtl ? previousSpread() : nextSpread()
                } else {
                    direction == .rtl ? nextSpread() : previousSpread()
                }
            }
    }

    // MARK: - Document Loading & Preload

    private func openDocument(doublePage: Bool) async {
        guard let url = await appState.importService?.resolveFileURL(for: volume)
            ?? volume.localPath.flatMap({ $0.isEmpty ? nil : URL(fileURLWithPath: $0) })
        else {
            loadError = "Este tomo está sincronizado desde otro dispositivo, pero el archivo no se encuentra en este iPhone. Importalo para leerlo acá."
            dismissOpeningOverlay()
            return
        }

        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        guard FileManager.default.fileExists(atPath: url.path) else {
            loadError = "No se encontró el archivo original en este iPhone. Si lo sincronizaste desde Windows, importalo acá para poder leerlo."
            dismissOpeningOverlay()
            return
        }

        do {
            let opened = try DocumentReaderFactory.makeReader(for: url)
            self.reader = opened
            let count = try await opened.pageCount
            self.totalPages = count

            let existing = try? await appState.progressRepo?.fetch(volumeId: volume.id)
            let tracked = ReadingSessionTracker.onVolumeOpened(volumeId: volume.id, existingProgress: existing, totalPages: count)
            self.currentProgress = tracked.progress
            for ev in tracked.emittedEvents {
                try? await appState.eventRepo?.append(ev)
            }

            if let sessionRepo = appState.sessionRepo {
                appState.activityMonitor.start(volumeId: volume.id, sessionRepo: sessionRepo)
            }

            rebuildSpreads(doublePage: doublePage)
            if let idx = spreads.firstIndex(where: { $0.pageIndices.contains(currentProgress.lastPageIndex) }) {
                currentSpreadIndex = idx
            }
            await renderCurrentSpread()
            dismissOpeningOverlay()
        } catch {
            loadError = error.localizedDescription
            await LocalErrorLogger.shared.log(error.localizedDescription, context: "ReaderView.openDocument")
            dismissOpeningOverlay()
        }
    }

    private func rebuildSpreads(doublePage: Bool) {
        let count = max(totalPages, volume.pageCount)
        let descriptors = (0..<count).map { PageDescriptor(index: $0, width: 1000, height: 1500) }
        spreads = SpreadCalculator.buildSpreads(pages: descriptors, direction: direction, doublePageEnabled: doublePage)
    }

    private func nextSpread() {
        guard currentSpreadIndex + 1 < spreads.count else { return }
        animatePageFlip(forward: true, targetIndex: currentSpreadIndex + 1)
    }

    private func previousSpread() {
        guard currentSpreadIndex > 0 else { return }
        animatePageFlip(forward: false, targetIndex: currentSpreadIndex - 1)
    }

    private func animatePageFlip(forward: Bool, targetIndex: Int) {
        guard appState.pageTurnAnimationEnabled && !reduceMotion else {
            jumpToSpread(targetIndex)
            return
        }

        let isRTL = (direction == .rtl)
        let exitAngle: Double = (forward == isRTL) ? 72 : -72
        pageFlipAnchor = (forward == isRTL) ? .trailing : .leading

        withAnimation(.easeIn(duration: 0.14)) {
            pageFlipAngle = exitAngle
        }

        Task {
            try? await Task.sleep(for: .milliseconds(135))
            jumpToSpread(targetIndex)
            pageFlipAngle = -exitAngle * 0.65
            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                pageFlipAngle = 0
            }
        }
    }

    private func jumpToSpread(_ index: Int) {
        let clamped = min(max(index, 0), max(spreads.count - 1, 0))
        currentSpreadIndex = clamped
        guard spreads.indices.contains(clamped) else { return }

        let targetPage = spreads[clamped].pageIndices.first ?? 0
        let update = ReadingSessionTracker.onPageViewed(
            volumeId: volume.id,
            pageIndex: targetPage,
            totalPages: totalPages,
            currentProgress: currentProgress
        )
        let hadMilestone = update.emittedEvents.contains { $0.eventType == .validReadStarted || $0.eventType == .completed }
        currentProgress = update.progress

        for ev in update.emittedEvents {
            Task { try? await appState.eventRepo?.append(ev) }
        }

        if hadMilestone {
            flushProgressImmediately()
        } else {
            scheduleDebouncedProgressSave()
        }

        renderTask?.cancel()
        renderTask = Task { await renderCurrentSpread() }
    }

    private func renderCurrentSpread() async {
        guard let reader, spreads.indices.contains(currentSpreadIndex) else { return }
        let spread = spreads[currentSpreadIndex]

        async let leftData: Data? = loadPageData(index: spread.leftPageIndex, from: reader)
        async let rightData: Data? = loadPageData(index: spread.rightPageIndex, from: reader)
        let (lBytes, rBytes) = await (leftData, rightData)

        guard !Task.isCancelled else { return }
        self.leftImage = lBytes.flatMap(UIImage.init(data:))
        self.rightImage = rBytes.flatMap(UIImage.init(data:))

        // Preload 2 spreads ahead + 1 behind
        let preloadIndices = [currentSpreadIndex + 1, currentSpreadIndex + 2, currentSpreadIndex - 1]
            .filter { spreads.indices.contains($0) }
        Task.detached(priority: .utility) { [spreads] in
            for idx in preloadIndices {
                for pageIdx in spreads[idx].pageIndices {
                    _ = await self.loadPageData(index: pageIdx, from: reader)
                }
            }
        }
    }

    private func loadPageData(index: Int?, from reader: any ComicArchiveReader) async -> Data? {
        guard let index else { return nil }
        let key = "\(volume.id.uuidString.lowercased())_\(index)"
        if let cached = await appState.imageCache.imageData(for: key) {
            return cached
        }
        guard let data = try? await reader.pageData(at: index) else { return nil }
        await appState.imageCache.insert(data, for: key)
        return data
    }

    private func scheduleDebouncedProgressSave() {
        progressDebounceTask?.cancel()
        let snapshot = currentProgress
        progressDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            try? await appState.progressRepo?.upsert(snapshot)
        }
    }

    private func flushProgressImmediately() {
        progressDebounceTask?.cancel()
        guard loadError == nil, reader != nil else { return }
        let snapshot = currentProgress
        Task { try? await appState.progressRepo?.upsert(snapshot) }
    }

    // MARK: - Animations

    private func startOpeningAnimation() {
        guard openingCover != nil else {
            showOpeningOverlay = false
            return
        }
        if reduceMotion {
            openingScale = 1.0
            return
        }
        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.26)) {
            openingScale = 1.0
        }
    }

    private func dismissOpeningOverlay() {
        guard showOpeningOverlay else { return }
        if reduceMotion {
            showOpeningOverlay = false
            return
        }
        withAnimation(.easeOut(duration: 0.22)) {
            openingScale = 1.08
            openingOpacity = 0.0
        }
        Task {
            try? await Task.sleep(for: .milliseconds(230))
            showOpeningOverlay = false
        }
    }

    private func startWarmFilterFadeIn() {
        guard appState.warmFilterEnabled else {
            activeWarmOpacity = 0
            return
        }
        let target = appState.warmFilterIntensity * 0.28
        let duration = reduceMotion ? 0 : Double(appState.warmFilterFadeDurationMs) / 1000.0
        withAnimation(.easeInOut(duration: duration)) {
            activeWarmOpacity = target
        }
    }

    private func dismissWithWarmFade() {
        flushProgressImmediately()
        let fadeMs = reduceMotion ? 0 : min(max(appState.warmFilterFadeDurationMs, 140), 260)
        let duration = Double(fadeMs) / 1000.0
        withAnimation(.easeOut(duration: duration)) {
            activeWarmOpacity = 0
            dismissOffsetY = 0
        }
        appState.closeReader()
    }
}
