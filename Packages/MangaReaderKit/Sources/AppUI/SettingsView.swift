import Core
import SwiftUI

public struct SettingsView: View {
    @Environment(AppState.self) private var appState

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        ScrollViewReader { proxy in
            Form {
                Section("Cuenta y perfil") {
                    LabeledContent("Perfil activo", value: appState.currentProfile?.displayName ?? "Invitado")
                    LabeledContent("Proveedor", value: appState.currentProfile?.provider == .google ? "Google" : "Invitado")
                    if let email = appState.currentProfile?.email, !email.isEmpty {
                        LabeledContent("Correo", value: email)
                    }

                    if appState.currentProfile?.provider == .google {
                        Button("Cerrar sesión de Google", role: .destructive) {
                            Task { await appState.signOutGoogle() }
                        }
                    } else {
                        Button("Iniciar sesión con Google") {
                            Task { await appState.signInWithGoogle() }
                        }
                        .buttonStyle(.glassProminent)
                    }

                    Text("Las bases SQLite están separadas físicamente por perfil (invitado y Google nunca se mezclan). Los tokens se guardan en iOS Keychain.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .id(SettingsFocusTarget.accountAndProfile)

                Section("Apariencia") {
                    Picker("Tema", selection: Binding(
                        get: { appState.themeMode },
                        set: { newMode in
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
                }

                Section("Filtro cálido (modo lectura)") {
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

                    Text("Se activa con fade al entrar al lector y se desactiva automáticamente al salir.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Lectura") {
                    Picker("Dirección predeterminada", selection: Binding(
                        get: { appState.defaultDirection },
                        set: {
                            appState.defaultDirection = $0
                            appState.savePreference(key: "defaultDirection", value: $0.rawValue)
                        }
                    )) {
                        Text("Derecha a izquierda (Manga)").tag(ReadingDirection.rtl)
                        Text("Izquierda a derecha (Cómic)").tag(ReadingDirection.ltr)
                    }

                    Toggle("Animación de paso de hoja (3D sutil)", isOn: Binding(
                        get: { appState.pageTurnAnimationEnabled },
                        set: {
                            appState.pageTurnAnimationEnabled = $0
                            appState.savePreference(key: "pageTurnAnimationEnabled", value: String($0))
                        }
                    ))

                    Toggle("Abrir siguiente tomo automáticamente", isOn: Binding(
                        get: { appState.autoOpenNextVolume },
                        set: {
                            appState.autoOpenNextVolume = $0
                            appState.savePreference(key: "autoOpenNextVolume", value: String($0))
                        }
                    ))
                }

                Section("Sincronización en la nube") {
                    if appState.currentProfile?.provider == .google {
                        if let lastSync = appState.lastSyncDate {
                            LabeledContent("Última sincronización", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                        } else {
                            LabeledContent("Estado", value: appState.hasPendingSync ? "Pendiente (sin conexión)" : "Sin sincronizar aún")
                        }
                        if let status = appState.lastSyncStatusMessage, !status.isEmpty {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Button {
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

                Section("Privacidad y almacenamiento") {
                    LabeledContent("Cifrado SQLite", value: "Protección de archivo iOS (SQLCipher pendiente)")
                    LabeledContent("Almacenamiento de sesión", value: "iOS Keychain")
                }
            }
            .navigationTitle("Configuración")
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
}
