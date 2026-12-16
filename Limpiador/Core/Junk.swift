import SwiftUI
import AppKit
import CoreServices

enum JunkKind: String, CaseIterable, Identifiable, Sendable {
    case appCaches, logs, developer, leftovers, installers, oldDownloads
    var id: String { rawValue }

    var title: String {
        switch self {
        case .appCaches: "Cachés de apps"
        case .logs: "Registros y fallos"
        case .developer: "Desarrollo"
        case .leftovers: "Restos de apps desinstaladas"
        case .installers: "Instaladores descargados"
        case .oldDownloads: "Descargas sin usar"
        }
    }

    var subtitle: String {
        switch self {
        case .appCaches: "Archivos temporales que las apps vuelven a crear cuando los necesitan."
        case .logs: "Historiales de actividad e informes de fallos. Solo sirven para diagnosticar problemas."
        case .developer: "Datos de Xcode y de herramientas de programación que se pueden regenerar."
        case .leftovers: "Archivos que dejaron apps que ya no están instaladas. Los que pueden guardar datos no se marcan."
        case .installers: "Archivos .dmg y .pkg en Descargas. No se marcan por defecto."
        case .oldDownloads: "Lo que no abres desde hace más de \(Prefs.downloadsMonths) \(Prefs.downloadsMonths == 1 ? "mes" : "meses") y descargas incompletas. No se marcan por defecto."
        }
    }

    var icon: String {
        switch self {
        case .appCaches: "archivebox.fill"
        case .logs: "doc.text.fill"
        case .developer: "hammer.fill"
        case .leftovers: "puzzlepiece.extension.fill"
        case .installers: "shippingbox.fill"
        case .oldDownloads: "arrow.down.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .appCaches: .blue
        case .logs: .orange
        case .developer: .purple
        case .leftovers: .pink
        case .installers: .teal
        case .oldDownloads: .indigo
        }
    }
}

struct JunkItem: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let kind: JunkKind
    let name: String
    let detail: String
    let url: URL
    var size: Int64 = 0
    var appURL: URL? = nil
    var inUse = false
    var recommended = true
    var contentsOnly = true
    var note: String? = nil
    /// Apps que deben estar cerradas para limpiar esto
    var blockers: [String] = []
    /// Restos de apps desinstaladas: identificador de la app y todos sus archivos
    var bundleID: String? = nil
    var parts: [URL] = []

    /// Zona del filtro de seguridad con la que se elimina
    var zone: Zone {
        switch kind {
        case .installers: .installer
        case .oldDownloads: .download
        case .leftovers: .leftover
        default: .junk
        }
    }

    /// Solo las cachés, registros y datos de desarrollo se pueden borrar sin pasar por la Papelera
    var allowsPermanent: Bool { kind == .appCaches || kind == .logs || kind == .developer }
}

struct TrashInfo: Sendable {
    var size: Int64?
    var count: Int?
    var accessible: Bool
}

struct CleanReport: Identifiable {
    let id = UUID()
    var title = "Limpieza completada"
    var freed: Int64 = 0
    var count = 0
    var failures: [RemovalFailure] = []
    var usedTrash = false

    mutating func merge(_ o: RemovalOutcome, name: String) {
        freed += o.freed
        count += o.removed
        usedTrash = usedTrash || o.usedTrash
        if let first = o.failures.first {
            let extra = o.failures.count > 1 ? " (y \(o.failures.count - 1) más)" : ""
            failures.append(.init(name: name, reason: first.reason + extra))
        }
    }
}

// MARK: - Escáner

enum JunkScanner {
    /// Cachés que nunca se tocan aunque no sean de com.apple
    static let skippedCaches: Set<String> = ["cloudkit", "familycircle", "geoservices", "metadata", "passkit", "colorsync", "storeassetd"]

    static func scan(running: RunningSnapshot, step: @escaping @Sendable (String) -> Void) async -> [JunkItem] {
        step("Cachés de apps")
        var items = await caches(running)
        step("Registros")
        items += await logs()
        step("Herramientas de desarrollo")
        items += await developer(running)
        step("Restos de apps desinstaladas")
        let installed = InstalledIDs.capture(running: running)
        items += await orphanLeftovers(running: running, isInstalled: { installed.contains($0) })
        step("Descargas")
        items += installers()
        items += await oldDownloads(unusedFor: Prefs.downloadsMonths)
        return items
    }

    static func sized(_ items: [JunkItem], minimum: Int64) async -> [JunkItem] {
        await withTaskGroup(of: JunkItem.self) { group in
            for item in items {
                group.addTask {
                    var i = item
                    i.size = DiskUsage.size(of: i.url)
                    return i
                }
            }
            var out = [JunkItem]()
            for await item in group where item.size >= minimum { out.append(item) }
            return out.sorted { $0.size > $1.size }
        }
    }

    private static func describe(_ folder: String) -> (name: String, appURL: URL?) {
        if AppLookup.looksLikeBundleID(folder), let url = AppLookup.url(for: folder) {
            return (AppLookup.name(of: url), url)
        }
        return (folder, nil)
    }

    static func caches(_ running: RunningSnapshot) async -> [JunkItem] {
        var list = [JunkItem]()
        for url in DiskUsage.children(Paths.caches) {
            let folder = url.lastPathComponent
            let lower = folder.lowercased()
            guard DiskUsage.isDirectory(url), !lower.hasPrefix("com.apple."), !lower.hasPrefix("."),
                  !skippedCaches.contains(lower), SafetyGuard.check(url, zone: .junk, asContainer: true) == nil else { continue }
            let inUse = running.ownsFolder(folder)
            let info = describe(folder)
            list.append(JunkItem(kind: .appCaches, name: info.name, detail: Paths.display(url), url: url,
                                 appURL: info.appURL, inUse: inUse, recommended: !inUse,
                                 note: inUse ? "La app está abierta: ciérrala para limpiar su caché" : nil))
        }
        return await sized(list, minimum: 100_000)
    }

    static func logs() async -> [JunkItem] {
        var list = [JunkItem]()
        for url in DiskUsage.children(Paths.logs) {
            let folder = url.lastPathComponent
            guard !folder.hasPrefix("."), SafetyGuard.check(url, zone: .junk) == nil else { continue }
            let isDir = DiskUsage.isDirectory(url)
            let name = folder == "DiagnosticReports" ? "Informes de fallos" : describe(folder).name
            list.append(JunkItem(kind: .logs, name: name, detail: Paths.display(url), url: url,
                                 appURL: describe(folder).appURL, contentsOnly: isDir))
        }
        return await sized(list, minimum: 10_000)
    }

    static func developer(_ running: RunningSnapshot) async -> [JunkItem] {
        let xcode = ["com.apple.dt.xcode"]
        let simulator = ["com.apple.iphonesimulator", "com.apple.dt.xcode"]
        var list: [JunkItem] = [
            JunkItem(kind: .developer, name: "Datos derivados de Xcode", detail: "Compilaciones intermedias. Xcode las vuelve a generar.",
                     url: Paths.derivedData, blockers: xcode),
            JunkItem(kind: .developer, name: "Cachés del simulador", detail: "Xcode las vuelve a crear al usar el simulador.",
                     url: Paths.simulatorCaches, blockers: simulator),
            JunkItem(kind: .developer, name: "Archivos de Xcode (Archives)", detail: "Builds archivadas con sus símbolos de depuración.",
                     url: Paths.archives, recommended: false, note: "Consérvalos si publicas apps", blockers: xcode),
            JunkItem(kind: .developer, name: "Caché de npm", detail: "Paquetes descargados. npm los vuelve a descargar si hacen falta.",
                     url: Paths.npmCache),
            JunkItem(kind: .developer, name: "Caché de Gradle", detail: "Dependencias de Android y Java. Se descargan de nuevo al compilar.",
                     url: Paths.gradleCaches, recommended: false),
        ]
        for platform in ["iOS", "watchOS", "tvOS", "visionOS", "macOS"] {
            list.append(JunkItem(kind: .developer, name: "Soporte de dispositivos \(platform)",
                                 detail: "Símbolos de depuración. Se descargan de nuevo al conectar el dispositivo.",
                                 url: Paths.deviceSupport(platform), blockers: xcode))
        }
        list = list.filter { DiskUsage.exists($0.url) }.map { item in
            var i = item
            if item.blockers.contains(where: running.isRunning) {
                i.inUse = true
                i.recommended = false
                i.note = "Cierra Xcode y el simulador para limpiarlo"
            }
            return i
        }
        return await sized(list, minimum: 1_000_000)
    }

    static func installers() -> [JunkItem] {
        DiskUsage.children(Paths.downloads)
            .filter { SafetyGuard.installerExtensions.contains($0.pathExtension.lowercased()) }
            .compactMap { url -> JunkItem? in
                guard SafetyGuard.check(url, zone: .installer) == nil else { return nil }
                let date = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
                return JunkItem(kind: .installers, name: url.lastPathComponent,
                                detail: date.map { "Descargado " + Fmt.relative($0) } ?? Paths.display(url),
                                url: url, size: DiskUsage.size(of: url), recommended: false, contentsOnly: false,
                                note: nil)
            }
            .sorted { $0.size > $1.size }
    }

    // MARK: Restos de apps desinstaladas

    /// Carpetas de la Biblioteca donde las apps dejan datos con su identificador como nombre.
    /// `safe`: solo contienen datos que se regeneran (cachés, registros, estado de ventanas…).
    static let leftoverLocations: [(dir: String, label: String, safe: Bool, suffix: String)] = [
        ("Caches", "Cachés", true, ""),
        ("Logs", "Registros", true, ""),
        ("Saved Application State", "Estado de ventanas", true, ".savedState"),
        ("HTTPStorages", "Datos web", true, ""),
        ("HTTPStorages", "Datos web", true, ".binarycookies"),
        ("WebKit", "Datos WebKit", true, ""),
        ("Cookies", "Cookies", true, ".binarycookies"),
        ("Application Support", "Soporte de apps", false, ""),
        ("Preferences", "Preferencias", false, ".plist"),
        ("Containers", "Contenedor", false, ""),
        ("Application Scripts", "Scripts", false, ""),
    ]

    /// Componentes del sistema y herramientas de línea de comandos que usan nombres parecidos a los de las apps
    static let systemPrefixes = ["systemgroup.", "org.cups.", "org.swift.", "org.llvm.", "org.python.", "com.openssh."]

    /// Busca datos de apps que ya no están instaladas. Solo tiene en cuenta elementos cuyo nombre es un
    /// identificador de app (com.empresa.app) y que no pertenecen a ninguna app instalada ni abierta.
    static func orphanLeftovers(library: URL = Paths.library, running: RunningSnapshot,
                                isInstalled: @Sendable (String) -> Bool) async -> [JunkItem] {
        var groups = [String: (id: String, parts: [(URL, String, Bool)])]()
        for loc in leftoverLocations {
            for url in DiskUsage.children(library.appendingPathComponent(loc.dir)) {
                let file = url.lastPathComponent
                let isDir = DiskUsage.isDirectory(url)
                let id: String
                if loc.suffix.isEmpty {
                    guard isDir else { continue }
                    id = file
                } else {
                    guard file.hasSuffix(loc.suffix) else { continue }
                    id = String(file.dropLast(loc.suffix.count))
                }
                let lower = id.lowercased()
                guard AppLookup.looksLikeBundleID(id), !lower.contains("com.apple"), !lower.hasPrefix("group."),
                      !systemPrefixes.contains(where: lower.hasPrefix),
                      !file.hasPrefix("."), !isInstalled(id), !running.isRunning(id), !running.ownsFolder(id) else { continue }
                if library.path == Paths.library.path, SafetyGuard.check(url, zone: .leftover) != nil { continue }
                groups[lower, default: (id, [])].parts.append((url, loc.label, loc.safe))
            }
        }
        return await withTaskGroup(of: JunkItem.self) { tasks in
            for (_, g) in groups {
                tasks.addTask {
                    let size = g.parts.reduce(Int64(0)) { $0 + DiskUsage.size(of: $1.0) }
                    let safe = g.parts.allSatisfy { $0.2 }
                    let places = Array(NSOrderedSet(array: g.parts.map(\.1))) as? [String] ?? []
                    return JunkItem(kind: .leftovers, name: g.id, detail: places.joined(separator: ", "),
                                    url: g.parts[0].0, size: size, recommended: safe, contentsOnly: false,
                                    note: safe ? nil : "Puede guardar datos o ajustes de la app: revísalo si piensas reinstalarla",
                                    bundleID: g.id, parts: g.parts.map(\.0))
                }
            }
            var out = [JunkItem]()
            for await item in tasks { out.append(item) }
            return out.sorted { ($0.size, $0.name) > ($1.size, $1.name) }
        }
    }

    // MARK: Descargas sin usar

    static let incompleteExtensions: Set<String> = ["download", "crdownload", "part", "partial", "opdownload"]

    /// Elementos de Descargas que no se usan desde hace `months` meses, y descargas incompletas de hace más de un día
    static func oldDownloads(unusedFor months: Int, in folder: URL = Paths.downloads) async -> [JunkItem] {
        let cutoff = Calendar.current.date(byAdding: .month, value: -months, to: .now) ?? .distantPast
        let dayAgo = Date(timeIntervalSinceNow: -86_400)
        let skipped: Set<String> = [".DS_Store", ".localized"]
        let candidates = DiskUsage.children(folder).filter { url in
            let name = url.lastPathComponent
            return !name.hasPrefix(".") && !skipped.contains(name)
                && !SafetyGuard.installerExtensions.contains(url.pathExtension.lowercased())
                && (folder.path != Paths.downloads.path || SafetyGuard.check(url, zone: .download) == nil)
        }
        return await withTaskGroup(of: JunkItem?.self) { tasks in
            for url in candidates {
                tasks.addTask {
                    let used = lastUse(of: url)
                    let incomplete = incompleteExtensions.contains(url.pathExtension.lowercased())
                    guard used < (incomplete ? dayAgo : cutoff) else { return nil }
                    let detail = used == .distantPast ? Paths.display(url) : "Sin usar desde " + Fmt.relative(used)
                    return JunkItem(kind: .oldDownloads, name: url.lastPathComponent, detail: detail, url: url,
                                    size: DiskUsage.size(of: url), recommended: false, contentsOnly: false,
                                    note: incomplete ? "Descarga incompleta que se quedó a medias" : nil)
                }
            }
            var out = [JunkItem]()
            for await item in tasks { if let item { out.append(item) } }
            return out.sorted { $0.size > $1.size }
        }
    }

    /// Última vez que se usó: apertura, modificación o llegada a la carpeta. En carpetas, cuenta lo que hay dentro.
    static func lastUse(of url: URL) -> Date {
        let keys: Set<URLResourceKey> = [.contentAccessDateKey, .contentModificationDateKey, .addedToDirectoryDateKey,
                                         .creationDateKey, .isSymbolicLinkKey]
        func dates(_ u: URL) -> [Date] {
            var out = [Date]()
            if let v = try? u.resourceValues(forKeys: keys) {
                out += [v.contentAccessDate, v.contentModificationDate, v.addedToDirectoryDate, v.creationDate].compactMap { $0 }
            }
            // Fecha de última apertura que guarda Spotlight
            if let item = MDItemCreateWithURL(nil, u as CFURL),
               let d = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { out.append(d) }
            return out
        }
        var latest = dates(url).max() ?? .distantPast
        if DiskUsage.isDirectory(url),
           let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [],
                                                  errorHandler: { _, _ in true }) {
            var n = 0
            while let item = e.nextObject() as? URL, n < 20_000 {
                n += 1
                if let v = try? item.resourceValues(forKeys: keys) {
                    for d in [v.contentAccessDate, v.contentModificationDate].compactMap({ $0 }) where d > latest { latest = d }
                }
            }
            // Carpeta enorme sin revisar del todo: se toma como usada ahora para no proponerla por error
            if n >= 20_000 { latest = .now }
        }
        return latest
    }

    static func trashInfo() -> TrashInfo {
        do {
            let items = try FileManager.default.contentsOfDirectory(at: Paths.trash, includingPropertiesForKeys: nil, options: [])
                .filter { $0.lastPathComponent != ".DS_Store" }
            return TrashInfo(size: items.reduce(0) { $0 + DiskUsage.size(of: $1) }, count: items.count, accessible: true)
        } catch {
            return TrashInfo(size: nil, count: nil, accessible: false)
        }
    }
}

// MARK: - Estado

@MainActor @Observable
final class CleanerStore {
    static let shared = CleanerStore()

    enum Phase { case idle, scanning, ready, cleaning }

    var phase: Phase = .idle
    var step = ""
    var items: [JunkItem] = []
    var selection: Set<String> = []
    var trash = TrashInfo(size: nil, count: nil, accessible: false)
    var progress: Double = 0
    var report: CleanReport?

    var kinds: [JunkKind] { JunkKind.allCases.filter { k in items.contains { $0.kind == k } } }
    func items(_ kind: JunkKind) -> [JunkItem] { items.filter { $0.kind == kind } }
    func total(_ kind: JunkKind) -> Int64 { items(kind).reduce(0) { $0 + $1.size } }
    func selectedTotal(_ kind: JunkKind) -> Int64 { items(kind).filter { selection.contains($0.id) }.reduce(0) { $0 + $1.size } }
    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedItems: [JunkItem] { items.filter { selection.contains($0.id) } }
    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }

    func state(_ kind: JunkKind) -> CheckState {
        let candidates = items(kind).filter { !$0.inUse }
        let n = candidates.filter { selection.contains($0.id) }.count
        return n == 0 ? .off : (n == candidates.count ? .on : .mixed)
    }

    func toggle(_ item: JunkItem) {
        guard !item.inUse else { return }
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }

    func toggle(_ kind: JunkKind) {
        let ids = items(kind).filter { !$0.inUse }.map(\.id)
        if state(kind) == .on { selection.subtract(ids) } else { selection.formUnion(ids) }
    }

    func scan() {
        guard phase == .idle || phase == .ready else { return }
        phase = .scanning
        Task { await performScan() }
    }

    private func performScan() async {
        let running = RunningSnapshot.capture()
        let found = await JunkScanner.scan(running: running) { s in
            Task { @MainActor in CleanerStore.shared.step = s }
        }
        trash = await Task.detached { JunkScanner.trashInfo() }.value
        items = found
        selection = Set(found.filter { $0.recommended && !$0.inUse }.map(\.id))
        phase = .ready
    }

    func refreshTrash() {
        Task { trash = await Task.detached { JunkScanner.trashInfo() }.value }
    }

    func clean() {
        let chosen = selectedItems.filter { !$0.inUse }
        guard phase == .ready, !chosen.isEmpty else { return }
        let permanent = Prefs.permanentDelete
        phase = .cleaning
        progress = 0
        Task {
            var report = CleanReport()
            let installedNow = chosen.contains { $0.bundleID != nil } ? InstalledIDs.capture(running: RunningSnapshot.capture()) : nil
            for (index, item) in chosen.enumerated() {
                // Se vuelve a comprobar justo antes: la app podría haberse abierto después del análisis
                let running = RunningSnapshot.capture()
                if (item.kind == .appCaches && running.ownsFolder(item.url.lastPathComponent))
                    || item.blockers.contains(where: running.isRunning) {
                    report.failures.append(.init(name: item.name, reason: "Se ha abierto la app; se omite"))
                } else if let id = item.bundleID,
                          running.isRunning(id) || running.ownsFolder(id) || installedNow?.contains(id) == true {
                    report.failures.append(.init(name: item.name, reason: "La app vuelve a estar instalada o abierta; se omite"))
                } else {
                    let zone = item.zone
                    let perm = permanent && item.allowsPermanent
                    let targets = item.parts.isEmpty ? [item.url] : item.parts
                    let outcome = await Task.detached {
                        var total = RemovalOutcome()
                        for url in targets {
                            let o = Remover.remove(url, zone: zone, contentsOnly: item.contentsOnly, permanently: perm)
                            total.freed += o.freed
                            total.removed += o.removed
                            total.failures += o.failures
                            total.usedTrash = total.usedTrash || o.usedTrash
                        }
                        return total
                    }.value
                    report.merge(outcome, name: item.name)
                }
                progress = Double(index + 1) / Double(chosen.count)
            }
            Prefs.addFreed(report.freed)
            step = "Actualizando"
            await performScan()
            self.report = report
        }
    }

    func emptyTrash() -> String? {
        let error = FinderBridge.emptyTrash()
        if error == nil, let size = trash.size { Prefs.addFreed(size) }
        refreshTrash()
        return error
    }
}

// MARK: - Apps instaladas

/// Identificadores de las apps instaladas y abiertas, para no confundir sus datos con restos
struct InstalledIDs: Sendable {
    let ids: Set<String>
    /// «com.empresa»: si hay alguna app del mismo fabricante, sus datos no se tocan
    let vendors: Set<String>
    /// «empresa», para reconocerla aunque vaya en otra posición (p. ej. «jetbrains.iu.263» de com.jetbrains.intellij)
    let vendorNames: Set<String>

    /// Segundos componentes demasiado comunes para identificar a un fabricante
    static let genericNames: Set<String> = ["github", "googlecode", "sourceforge", "electron", "example", "company", "apps", "mac", "app"]

    static func vendor(of id: String) -> String {
        id.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
    }

    static func capture(running: RunningSnapshot) -> InstalledIDs {
        let all = AppCatalog.installedApps().map { $0.bundleID.lowercased() } + running.bundleIDs
        let names = all.compactMap { id -> String? in
            let parts = id.split(separator: ".")
            guard parts.count >= 2, parts[1].count >= 4, !genericNames.contains(String(parts[1])) else { return nil }
            return String(parts[1])
        }
        return InstalledIDs(ids: Set(all), vendors: Set(all.map(vendor)), vendorNames: Set(names))
    }

    func contains(_ id: String) -> Bool {
        let lower = id.lowercased()
        if ids.contains(lower) || vendors.contains(Self.vendor(of: lower)) { return true }
        if lower.split(separator: ".").contains(where: { vendorNames.contains(String($0)) }) { return true }
        if ids.contains(where: { lower.hasPrefix($0 + ".") || $0.hasPrefix(lower + ".") }) { return true }
        // LaunchServices conoce apps de cualquier carpeta o disco
        return AppLookup.url(for: id) != nil
    }
}
