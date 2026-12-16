import Foundation
import AppKit

// MARK: - Rutas conocidas

enum Paths {
    static let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).standardizedFileURL
    static let library = home.appendingPathComponent("Library", isDirectory: true)
    static func lib(_ path: String) -> URL { library.appendingPathComponent(path, isDirectory: true) }

    static let caches = lib("Caches")
    static let logs = lib("Logs")
    static let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
    static let trash = home.appendingPathComponent(".Trash", isDirectory: true)
    static let xcode = lib("Developer/Xcode")
    static let derivedData = xcode.appendingPathComponent("DerivedData", isDirectory: true)
    static let archives = xcode.appendingPathComponent("Archives", isDirectory: true)
    static let simulatorCaches = lib("Developer/CoreSimulator/Caches")
    static let npmCache = home.appendingPathComponent(".npm/_cacache", isDirectory: true)
    static let gradleCaches = home.appendingPathComponent(".gradle/caches", isDirectory: true)
    static let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
    static let userApplications = home.appendingPathComponent("Applications", isDirectory: true)

    static func deviceSupport(_ platform: String) -> URL {
        xcode.appendingPathComponent("\(platform) DeviceSupport", isDirectory: true)
    }

    /// Muestra la ruta con `~` en lugar de la carpeta personal
    static func display(_ url: URL) -> String {
        let p = url.path
        return p.hasPrefix(home.path) ? "~" + p.dropFirst(home.path.count) : p
    }
}

// MARK: - Guardián de seguridad

/// Tipo de operación: cada una solo puede tocar sus propias carpetas
enum Zone: Sendable {
    case junk        // cachés, registros y datos de desarrollo regenerables
    case installer   // .dmg / .pkg sueltos en Descargas
    case leftover    // restos de una app que se desinstala
    case application // el propio paquete .app
    case userFile    // archivos grandes elegidos a mano
    case download    // elementos sueltos en Descargas que llevan tiempo sin usarse
}

/// Última barrera antes de borrar nada. Si una ruta no supera estas reglas, no se toca.
enum SafetyGuard {
    static let systemPrefixes = ["/System", "/usr", "/bin", "/sbin", "/private", "/Library", "/opt", "/cores", "/dev", "/Volumes"]

    static var junkRoots: [URL] {
        [Paths.caches, Paths.logs, Paths.derivedData, Paths.archives, Paths.simulatorCaches,
         Paths.npmCache, Paths.gradleCaches]
        + ["iOS", "watchOS", "tvOS", "visionOS", "macOS"].map(Paths.deviceSupport)
    }

    static var leftoverRoots: [URL] {
        ["Application Support", "Caches", "Preferences", "Saved Application State", "Containers",
         "Group Containers", "HTTPStorages", "WebKit", "Cookies", "LaunchAgents",
         "Application Scripts", "Logs"].map(Paths.lib)
    }

    static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "xip"]

    /// Normaliza la ruta resolviendo enlaces simbólicos de las carpetas padre (no del propio elemento:
    /// si es un enlace, se elimina el enlace y nunca su destino).
    static func normalized(_ url: URL) -> URL {
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        return parent.appendingPathComponent(url.lastPathComponent)
    }

    static func isInside(_ url: URL, _ root: URL, orEqual: Bool = false) -> Bool {
        let p = url.path, r = root.standardizedFileURL.path
        if orEqual && p == r { return true }
        return p.hasPrefix(r + "/") && p.count > r.count + 1
    }

    /// Devuelve `nil` si se puede eliminar, o el motivo por el que no.
    /// `asContainer`: se vaciará su contenido, así que puede coincidir con una carpeta raíz permitida.
    static func check(_ url: URL, zone: Zone, asContainer: Bool = false) -> String? {
        let u = normalized(url)
        let path = u.path
        let name = u.lastPathComponent

        guard url.isFileURL, path.hasPrefix("/"), !u.pathComponents.contains(".."), !name.isEmpty else {
            return "Ruta no válida"
        }
        if zone != .application, systemPrefixes.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            return "Es una carpeta del sistema"
        }
        if zone != .application && !isInside(u, Paths.home) {
            return "Está fuera de tu carpeta personal"
        }
        if let own = Bundle.main.bundleIdentifier, name.localizedCaseInsensitiveContains(own) {
            return "Pertenece a Limpiador"
        }

        switch zone {
        case .junk:
            guard junkRoots.contains(where: { isInside(u, $0, orEqual: asContainer) }) else {
                return "No es una carpeta de datos temporales"
            }
            if isInside(u, Paths.caches), let top = topComponent(of: u, in: Paths.caches),
               top.lowercased().hasPrefix("com.apple.") {
                return "Pertenece a macOS"
            }
        case .installer:
            guard u.deletingLastPathComponent().path == Paths.downloads.path,
                  installerExtensions.contains(u.pathExtension.lowercased()) else {
                return "No es un instalador de Descargas"
            }
        case .download:
            guard u.deletingLastPathComponent().path == Paths.downloads.path, !name.hasPrefix(".") else {
                return "No está en Descargas"
            }
        case .leftover:
            guard leftoverRoots.contains(where: { isInside(u, $0) }) else {
                return "No es una carpeta de datos de apps"
            }
            if name.lowercased().hasPrefix("com.apple.") { return "Pertenece a macOS" }
        case .application:
            guard u.pathExtension == "app",
                  isInside(u, Paths.applications) || isInside(u, Paths.userApplications) else {
                return "No es una app de la carpeta Aplicaciones"
            }
            if let id = Bundle(url: u)?.bundleIdentifier, id.lowercased().hasPrefix("com.apple.") {
                return "Es una app de Apple"
            }
            if u.path == Bundle.main.bundleURL.path { return "Es Limpiador" }
        case .userFile:
            guard !isInside(u, Paths.library, orEqual: true) else { return "Está en la Biblioteca" }
            let relative = u.pathComponents.dropFirst(Paths.home.pathComponents.count)
            if relative.contains(where: { $0.hasPrefix(".") }) { return "Es un archivo oculto" }
            if insidePackage(u) { return "Forma parte de una app o biblioteca (p. ej. Fotos)" }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
                return "No es un archivo"
            }
        }
        return nil
    }

    private static func topComponent(of url: URL, in root: URL) -> String? {
        let comps = url.pathComponents, rootComps = root.pathComponents
        return comps.count > rootComps.count ? comps[rootComps.count] : nil
    }

    /// ¿Está dentro de un paquete (.app, .photoslibrary, .musiclibrary…)?
    private static func insidePackage(_ url: URL) -> Bool {
        var current = url.deletingLastPathComponent()
        while current.path.count > Paths.home.path.count {
            if (try? current.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true { return true }
            current = current.deletingLastPathComponent()
        }
        return false
    }
}

// MARK: - Eliminación

struct RemovalFailure: Identifiable, Hashable, Sendable {
    let id = UUID()
    let name: String
    let reason: String
}

struct RemovalOutcome: Sendable {
    var freed: Int64 = 0
    var removed = 0
    var failures: [RemovalFailure] = []
    var usedTrash = false
}

enum Remover {
    /// Mueve a la Papelera (o borra, si `permanently`) el elemento o, con `contentsOnly`, todo lo que contiene.
    static func remove(_ url: URL, zone: Zone, contentsOnly: Bool, permanently: Bool) -> RemovalOutcome {
        var out = RemovalOutcome()
        if let reason = SafetyGuard.check(url, zone: zone, asContainer: contentsOnly) {
            out.failures.append(.init(name: url.lastPathComponent, reason: reason))
            return out
        }
        let fm = FileManager.default
        let targets: [URL]
        if contentsOnly {
            do { targets = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: []) }
            catch {
                out.failures.append(.init(name: url.lastPathComponent, reason: describe(error)))
                return out
            }
        } else {
            targets = [url]
        }

        for target in targets {
            if let reason = SafetyGuard.check(target, zone: zone) {
                out.failures.append(.init(name: target.lastPathComponent, reason: reason))
                continue
            }
            let size = DiskUsage.size(of: target)
            do {
                if permanently {
                    try fm.removeItem(at: target)
                } else {
                    try fm.trashItem(at: target, resultingItemURL: nil)
                    out.usedTrash = true
                }
                out.freed += size
                out.removed += 1
            } catch {
                out.failures.append(.init(name: target.lastPathComponent, reason: describe(error)))
            }
        }
        return out
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError: return "Sin permiso"
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return "Ya no existe"
            case NSFileWriteVolumeReadOnlyError: return "Disco de solo lectura"
            default: break
            }
        }
        return ns.localizedDescription
    }
}

// MARK: - Tamaños

enum DiskUsage {
    private static let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]

    /// Tamaño real en disco. No sigue enlaces simbólicos.
    static func size(of url: URL) -> Int64 {
        guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return 0 }
        if v.isSymbolicLink == true { return 0 }
        if v.isRegularFile == true { return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0) }
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [],
                                                     errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        while let item = e.nextObject() as? URL {
            if let r = try? item.resourceValues(forKeys: Set(keys)), r.isRegularFile == true {
                total += Int64(r.totalFileAllocatedSize ?? r.fileAllocatedSize ?? 0)
            }
        }
        return total
    }

    static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    static func isDirectory(_ url: URL) -> Bool {
        let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return v?.isDirectory == true && v?.isSymbolicLink != true
    }

    static func children(_ dir: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
    }
}

struct VolumeInfo {
    let name: String
    let total: Int64
    let available: Int64
    var used: Int64 { max(0, total - available) }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> VolumeInfo? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeAvailableCapacityKey, .volumeLocalizedNameKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = v.volumeTotalCapacity else { return nil }
        let available = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0)
        return VolumeInfo(name: v.volumeLocalizedName ?? "Macintosh HD", total: Int64(total), available: available)
    }
}

// MARK: - Finder (Papelera y apps protegidas)

@MainActor
enum FinderBridge {
    static func emptyTrash() -> String? {
        run("tell application \"Finder\" to empty trash")
    }

    /// Mueve a la Papelera con el Finder, que pide la contraseña si hace falta
    static func moveToTrash(_ url: URL) -> String? {
        let path = url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return run("tell application \"Finder\" to delete (POSIX file \"\(path)\")")
    }

    private static func run(_ source: String) -> String? {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return nil }
        switch error[NSAppleScript.errorNumber] as? Int {
        case -128: return "Operación cancelada"
        case -1743: return "Permite a Limpiador controlar el Finder en Ajustes del Sistema → Privacidad y seguridad → Automatización."
        default: return error[NSAppleScript.errorMessage] as? String ?? "El Finder no pudo completar la operación"
        }
    }
}

// MARK: - Apps abiertas

struct RunningSnapshot: Sendable {
    let bundleIDs: Set<String>
    let names: Set<String>

    @MainActor static func capture() -> RunningSnapshot {
        let apps = NSWorkspace.shared.runningApplications
        return RunningSnapshot(bundleIDs: Set(apps.compactMap { $0.bundleIdentifier?.lowercased() }),
                               names: Set(apps.compactMap { $0.localizedName?.lowercased() }))
    }

    /// Carpetas de fabricante que usan varias apps
    static let vendorFolders: [String: [String]] = [
        "google": ["com.google.chrome", "com.google.chrome.canary", "com.google.drivefs"],
        "mozilla": ["org.mozilla.firefox"],
        "firefox": ["org.mozilla.firefox"],
        "bravesoftware": ["com.brave.browser"],
        "microsoft edge": ["com.microsoft.edgemac"],
        "microsoft": ["com.microsoft.edgemac", "com.microsoft.teams2", "com.microsoft.word", "com.microsoft.excel", "com.microsoft.powerpoint", "com.microsoft.outlook"],
    ]

    func isRunning(_ bundleID: String) -> Bool { bundleIDs.contains(bundleID.lowercased()) }

    /// ¿La carpeta de caché pertenece a una app abierta?
    func ownsFolder(_ folder: String) -> Bool {
        let f = folder.lowercased()
        if bundleIDs.contains(f) || names.contains(f) { return true }
        if bundleIDs.contains(where: { f.hasPrefix($0 + ".") || $0.hasPrefix(f + ".") }) { return true }
        if let ids = Self.vendorFolders[f], ids.contains(where: { bundleIDs.contains($0) }) { return true }
        // Carpeta de fabricante («jetbrains», «firefox»…) que aparece en el identificador de una app abierta
        if !f.contains("."), f.count >= 4 {
            return bundleIDs.contains { $0.split(separator: ".").contains { $0 == Substring(f) } }
        }
        return false
    }
}

enum AppLookup {
    static func url(for bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static func name(of appURL: URL) -> String {
        let name = FileManager.default.displayName(atPath: appURL.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    static func looksLikeBundleID(_ s: String) -> Bool {
        !s.contains(" ") && s.split(separator: ".").count >= 3
    }
}

// MARK: - Formatos y estadísticas

enum Fmt {
    static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }

    static func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: .now)
    }
}

enum Prefs {
    static let permanentKey = "permanentDelete"
    static let totalFreedKey = "totalFreed"
    static let downloadsMonthsKey = "downloadsUnusedMonths"
    static let downloadsMonthOptions = [1, 3, 6, 12]

    /// Meses sin usar a partir de los cuales una descarga se propone (3 por defecto)
    static var downloadsMonths: Int {
        let v = UserDefaults.standard.integer(forKey: downloadsMonthsKey)
        return downloadsMonthOptions.contains(v) ? v : 3
    }

    static var permanentDelete: Bool { UserDefaults.standard.bool(forKey: permanentKey) }

    static func addFreed(_ bytes: Int64) {
        guard bytes > 0 else { return }
        let d = UserDefaults.standard
        d.set(d.integer(forKey: totalFreedKey) + Int(bytes), forKey: totalFreedKey)
    }
}
