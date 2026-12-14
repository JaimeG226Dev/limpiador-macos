import SwiftUI
import UniformTypeIdentifiers

enum FileKind: String, CaseIterable, Identifiable, Sendable {
    case video, diskImage, archive, audio, image, document, other
    var id: String { rawValue }

    init(_ type: UTType?) {
        guard let t = type else { self = .other; return }
        if t.conforms(to: .movie) || t.conforms(to: .video) { self = .video }
        else if t.conforms(to: .diskImage) || t.identifier == "public.iso-image" { self = .diskImage }
        else if t.conforms(to: .archive) { self = .archive }
        else if t.conforms(to: .audio) { self = .audio }
        else if t.conforms(to: .image) { self = .image }
        else if t.conforms(to: .pdf) || t.conforms(to: .presentation) || t.conforms(to: .spreadsheet) || t.conforms(to: .text) { self = .document }
        else { self = .other }
    }

    var title: String {
        switch self {
        case .video: "Vídeos"
        case .diskImage: "Imágenes de disco"
        case .archive: "Comprimidos"
        case .audio: "Audio"
        case .image: "Imágenes"
        case .document: "Documentos"
        case .other: "Otros"
        }
    }

    var icon: String {
        switch self {
        case .video: "film"
        case .diskImage: "opticaldiscdrive"
        case .archive: "doc.zipper"
        case .audio: "waveform"
        case .image: "photo"
        case .document: "doc.richtext"
        case .other: "doc"
        }
    }
}

enum AgeFilter: String, CaseIterable, Identifiable {
    case any, sixMonths, year
    var id: String { rawValue }
    var title: String {
        switch self {
        case .any: "Cualquiera"
        case .sixMonths: "Más de 6 meses"
        case .year: "Más de 1 año"
        }
    }
    var cutoff: Date? {
        switch self {
        case .any: nil
        case .sixMonths: Calendar.current.date(byAdding: .month, value: -6, to: .now)
        case .year: Calendar.current.date(byAdding: .year, value: -1, to: .now)
        }
    }
}

struct LargeFile: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    let size: Int64
    let lastUsed: Date?
    let kind: FileKind
    var name: String { url.lastPathComponent }
    var folder: String { Paths.display(url.deletingLastPathComponent()) }
}

enum LargeFileScanner {
    static func scan(minimum: Int64, progress: @escaping @Sendable (Int) -> Void) async -> [LargeFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                      .contentModificationDateKey, .contentAccessDateKey, .contentTypeKey]
        guard let e = FileManager.default.enumerator(at: Paths.home, includingPropertiesForKeys: keys,
                                                     options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                     errorHandler: { _, _ in true }) else { return [] }
        var out = [LargeFile]()
        var count = 0
        while let url = e.nextObject() as? URL {
            if Task.isCancelled { break }
            // La Biblioteca y las apps quedan fuera: ahí están los datos internos de macOS y de las apps
            if url.path == Paths.library.path || url.path == Paths.userApplications.path {
                e.skipDescendants()
                continue
            }
            count += 1
            if count % 2000 == 0 { progress(count) }
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            guard size >= minimum else { continue }
            let dates = [v.contentAccessDate, v.contentModificationDate].compactMap { $0 }
            out.append(LargeFile(url: url, size: size, lastUsed: dates.max(), kind: FileKind(v.contentType)))
        }
        progress(count)
        return out.sorted { $0.size > $1.size }
    }
}

@MainActor @Observable
final class LargeFilesStore {
    static let shared = LargeFilesStore()
    static let sizeOptions: [Int64] = [50_000_000, 100_000_000, 500_000_000, 1_000_000_000]

    var files: [LargeFile] = []
    var selection: Set<String> = []
    var scanning = false
    var scanned = false
    var working = false
    var scannedCount = 0
    var minSize: Int64 = 100_000_000
    var kindFilter: FileKind?
    var ageFilter: AgeFilter = .any
    var report: CleanReport?
    private var task: Task<Void, Never>?

    var visible: [LargeFile] {
        files.filter { f in
            f.size >= minSize
                && (kindFilter == nil || f.kind == kindFilter)
                && (ageFilter.cutoff == nil || (f.lastUsed ?? .distantPast) < ageFilter.cutoff!)
        }
    }

    var selectedFiles: [LargeFile] { files.filter { selection.contains($0.id) } }
    var selectedSize: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }

    func toggle(_ f: LargeFile) {
        if selection.contains(f.id) { selection.remove(f.id) } else { selection.insert(f.id) }
    }

    func scan() {
        guard !scanning else { return }
        scanning = true
        scannedCount = 0
        selection = []
        task = Task {
            let found = await LargeFileScanner.scan(minimum: Self.sizeOptions[0]) { n in
                Task { @MainActor in LargeFilesStore.shared.scannedCount = n }
            }
            files = found
            scanning = false
            scanned = true
        }
    }

    func cancel() {
        task?.cancel()
    }

    func trashSelected() {
        let chosen = selectedFiles
        guard !chosen.isEmpty, !working else { return }
        working = true
        Task {
            var report = CleanReport(title: "Archivos movidos")
            for f in chosen {
                let outcome = await Task.detached {
                    Remover.remove(f.url, zone: .userFile, contentsOnly: false, permanently: false)
                }.value
                report.merge(outcome, name: f.name)
                if outcome.removed > 0 {
                    files.removeAll { $0.id == f.id }
                    selection.remove(f.id)
                }
            }
            Prefs.addFreed(report.freed)
            working = false
            self.report = report
        }
    }
}
