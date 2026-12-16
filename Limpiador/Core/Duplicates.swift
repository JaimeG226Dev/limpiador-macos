import Foundation
import CryptoKit
import UniformTypeIdentifiers

/// Una de las copias de un archivo duplicado
struct DuplicateFile: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let modified: Date?
    let created: Date?
    var name: String { url.lastPathComponent }
    /// Ruta completa de la copia, con `~` para la carpeta personal
    var path: String { Paths.display(url) }
    var folder: String { Paths.display(url.deletingLastPathComponent()) }
}

/// Archivos con exactamente el mismo contenido (mismo tamaño y misma huella SHA-256)
struct DuplicateGroup: Identifiable, Hashable, Sendable {
    let id: String          // huella SHA-256 del contenido
    let length: Int64       // tamaño exacto en bytes
    let size: Int64         // espacio que ocupa cada copia en disco
    let kind: FileKind
    var files: [DuplicateFile]

    var name: String { files.first?.name ?? "" }
    /// Lo que se recupera si se deja una sola copia
    var reclaimable: Int64 { size * Int64(max(0, files.count - 1)) }
    /// La copia que se propone conservar: la más antigua
    var original: DuplicateFile? { files.first }
}

enum DuplicateScanner {
    enum Phase: Sendable { case listing(Int), comparing(done: Int, total: Int) }

    private struct Candidate: Sendable {
        let url: URL
        let length: Int64
        let size: Int64
        let modified: Date?
        let created: Date?
        let type: UTType?
    }

    /// Busca archivos idénticos. Solo lee; nunca modifica nada.
    /// - `roots`: carpetas donde buscar (por defecto la carpeta personal, sin la Biblioteca ni las apps).
    static func scan(minimum: Int64, roots: [URL] = [Paths.home],
                     progress: @escaping @Sendable (Phase) -> Void) async -> [DuplicateGroup] {
        // 1. Listar archivos y agruparlos por tamaño exacto: dos archivos de distinto tamaño no pueden ser iguales
        var bySize = [Int64: [Candidate]]()
        var seenInodes = Set<FileID>()
        var count = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                      .contentModificationDateKey, .creationDateKey, .contentTypeKey]
        for root in roots {
            guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                         options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                         errorHandler: { _, _ in true }) else { continue }
            while let url = e.nextObject() as? URL {
                if Task.isCancelled { return [] }
                if url.path == Paths.library.path || url.path == Paths.userApplications.path {
                    e.skipDescendants()
                    continue
                }
                count += 1
                if count % 2000 == 0 { progress(.listing(count)) }
                guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true,
                      let length = v.fileSize.map(Int64.init), length >= max(minimum, 1) else { continue }
                // Archivos de iCloud que no están descargados: leerlos los descargaría
                guard let id = FileID(url), !id.dataless else { continue }
                // Enlaces duros: son el mismo archivo con dos nombres, borrar uno no libera espacio
                guard seenInodes.insert(id).inserted else { continue }
                bySize[length, default: []].append(Candidate(
                    url: url, length: length, size: Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? Int(length)),
                    modified: v.contentModificationDate, created: v.creationDate, type: v.contentType))
            }
        }
        progress(.listing(count))

        let sameSize = bySize.values.filter { $0.count > 1 }
        let total = sameSize.reduce(0) { $0 + $1.count }
        var done = 0
        var groups = [DuplicateGroup]()

        for candidates in sameSize {
            if Task.isCancelled { return [] }
            // 2. Filtro rápido: comparar el principio de cada archivo
            let headLimit = 64 * 1024
            var byHead = [String: [Candidate]]()
            for c in candidates {
                if let h = hash(c.url, limit: headLimit) { byHead[h, default: []].append(c) }
            }
            // 3. Comparación completa: huella SHA-256 de todo el contenido
            for (head, sameHead) in byHead where sameHead.count > 1 {
                var byFull = [String: [Candidate]]()
                for c in sameHead {
                    if Task.isCancelled { return [] }
                    // Si el archivo cabe entero en el filtro rápido, esa huella ya es la de todo el contenido
                    let h = c.length <= headLimit ? head : hash(c.url, limit: nil)
                    if let h { byFull[h, default: []].append(c) }
                }
                for (digest, same) in byFull where same.count > 1 {
                    let files = same
                        .map { DuplicateFile(url: $0.url, modified: $0.modified, created: $0.created) }
                        .sorted { ($0.created ?? $0.modified ?? .distantFuture, $0.path) < ($1.created ?? $1.modified ?? .distantFuture, $1.path) }
                    let first = same[0]
                    groups.append(DuplicateGroup(id: digest, length: first.length, size: first.size,
                                                 kind: FileKind(first.type), files: files))
                }
            }
            done += candidates.count
            progress(.comparing(done: done, total: total))
        }
        return groups.sorted { ($0.reclaimable, $0.name) > ($1.reclaimable, $1.name) }
    }

    /// Huella SHA-256 del archivo (o de sus primeros `limit` bytes). `nil` si no se puede leer.
    static func hash(_ url: URL, limit: Int?) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        var remaining = limit ?? .max
        let chunk = 1 << 20
        while remaining > 0 {
            if Task.isCancelled { return nil }
            let data: Data?
            do { data = try handle.read(upToCount: min(chunk, remaining)) } catch { return nil }
            guard let data, !data.isEmpty else { break }
            hasher.update(data: data)
            remaining -= data.count
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// ¿Sigue la copia como cuando se analizó? Evita borrar algo que ha cambiado desde entonces.
    static func unchanged(_ file: DuplicateFile, length: Int64) -> Bool {
        guard let v = try? file.url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
              v.isRegularFile == true, v.fileSize.map(Int64.init) == length else { return false }
        return v.contentModificationDate == file.modified
    }
}

/// Identidad física de un archivo (disco + inodo) y si es un marcador de iCloud sin descargar
struct FileID: Hashable, Sendable {
    let device: Int32
    let inode: UInt64
    let dataless: Bool

    init?(_ url: URL) {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return nil }
        device = st.st_dev
        inode = st.st_ino
        dataless = (st.st_flags & UInt32(SF_DATALESS)) != 0
    }

    static func == (a: FileID, b: FileID) -> Bool { a.device == b.device && a.inode == b.inode }
    func hash(into h: inout Hasher) { h.combine(device); h.combine(inode) }
}

@MainActor @Observable
final class DuplicatesStore {
    static let shared = DuplicatesStore()
    static let sizeOptions: [Int64] = [100_000, 1_000_000, 10_000_000, 100_000_000]

    var groups: [DuplicateGroup] = []
    var selection: Set<String> = []
    var scanning = false
    var scanned = false
    var working = false
    var listed = 0
    var compared = 0
    var toCompare = 0
    var minSize: Int64 = 1_000_000
    var scannedMinimum: Int64 = 1_000_000
    var kindFilter: FileKind?
    var report: CleanReport?
    private var task: Task<Void, Never>?

    var visible: [DuplicateGroup] {
        groups.filter { $0.length >= minSize && (kindFilter == nil || $0.kind == kindFilter) }
    }

    var needsRescan: Bool { scanned && minSize < scannedMinimum }
    var reclaimable: Int64 { visible.reduce(0) { $0 + $1.reclaimable } }

    var selectedCopies: [(file: DuplicateFile, group: DuplicateGroup)] {
        groups.flatMap { g in g.files.filter { selection.contains($0.id) }.map { ($0, g) } }
    }

    var selectedSize: Int64 { selectedCopies.reduce(0) { $0 + $1.group.size } }

    /// En cada grupo debe quedar al menos una copia sin marcar
    func canSelect(_ f: DuplicateFile, in g: DuplicateGroup) -> Bool {
        selection.contains(f.id) || g.files.filter { !selection.contains($0.id) }.count > 1
    }

    func toggle(_ f: DuplicateFile, in g: DuplicateGroup) {
        if selection.contains(f.id) { selection.remove(f.id) }
        else if canSelect(f, in: g) { selection.insert(f.id) }
    }

    /// Marca todas las copias menos la más antigua de cada grupo visible
    func selectAllButOriginal() {
        for g in visible {
            for f in g.files.dropFirst() { selection.insert(f.id) }
            if let o = g.original { selection.remove(o.id) }
        }
    }

    func selectionCount(in g: DuplicateGroup) -> Int { g.files.filter { selection.contains($0.id) }.count }

    func scan() {
        guard !scanning else { return }
        scanning = true
        listed = 0
        compared = 0
        toCompare = 0
        selection = []
        let minimum = minSize
        task = Task {
            let found = await DuplicateScanner.scan(minimum: minimum) { phase in
                Task { @MainActor in
                    let s = DuplicatesStore.shared
                    switch phase {
                    case .listing(let n): s.listed = n
                    case .comparing(let done, let total): s.compared = done; s.toCompare = total
                    }
                }
            }
            if !Task.isCancelled {
                groups = found
                scannedMinimum = minimum
                scanned = true
            }
            scanning = false
        }
    }

    func cancel() {
        task?.cancel()
    }

    func trashSelected() {
        let chosen = selectedCopies
        guard !chosen.isEmpty, !working else { return }
        working = true
        Task {
            var report = CleanReport(title: "Duplicados movidos")
            for (file, group) in chosen {
                // Debe quedar otra copia intacta que no se vaya a borrar
                let keeper = groups.first { $0.id == group.id }?.files.first { !selection.contains($0.id) && $0.id != file.id }
                let outcome: RemovalOutcome = await Task.detached {
                    guard DuplicateScanner.unchanged(file, length: group.length) else {
                        return RemovalOutcome(failures: [.init(name: file.name, reason: "Ha cambiado desde el análisis")])
                    }
                    guard let keeper, DuplicateScanner.unchanged(keeper, length: group.length) else {
                        return RemovalOutcome(failures: [.init(name: file.name, reason: "No queda otra copia intacta")])
                    }
                    return Remover.remove(file.url, zone: .userFile, contentsOnly: false, permanently: false)
                }.value
                report.merge(outcome, name: file.name)
                selection.remove(file.id)
                if outcome.removed > 0 { remove(file, from: group.id) }
            }
            Prefs.addFreed(report.freed)
            working = false
            self.report = report
        }
    }

    private func remove(_ file: DuplicateFile, from groupID: String) {
        guard let i = groups.firstIndex(where: { $0.id == groupID }) else { return }
        groups[i].files.removeAll { $0.id == file.id }
        if groups[i].files.count < 2 {
            groups[i].files.forEach { selection.remove($0.id) }
            groups.remove(at: i)
        }
    }
}
