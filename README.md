# 📚 MangaReader iOS

<p align="center">
  <strong>Tu biblioteca de mangas y cómics en iOS, pensada para leer sin distracciones y sincronizar tu progreso entre dispositivos.</strong>
</p>

<p align="center">
  <code>iOS 26</code> · <code>Swift 6.2</code> · <code>SwiftUI</code> · <code>Google Drive appDataFolder</code> · <code>Windows Companion (Próximamente)</code>
</p>

**MangaReader** nació como una herramienta personal para leer tomos completos en formato digital con la misma fluidez que un libro físico — respetando el orden natural de lectura, cuidando la vista y llevando registro real del tiempo dedicado a cada serie.

Hoy funciona en **iPhone (iOS 26)** y comparte el mismo contrato de datos con la versión de escritorio para **Windows (próximamente)**, para que puedas empezar un tomo en la PC y continuarlo exactamente donde lo dejaste desde el teléfono.

## ✨ Qué ofrece

- **Lector nativo para manga y cómic**
  - Soporte para archivos **CBZ**, **CBR** y **PDF**.
  - Dirección de lectura **RTL (derecha a izquierda)** y **LTR (izquierda a derecha)**.
  - Modo de página simple y doble página (*spreads*), respetando portadas y páginas apaisadas.
  - Transiciones suaves, filtro cálido regulable para lectura nocturna y memoria caché para pasar páginas sin tirones.

- **Importación simple desde la app Archivos**
  - Integrado con la carpeta `Importar/` dentro de **Archivos → En mi iPhone → MangaReader**.
  - Copiá tus tomos ahí y la app los detecta, importa, genera portadas y los organiza automáticamente al abrirse o volver a primer plano.

- **Identificación inteligente de contenido (3 niveles)**
  - No depende únicamente del hash binario del archivo: si dos CBZ fueron recomprimidos distinto pero tienen las mismas páginas, la app los reconoce igual.
  - **Nivel 1:** UUID lógico compartido (`volume_id` / `series_id`).
  - **Nivel 2:** `fileHash` (SHA-256 binario) + `contentHash` determinista calculado sobre los hashes ordenados de cada página.
  - **Nivel 3:** Huella perceptual **dHash** (64 bits en páginas muestreadas) para advertir posibles coincidencias visuales sin fusionar archivos por error.

- **Biblioteca separada del archivo físico**
  - Un tomo puede aparecer en tu biblioteca sincronizada aunque todavía no esté copiado en ese iPhone.
  - Si intentás abrirlo sin el archivo local, la app te avisa con claridad y te deja volver al inicio **sin perder ni sobrescribir** tu progreso sincronizado.
  - Cuando importás ese archivo más adelante, se vincula automáticamente al registro existente conservando estadísticas, carátula y página actual.

- **Perfil Google y estadísticas de lectura**
  - Inicio de sesión con **Google OAuth 2.0**, persistencia de sesión y avatar en caché por cuenta.
  - Perfiles locales independientes (incluyendo modo **Invitado**).
  - Registro del tiempo real de lectura activa, sesiones recientes y desglose por serie y colección.

## 🔄 Sincronización con Windows *(próximamente)*

MangaReader está diseñado desde cero como un **ecosistema multiplataforma**, no como dos apps aisladas:

- Ambas versiones utilizan **Google Drive `appDataFolder`** (`mangareader_sync_v1.json`), un espacio privado de la cuenta del usuario donde se sincronizan metadatos, progreso, historial y sesiones de lectura — **sin subir tus archivos pesados**.
- Funciona **offline-first**: podés leer sin conexión y los cambios se fusionan cuando vuelve internet usando claves deterministas (`contentHash → fileHash → id`).
- **Estado actual:**
  - ✅ **iOS** — Disponible y compilando vía GitHub Actions (`.ipa` sin firmar).
  - 🚧 **Windows Desktop** — *Próximamente* (compartiendo el mismo contrato de sincronización y huellas de contenido).

## 🏗️ Arquitectura del proyecto

El código está modularizado en Swift Package Manager dentro de `Packages/MangaReaderKit`:

| Módulo | Responsabilidad |
| :--- | :--- |
| `Core` | Modelos de dominio, enums, cálculo de *spreads*, parser de orden de tomos y tracking de sesiones. |
| `Data` | Base de datos local SQLite con **GRDB**, migraciones y repositorios por perfil. |
| `Documents` | Importación, lectores CBZ/CBR/PDF (`ZIPFoundation` / `UnrarKit`), `ContentFingerprint` y carpeta `Importar/`. |
| `Auth` | Autenticación Google OAuth y gestión segura de sesiones. |
| `Sync` | Contrato plano v1 y sincronización con Google Drive `appDataFolder`. |
| `AppUI` | Vistas SwiftUI, `AppState`, lector, biblioteca, estadísticas, perfil y ajustes. |

## 🛠️ Compilación (sin Mac)

El proyecto está preparado para compilarse automáticamente en **GitHub Actions** y generar el archivo `.ipa` listo para *sideloading*.

1. Hacé push de tus cambios a `main`.
2. Ejecutá el workflow **Build Unsigned IPA (Release)** desde la pestaña **Actions**.
3. Descargá el artefacto generado.

> **Nota sobre Google Sign-In:** para usar la sincronización con tu propia cuenta, configurá tu `Client ID` de iOS en el plist correspondiente del proyecto.

## 🗺️ Hoja de ruta

- [x] Lector CBZ/CBR/PDF nativo en SwiftUI con soporte RTL/LTR
- [x] Perfiles locales, modo Invitado y Google Sign-In con avatar en caché
- [x] Sincronización offline-first con Google Drive `appDataFolder`
- [x] Identificación multinivel de 3 niveles y vinculación de archivos remotos
- [x] Importación automática desde `Archivos/MangaReader/Importar/`
- [ ] **Lanzamiento de MangaReader para Windows** *(próximamente)*
- [ ] Gestión visual de coincidencias perceptuales (dHash) desde la biblioteca
- [ ] Mejoras de navegación y personalización del lector

<p align="center">
  Hecho con dedicación para leer manga mejor en cualquier pantalla.
</p>
