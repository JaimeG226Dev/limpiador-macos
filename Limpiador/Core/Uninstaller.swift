import SwiftUI
import AppKit

struct InstalledApp: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let name: String
    let bundleID: String
    let version: String
    let fromAppStore: Bool
}

struct Leftover: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let location: String
    var size: Int64
    /// Encontrado solo por el nombre de la app (no por su identificador): se deja sin marcar
    let byName: Bool
}

enum AppCatalog {
    static func installedApps() -> [InstalledApp] {
        var result = [String: InstalledApp]()
        for root in [Paths.applications, Paths.userApplications] {
            for url in DiskUsage.children(root) {
                if url.pathExtension == "app" {
                    add(url, to: &result)
                } else if DiskUsage.isDirectory(url) {
                    for sub in DiskUsage.children(url) where sub.pathExtension == "app" { add(sub, to: &result) }
                }
            }
        }
        return result.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func add(_ url: URL, to result: inout [String: InstalledApp]) {
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values?.isSymbolicLink != true, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
              !id.lowercased().hasPrefix("com.apple."), id != Bundle.main.bundleIdentifier,
              SafetyGuard.check(url, zone: .application) == nil else { return }
        let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let receipt = url.appendingPathComponent("Contents/_MASReceipt/receipt")
        result[url.path] = InstalledApp(url: url, name: AppLookup.name(of: url), bundleID: id, version: version,
                                        fromAppStore: FileManager.default.fileExists(atPath: receipt.path))
    }

    static let locationNames: [String: String] = [
        "Application Support": "Soporte de apps", "Caches": "Cachés", "Preferences": "Preferencias",
        "ByHost": "Preferencias", "Saved Application State": "Estado de ventanas", "Containers": "Contenedor",
        "Group Containers": "Contenedor compartido", "Logs": "Registros", "HTTPStorages": "Datos web",
        "WebKit": "Datos WebKit", "Cookies": "Cookies", "LaunchAgents": "Inicio automático",
        "Application Scripts": "Scripts",
    ]

    /// Carpetas de fabricante compartidas por varias apps: nunca se proponen
    static let sharedVendorFolders: Set<String> = ["google", "microsoft", "adobe", "apple", "mozilla", "jetbrains", "autodesk", "oracle"]

    static func leftovers(for app: InstalledApp) -> [Leftover] {
        let id = app.bundleID
        let lib = Paths.library
        var found: [(URL, Bool)] = []

        for dir in ["Application Support", "Caches", "Logs", "Containers", "WebKit", "HTTPStorages", "Application Scripts"] {
            found.append((lib.appendingPathComponent(dir).appendingPathComponent(id), false))
        }
        found.append((lib.appendingPathComponent("Saved Application State/\(id).savedState"), false))
        found.append((lib.appendingPathComponent("Preferences/\(id).plist"), false))
        found.append((lib.appendingPathComponent("HTTPStorages/\(id).binarycookies"), false))
        found.append((lib.appendingPathComponent("Cookies/\(id).binarycookies"), false))

        // Variantes del identificador: com.empresa.app.helper, com.empresa.app.ShipIt…
        for dir in ["Application Support", "Caches", "Preferences", "Logs", "LaunchAgents"] {
            for url in DiskUsage.children(lib.appendingPathComponent(dir)) where url.lastPathComponent.hasPrefix(id + ".") {
                found.append((url, false))
            }
        }
        for url in DiskUsage.children(lib.appendingPathComponent("Preferences/ByHost")) where url.lastPathComponent.hasPrefix(id + ".") {
            found.append((url, false))
        }
        for url in DiskUsage.children(lib.appendingPathComponent("Group Containers")) where url.lastPathComponent.hasSuffix(id) {
            found.append((url, false))
        }

        // Por nombre (p. ej. «Application Support/Spotify»): se muestran sin marcar
        let name = app.name
        if name.count >= 3, !sharedVendorFolders.contains(name.lowercased()) {
            for dir in ["Application Support", "Caches", "Logs"] {
                found.append((lib.appendingPathComponent(dir).appendingPathComponent(name), true))
            }
        }

        var seen = Set<String>()
        return found.compactMap { url, byName in
            guard DiskUsage.exists(url), seen.insert(url.path).inserted,
                  SafetyGuard.check(url, zone: .leftover) == nil else { return nil }
            let parent = url.deletingLastPathComponent().lastPathComponent
            return Leftover(url: url, location: locationNames[parent] ?? parent, size: DiskUsage.size(of: url), byName: byName)
        }
        .sorted { $0.size > $1.size }
    }
}

@MainActor @Observable
final class UninstallerStore {
    static let shared = UninstallerStore()

    var apps: [InstalledApp] = []
    var sizes: [String: Int64] = [:]
    var loading = false
    var search = ""
    var selectedID: String?
    var leftovers: [Leftover] = []
    var leftoverSelection: Set<String> = []
    var includeApp = true
    var loadingLeftovers = false
    var working = false
    var runningTick = 0
    var report: CleanReport?
    var error: String?

    init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in UninstallerStore.shared.runningTick += 1 }
            }
        }
    }

    var filtered: [InstalledApp] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var selected: InstalledApp? { apps.first { $0.id == selectedID } }

    func isRunning(_ app: InstalledApp) -> Bool {
        _ = runningTick
        return !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
    }

    var selectedSize: Int64 {
        let left = leftovers.filter { leftoverSelection.contains($0.id) }.reduce(0) { $0 + $1.size }
        return left + (includeApp ? (selected.flatMap { sizes[$0.id] } ?? 0) : 0)
    }

    func load() {
        guard !loading else { return }
        loading = true
        Task {
            let list = await Task.detached { AppCatalog.installedApps() }.value
            apps = list
            loading = false
            if let id = selectedID, !list.contains(where: { $0.id == id }) { select(nil) }
            await withTaskGroup(of: (String, Int64).self) { group in
                for app in list where sizes[app.id] == nil {
                    group.addTask { (app.id, DiskUsage.size(of: app.url)) }
                }
                for await (id, size) in group { sizes[id] = size }
            }
        }
    }

    func select(_ app: InstalledApp?) {
        selectedID = app?.id
        leftovers = []
        leftoverSelection = []
        includeApp = true
        guard let app else { return }
        loadingLeftovers = true
        Task {
            let found = await Task.detached { AppCatalog.leftovers(for: app) }.value
            guard selectedID == app.id else { return }
            leftovers = found
            leftoverSelection = Set(found.filter { !$0.byName }.map(\.id))
            loadingLeftovers = false
        }
    }

    func toggle(_ l: Leftover) {
        if leftoverSelection.contains(l.id) { leftoverSelection.remove(l.id) } else { leftoverSelection.insert(l.id) }
    }

    func quit(_ app: InstalledApp) {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).forEach { $0.terminate() }
    }

    func uninstall() {
        guard let app = selected, !working else { return }
        guard !isRunning(app) else {
            error = "Cierra \(app.name) antes de desinstalarla."
            return
        }
        let chosen = leftovers.filter { leftoverSelection.contains($0.id) }
        let removeApp = includeApp
        working = true
        Task {
            var report = CleanReport(title: removeApp ? "\(app.name) desinstalada" : "Restos eliminados")
            for l in chosen {
                let outcome = await Task.detached {
                    Remover.remove(l.url, zone: .leftover, contentsOnly: false, permanently: false)
                }.value
                report.merge(outcome, name: l.url.lastPathComponent)
            }
            if removeApp {
                let size = sizes[app.id] ?? 0
                let outcome = await Task.detached {
                    Remover.remove(app.url, zone: .application, contentsOnly: false, permanently: false)
                }.value
                if outcome.removed > 0 {
                    report.merge(outcome, name: app.name)
                } else if SafetyGuard.check(app.url, zone: .application) == nil {
                    // Apps instaladas por el sistema o la App Store: el Finder pide la contraseña
                    if let err = FinderBridge.moveToTrash(app.url) {
                        report.failures.append(.init(name: app.name, reason: err))
                    } else {
                        report.freed += size
                        report.count += 1
                        report.usedTrash = true
                    }
                } else {
                    report.merge(outcome, name: app.name)
                }
            }
            Prefs.addFreed(report.freed)
            working = false
            self.report = report
            if removeApp { select(nil) } else { select(app) }
            load()
        }
    }
}
