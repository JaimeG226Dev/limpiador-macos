#if DEBUG
import SwiftUI
import AppKit

/// Genera las capturas de la documentación con datos de ejemplo (nunca con archivos reales del usuario)
@MainActor
enum Snapshots {
    static func render(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fillDemo()
        let cleaner = CleanerStore.shared
        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .dark ? "-oscuro" : ""
            save(frame(.summary) { SummaryView(store: cleaner, section: .constant(.summary)) }, scheme, dir, "resumen\(suffix)")
            save(frame(.junk) { JunkView(store: cleaner) }, scheme, dir, "limpieza\(suffix)")
            save(frame(.large) { LargeFilesView(store: LargeFilesStore.shared) }, scheme, dir, "grandes\(suffix)")
            save(frame(.duplicates) { DuplicatesView(store: DuplicatesStore.shared) }, scheme, dir, "duplicados\(suffix)")
            save(frame(.uninstaller) { UninstallerView(store: UninstallerStore.shared) }, scheme, dir, "desinstalador\(suffix)")
        }
    }

    private static func frame<V: View>(_ section: AppSection, @ViewBuilder _ content: () -> V) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(AppSection.allCases) { s in
                    HStack(spacing: 8) {
                        Image(systemName: s.icon).frame(width: 20).foregroundStyle(s == section ? .white : Theme.accent)
                        Text(s.title)
                        Spacer()
                        if s == .junk {
                            Text(Fmt.bytes(CleanerStore.shared.totalSize)).font(.caption).foregroundStyle(s == section ? .white.opacity(0.8) : .secondary)
                        }
                    }
                    .foregroundStyle(s == section ? .white : .primary)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(s == section ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.clear)))
                }
                Spacer()
                SidebarDisk()
            }
            .padding(.top, 44).padding(.horizontal, 12).padding(.bottom, 16)
            .frame(width: 220)
            .frame(maxHeight: .infinity)
            .background(Color.primary.opacity(0.04))
            Divider()
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 1060)
        .frame(minHeight: 700)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.snapshotMode, true)
    }

    private static func save<V: View>(_ view: V, _ scheme: ColorScheme, _ dir: URL, _ name: String) {
        NSApp.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
        renderer.scale = 2
        guard let cg = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
    }

    private static func fillDemo() {
        let mb: Int64 = 1_000_000
        let c = Paths.caches
        func cache(_ name: String, _ size: Int64, inUse: Bool = false) -> JunkItem {
            JunkItem(kind: .appCaches, name: name, detail: "~/Library/Caches/\(name.lowercased().replacingOccurrences(of: " ", with: "."))",
                     url: c.appendingPathComponent("demo-\(name)"), size: size, inUse: inUse, recommended: !inUse,
                     note: inUse ? "La app está abierta: ciérrala para limpiar su caché" : nil)
        }
        let items: [JunkItem] = [
            cache("Spotify", 1_840 * mb),
            cache("Google Chrome", 1_210 * mb, inUse: true),
            cache("Homebrew", 960 * mb),
            cache("Visual Studio Code", 412 * mb),
            cache("Slack", 287 * mb),
            cache("Zoom", 133 * mb),
            JunkItem(kind: .logs, name: "Informes de fallos", detail: "~/Library/Logs/DiagnosticReports",
                     url: Paths.logs.appendingPathComponent("demo1"), size: 86 * mb),
            JunkItem(kind: .logs, name: "Zoom", detail: "~/Library/Logs/zoom.us", url: Paths.logs.appendingPathComponent("demo2"), size: 21 * mb),
            JunkItem(kind: .developer, name: "Datos derivados de Xcode", detail: "Compilaciones intermedias. Xcode las vuelve a generar.",
                     url: Paths.derivedData, size: 6_420 * mb),
            JunkItem(kind: .developer, name: "Soporte de dispositivos iOS", detail: "Símbolos de depuración. Se descargan de nuevo al conectar el dispositivo.",
                     url: Paths.deviceSupport("iOS"), size: 3_870 * mb),
            JunkItem(kind: .developer, name: "Archivos de Xcode (Archives)", detail: "", url: Paths.archives, size: 1_150 * mb,
                     recommended: false, note: "Consérvalos si publicas apps"),
            JunkItem(kind: .leftovers, name: "com.ejemplo.editorfotos", detail: "Cachés, Estado de ventanas, Datos web",
                     url: c.appendingPathComponent("demo-com.ejemplo.editorfotos"), size: 512 * mb, contentsOnly: false,
                     bundleID: "com.ejemplo.editorfotos"),
            JunkItem(kind: .leftovers, name: "com.ejemplo.reproductor", detail: "Soporte de apps, Preferencias",
                     url: Paths.lib("Application Support/demo-com.ejemplo.reproductor"), size: 238 * mb, recommended: false, contentsOnly: false,
                     note: "Puede guardar datos o ajustes de la app: revísalo si piensas reinstalarla", bundleID: "com.ejemplo.reproductor"),
            JunkItem(kind: .oldDownloads, name: "Presentación antigua.key", detail: "Sin usar desde hace 8 meses",
                     url: Paths.downloads.appendingPathComponent("Presentación antigua.key"), size: 1_320 * mb, recommended: false, contentsOnly: false),
            JunkItem(kind: .oldDownloads, name: "fotos-viaje.zip", detail: "Sin usar desde hace 1 año",
                     url: Paths.downloads.appendingPathComponent("fotos-viaje.zip"), size: 890 * mb, recommended: false, contentsOnly: false),
            JunkItem(kind: .oldDownloads, name: "serie-episodio.mkv.part", detail: "Sin usar desde hace 4 meses",
                     url: Paths.downloads.appendingPathComponent("serie-episodio.mkv.part"), size: 410 * mb, recommended: false, contentsOnly: false,
                     note: "Descarga incompleta que se quedó a medias"),
            JunkItem(kind: .installers, name: "Docker.dmg", detail: "Descargado hace 3 meses", url: Paths.downloads.appendingPathComponent("Docker.dmg"),
                     size: 640 * mb, recommended: false, contentsOnly: false),
            JunkItem(kind: .installers, name: "Install-Python.pkg", detail: "Descargado hace 5 meses", url: Paths.downloads.appendingPathComponent("Install-Python.pkg"),
                     size: 46 * mb, recommended: false, contentsOnly: false),
        ]
        let cleaner = CleanerStore.shared
        cleaner.items = items
        cleaner.selection = Set(items.filter { $0.recommended && !$0.inUse }.map(\.id))
        cleaner.trash = TrashInfo(size: 2_300 * mb, count: 41, accessible: true)
        cleaner.phase = .ready

        let h = Paths.home
        let ago = { (days: Double) in Date(timeIntervalSinceNow: -days * 86_400) }
        let large = LargeFilesStore.shared
        large.files = [
            LargeFile(url: h.appendingPathComponent("Movies/Vacaciones 2023.mov"), size: 8_400 * mb, lastUsed: ago(420), kind: .video),
            LargeFile(url: h.appendingPathComponent("Downloads/Windows11_ARM.iso"), size: 5_900 * mb, lastUsed: ago(300), kind: .diskImage),
            LargeFile(url: h.appendingPathComponent("Documents/Copia fotos 2021.zip"), size: 3_200 * mb, lastUsed: ago(700), kind: .archive),
            LargeFile(url: h.appendingPathComponent("Movies/Grabación de pantalla.mov"), size: 1_450 * mb, lastUsed: ago(40), kind: .video),
            LargeFile(url: h.appendingPathComponent("Desktop/Proyecto final.key"), size: 820 * mb, lastUsed: ago(12), kind: .document),
            LargeFile(url: h.appendingPathComponent("Music/Podcast sin editar.wav"), size: 640 * mb, lastUsed: ago(200), kind: .audio),
        ]
        large.selection = [large.files[1].id]
        large.scanned = true

        let d = DuplicatesStore.shared
        func copy(_ path: String, _ days: Double) -> DuplicateFile {
            DuplicateFile(url: h.appendingPathComponent(path), modified: ago(days), created: ago(days))
        }
        d.groups = [
            DuplicateGroup(id: "demo1", length: 2_750 * mb, size: 2_750 * mb, kind: .video, files: [
                copy("Movies/Boda Ana y Luis.mp4", 610), copy("Desktop/Boda Ana y Luis.mp4", 320),
                copy("Downloads/Boda Ana y Luis (1).mp4", 95)]),
            DuplicateGroup(id: "demo2", length: 1_180 * mb, size: 1_180 * mb, kind: .archive, files: [
                copy("Documents/Copias/Proyecto 2024.zip", 400), copy("Downloads/Proyecto 2024.zip", 380)]),
            DuplicateGroup(id: "demo3", length: 34 * mb, size: 34 * mb, kind: .document, files: [
                copy("Documents/Facturas/Manual del coche.pdf", 900), copy("Downloads/manual-usuario.pdf", 850),
                copy("Desktop/Manual del coche copia.pdf", 30)]),
        ]
        d.selection = [d.groups[0].files[2].id, d.groups[1].files[1].id]
        d.scanned = true

        let u = UninstallerStore.shared
        let app = InstalledApp(url: Paths.applications.appendingPathComponent("Editor de Vídeo.app"), name: "Editor de Vídeo",
                               bundleID: "com.ejemplo.editorvideo", version: "4.2.1", fromAppStore: false)
        let names = ["Navegador", "Editor de Vídeo", "Mensajería", "Música", "Notas Pro", "Reuniones", "Traductor"]
        u.apps = names.map { n in
            n == app.name ? app : InstalledApp(url: Paths.applications.appendingPathComponent("\(n).app"), name: n,
                                                bundleID: "com.ejemplo.\(n.lowercased())", version: "1.0", fromAppStore: n == "Notas Pro")
        }
        for (i, a) in u.apps.enumerated() { u.sizes[a.id] = Int64([620, 1_900, 410, 280, 95, 350, 160][i]) * mb }
        u.selectedID = app.id
        let lib = Paths.library
        u.leftovers = [
            Leftover(url: lib.appendingPathComponent("Application Support/com.ejemplo.editorvideo"), location: "Soporte de apps", size: 2_300 * mb, byName: false),
            Leftover(url: lib.appendingPathComponent("Caches/com.ejemplo.editorvideo"), location: "Cachés", size: 740 * mb, byName: false),
            Leftover(url: lib.appendingPathComponent("Logs/com.ejemplo.editorvideo"), location: "Registros", size: 12 * mb, byName: false),
            Leftover(url: lib.appendingPathComponent("Preferences/com.ejemplo.editorvideo.plist"), location: "Preferencias", size: 24_000, byName: false),
            Leftover(url: lib.appendingPathComponent("Saved Application State/com.ejemplo.editorvideo.savedState"), location: "Estado de ventanas", size: 180_000, byName: false),
            Leftover(url: lib.appendingPathComponent("Application Support/Editor de Vídeo"), location: "Soporte de apps", size: 56 * mb, byName: true),
        ]
        u.leftoverSelection = Set(u.leftovers.filter { !$0.byName }.map(\.id))
    }
}
#endif
