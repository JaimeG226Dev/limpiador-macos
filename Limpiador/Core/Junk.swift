import SwiftUI
import AppKit

enum JunkKind: String, CaseIterable, Identifiable, Sendable {
    case appCaches, logs, developer, installers
    var id: String { rawValue }

    var title: String {
        switch self {
        case .appCaches: "Cachés de apps"
        case .logs: "Registros y fallos"
        case .developer: "Desarrollo"
        case .installers: "Instaladores descargados"
        }
    }

    var subtitle: String {
        switch self {
        case .appCaches: "Archivos temporales que las apps vuelven a crear cuando los necesitan."
        case .logs: "Historiales de actividad e informes de fallos. Solo sirven para diagnosticar problemas."
        case .developer: "Datos de Xcode y de herramientas de programación que se pueden regenerar."
        case .installers: "Archivos .dmg y .pkg en Descargas. No se marcan por defecto."
        }
    }

    var icon: String {
        switch self {
        case .appCaches: "archivebox.fill"
        case .logs: "doc.text.fill"
        case .developer: "hammer.fill"
        case .installers: "shippingbox.fill"
        }
    }

    var color: Color {
        switch self {
        case .appCaches: .blue
        case .logs: .orange
        case .developer: .purple
        case .installers: .teal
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
        step("Descargas")
        items += installers()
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
            for (index, item) in chosen.enumerated() {
                // Se vuelve a comprobar justo antes: la app podría haberse abierto después del análisis
                let running = RunningSnapshot.capture()
                if (item.kind == .appCaches && running.ownsFolder(item.url.lastPathComponent))
                    || item.blockers.contains(where: running.isRunning) {
                    report.failures.append(.init(name: item.name, reason: "Se ha abierto la app; se omite"))
                } else {
                    let zone: Zone = item.kind == .installers ? .installer : .junk
                    let perm = permanent && item.kind != .installers
                    let outcome = await Task.detached {
                        Remover.remove(item.url, zone: zone, contentsOnly: item.contentsOnly, permanently: perm)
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
