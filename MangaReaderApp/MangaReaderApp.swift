import AppUI
import SwiftUI

@main
struct MangaReaderApp: App {
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootShellView()
                .onOpenURL { url in
                    // En Fase 3 se conectará al handler OAuth PKCE de Google.
                    _ = url
                }
                .onChange(of: scenePhase) { _, newPhase in
                    // En Fase 3 se ejecutará flush inmediato de progreso y pausa del monitor de lectura.
                    _ = newPhase
                }
        }
    }
}
