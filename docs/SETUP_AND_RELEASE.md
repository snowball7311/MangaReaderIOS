# MangaReader iOS — Guía de configuración, compilación y publicación

## 1. Google Cloud Console (OAuth 2.0 iOS)
1. Creá o abrí un proyecto en Google Cloud Console.
2. En **APIs y servicios → Pantalla de consentimiento de OAuth**, configurá los scopes `openid`, `email` y `profile`.
3. En **Credenciales → Crear credenciales → ID de cliente OAuth**:
   - Tipo de aplicación: **iOS**
   - Bundle ID: `com.erick.mangareader`
   - No se genera ni se incluye `client_secret` en el binario.
4. Copiá el **Client ID** y su versión invertida (**Reversed Client ID**).
5. Duplicá `Config/Local.xcconfig.example` como `Config/Local.xcconfig` (ignorado por Git) y completá `GOOGLE_CLIENT_ID` y `GOOGLE_REVERSED_CLIENT_ID`.

## 2. Icono de la app (iOS 26)
- Exportá el PNG transparente (1024×1024 px) del manga abierto en las 3 variantes dentro de `MangaReaderApp/Assets.xcassets/AppIcon.appiconset/` (claro, oscuro y *tinted*) y agregá el campo `"filename"` en `Contents.json`.

## 3. Compilar y correr pruebas sin Mac (GitHub Actions)
1. Subí este repositorio a GitHub (verificando que `Config/Local.xcconfig` NO esté incluido).
2. El workflow `.github/workflows/ios-build.yml` corre en `macos-latest`:
   - Instala `xcodegen` y genera `MangaReader.xcodeproj` desde `project.yml`.
   - Resuelve `GRDB.swift`, `ZIPFoundation` y `UnrarKit` (`v2.11`).
   - Compila `MangaReaderApp` para simulador iOS 26 (sin firma).
   - Ejecuta `CoreTests`, `DataTests` y `DocumentsTests` (Swift Testing).

## 4. TestFlight y App Store
1. En una Mac con Xcode 26 y membresía **Apple Developer Program**:
   - Configurá `Config/Local.xcconfig`.
   - Ejecutá `xcodegen generate --spec project.yml`.
   - Abrí `MangaReader.xcodeproj` y asigná tu *Team* en Signing & Capabilities.
2. Validá en dispositivo físico: `.cbz`, `.cbr` RAR5 sólido, `.pdf`, apertura repetida del mismo tomo, RTL/LTR, Top 5, filtro cálido, pausa 2 min, perfiles Invitado ↔ Google y *Reduce Transparency* / *Increase Contrast*.
3. **Copyright:** usá únicamente portadas propias o libres de derechos en las capturas de App Store.
4. `Product → Archive → Distribute App → TestFlight & App Store`.
