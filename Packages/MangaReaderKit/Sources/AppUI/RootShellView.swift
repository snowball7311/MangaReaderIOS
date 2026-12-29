import Core
import SwiftUI

/// Native iOS 26 4-tab `TabView` wired to `AppState`.
/// Guarantees that tapping Inicio while inside `ProfileView` or `StatsView` always resets `homePath`.
public struct RootShellView: View {
    @State private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        ZStack {
            TabView(selection: Binding(
                get: { appState.selectedTab },
                set: { newTab in
                    HapticManager.selection(enabled: appState.hapticsEnabled)
                    if newTab == .home {
                        appState.resetHomeAndSelect()
                    } else {
                        appState.selectedTab = newTab
                    }
                }
            )) {
                Tab("Leyendo", systemImage: "book.fill", value: .home) {
                    NavigationStack(path: $state.homePath) {
                        HomeView()
                            .navigationDestination(for: HomeRoute.self) { route in
                                switch route {
                                case .profile: ProfileView()
                                case .stats: StatsView()
                                case .starredPages: StarredPagesView()
                                }
                            }
                    }
                }

                Tab("Librería", systemImage: "square.stack.3d.up.fill", value: .library) {
                    NavigationStack {
                        LibraryView()
                    }
                }

                Tab("Ajustes", systemImage: "person.crop.circle", value: .settings) {
                    NavigationStack {
                        SettingsView()
                    }
                }

                Tab("Buscar", systemImage: "magnifyingglass", value: .search, role: .search) {
                    NavigationStack {
                        SearchView()
                    }
                }
            }
            .environment(appState)

            if let volume = appState.activeReaderVolume {
                ReaderView(volume: volume, openingCover: appState.activeReaderOpeningCover)
                    .environment(appState)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .transition(.asymmetric(
                        insertion: .opacity,
                        removal: .opacity.combined(with: .scale(scale: 0.96))
                    ))
                    .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.24), value: appState.activeReaderVolume?.id)
        .preferredColorScheme(appState.themeMode.colorScheme)
        .alert(
            "Aviso",
            isPresented: Binding(
                get: { appState.errorAlertMessage != nil },
                set: { if !$0 { appState.errorAlertMessage = nil } }
            )
        ) {
            Button("Aceptar", role: .cancel) {
                appState.errorAlertMessage = nil
            }
        } message: {
            Text(appState.errorAlertMessage ?? "")
        }
        .task {
            await appState.bootstrap()
        }
        .onChange(of: scenePhase) { _, newPhase in
            appState.handleScenePhase(newPhase)
        }
        .onOpenURL { url in
            appState.handleOpenURL(url)
        }
    }
}
