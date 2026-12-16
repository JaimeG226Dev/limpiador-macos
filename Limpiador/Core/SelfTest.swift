#if DEBUG
import Foundation
import AppKit

/// Autocomprobación: analiza (sin borrar) y verifica las reglas de seguridad
@MainActor
enum SelfTest {
    static func run() async {
        var failures = 0
        func expect(_ ok: Bool, _ msg: String) { print(ok ? "  ✓ \(msg)" : "  ✗ FALLO: \(msg)"); if !ok { failures += 1 } }
        let h = Paths.home.path

        print("== Rutas que NUNCA deben poder borrarse ==")
        let forbidden: [(String, Zone)] = [
            ("/System/Library/CoreServices", .junk), ("/Library/Caches", .junk), ("/usr/bin/ls", .userFile),
            (h, .userFile), (h + "/Library", .junk), (h + "/Library/Caches", .junk), (h + "/Documents", .userFile),
            (h + "/Library/Caches/com.apple.Safari", .junk), (h + "/Library/Caches/../Preferences/x.plist", .junk),
            (h + "/Library/Preferences/com.apple.finder.plist", .leftover), (h + "/Library/Keychains/login.keychain-db", .leftover),
            (h + "/Library/Mobile Documents/x.txt", .userFile), (h + "/.ssh/id_rsa", .userFile),
            ("/System/Applications/Safari.app", .application), ("/Applications/Safari.app", .application),
            (h + "/Desktop/foto.dmg", .installer), (h + "/Downloads/documento.pdf", .installer),
            (h + "/Library/Application Support", .leftover), ("/Applications", .application),
        ]
        for (p, z) in forbidden {
            let r = SafetyGuard.check(URL(fileURLWithPath: p), zone: z)
            expect(r != nil, "\(p) [\(z)] → \(r ?? "PERMITIDO")")
        }

        print("== Rutas permitidas ==")
        expect(SafetyGuard.check(URL(fileURLWithPath: h + "/Library/Caches/com.spotify.client"), zone: .junk, asContainer: true) == nil, "caché de app")
        expect(SafetyGuard.check(Paths.derivedData, zone: .junk, asContainer: true) == nil, "DerivedData (vaciar)")
        expect(SafetyGuard.check(Paths.derivedData, zone: .junk) != nil, "DerivedData (borrar la carpeta en sí: no)")

        print("== Eliminación real en carpeta de prueba ==")
        let test = Paths.caches.appendingPathComponent("limpiador-selftest")
        try? FileManager.default.createDirectory(at: test.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try? Data(count: 200_000).write(to: test.appendingPathComponent("a.bin"))
        try? Data(count: 100_000).write(to: test.appendingPathComponent("sub/b.bin"))
        let outside = Paths.home.appendingPathComponent("Documents")
        try? FileManager.default.removeItem(at: test.appendingPathComponent("enlace"))
        try? FileManager.default.createSymbolicLink(at: test.appendingPathComponent("enlace"), withDestinationURL: outside)
        let o = Remover.remove(test, zone: .junk, contentsOnly: true, permanently: true)
        expect(o.removed == 3 && o.failures.isEmpty, "vaciado: \(o.removed) elementos, \(Fmt.bytes(o.freed)), fallos \(o.failures.map(\.reason))")
        expect(FileManager.default.fileExists(atPath: test.path), "la carpeta contenedora se conserva")
        expect(FileManager.default.fileExists(atPath: outside.path), "el destino del enlace (Documentos) sigue intacto")
        try? FileManager.default.removeItem(at: test)

        print("== Duplicados exactos ==")
        let dup = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("limpiador-duplicados-\(UUID().uuidString)")
        let fm = FileManager.default
        try? fm.createDirectory(at: dup.appendingPathComponent("b/c"), withIntermediateDirectories: true)
        let content = Data((0..<300_000).map { UInt8($0 % 251) })
        var almost = content; almost[almost.count - 1] ^= 1   // mismo tamaño y mismo principio, distinto final
        try? content.write(to: dup.appendingPathComponent("original.bin"))
        try? content.write(to: dup.appendingPathComponent("b/otro nombre.bin"))
        try? content.write(to: dup.appendingPathComponent("b/c/copia.bin"))
        try? almost.write(to: dup.appendingPathComponent("casi igual.bin"))
        try? fm.linkItem(at: dup.appendingPathComponent("original.bin"), to: dup.appendingPathComponent("enlace duro.bin"))
        try? Data(count: 5_000).write(to: dup.appendingPathComponent("pequeño1.bin"))
        try? Data(count: 5_000).write(to: dup.appendingPathComponent("pequeño2.bin"))
        let groups = await DuplicateScanner.scan(minimum: 1_000, roots: [dup]) { _ in }
        let big = groups.first { $0.length == 300_000 }
        expect(groups.count == 2, "\(groups.count) grupos de duplicados (esperados 2)")
        expect(big?.files.count == 3, "3 copias exactas: \(big?.files.map(\.name) ?? [])")
        expect(big?.files.contains { $0.name == "casi igual.bin" } == false, "un archivo casi igual no es duplicado")
        expect(groups.allSatisfy { g in g.files.filter { $0.name.hasPrefix("original") || $0.name.hasPrefix("enlace") }.count <= 1 }, "un enlace duro no cuenta como copia")
        expect(await DuplicateScanner.scan(minimum: 10_000, roots: [dup]) { _ in }.count == 1, "el tamaño mínimo se respeta")
        try? fm.removeItem(at: dup)

        print("== Análisis real (no borra nada) ==")
        let items = await JunkScanner.scan(running: RunningSnapshot.capture()) { _ in }
        for kind in JunkKind.allCases {
            let k = items.filter { $0.kind == kind }
            print("[\(kind.title)] \(k.count) elementos, \(Fmt.bytes(k.reduce(0) { $0 + $1.size }))")
            for i in k.prefix(8) {
                print("   \(i.recommended ? "☑" : "☐")\(i.inUse ? " (abierta)" : "") \(i.name) — \(Fmt.bytes(i.size)) — \(Paths.display(i.url))")
            }
        }
        expect(!items.contains { $0.url.lastPathComponent.lowercased().hasPrefix("com.apple.") && $0.kind == .appCaches }, "ninguna caché de Apple")
        expect(items.allSatisfy { SafetyGuard.check($0.url, zone: $0.kind == .installers ? .installer : .junk, asContainer: $0.contentsOnly) == nil }, "todo lo propuesto pasa el filtro")
        let t = JunkScanner.trashInfo()
        print("Papelera: accesible=\(t.accessible) tamaño=\(t.size.map(Fmt.bytes) ?? "?")")

        print("== Apps y restos ==")
        let apps = AppCatalog.installedApps()
        print("\(apps.count) apps de terceros")
        expect(!apps.contains { $0.bundleID.lowercased().hasPrefix("com.apple.") }, "ninguna app de Apple en la lista")
        for app in apps.prefix(40) {
            let l = AppCatalog.leftovers(for: app)
            if !l.isEmpty {
                print("   \(app.name): " + l.map { "\($0.byName ? "☐" : "☑")\($0.location)/\($0.url.lastPathComponent) \(Fmt.bytes($0.size))" }.joined(separator: ", "))
            }
        }
        print(failures == 0 ? "\nTODO CORRECTO" : "\n\(failures) FALLOS")
    }
}
#endif
