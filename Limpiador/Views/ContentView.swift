import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case summary, junk, large, duplicates, uninstaller
    var id: String { rawValue }

    var title: String {
        switch self {
        case .summary: "Resumen"
        case .junk: "Limpieza"
        case .large: "Archivos grandes"
        case .duplicates: "Duplicados"
        case .uninstaller: "Desinstalador"
        }
    }

    var icon: String {
        switch self {
        case .summary: "gauge.with.dots.needle.67percent"
        case .junk: "sparkles"
        case .large: "doc.viewfinder"
        case .duplicates: "doc.on.doc"
        case .uninstaller: "xmark.app"
        }
    }
}

struct ContentView: View {
    @State private var section: AppSection? = .summary
    @State private var cleaner = CleanerStore.shared
    @State private var large = LargeFilesStore.shared
    @State private var duplicates = DuplicatesStore.shared
    @State private var uninstaller = UninstallerStore.shared

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                ForEach(AppSection.allCases) { s in
                    Label(s.title, systemImage: s.icon)
                        .badge(badge(for: s))
                        .tag(s)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
            .safeAreaInset(edge: .bottom) { SidebarDisk().padding(14) }
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .sheet(item: $cleaner.report) { r in
            ReportSheet(report: r, onEmptyTrash: { cleaner.emptyTrash() }) { cleaner.report = nil }
        }
        .sheet(item: $large.report) { r in
            ReportSheet(report: r, onEmptyTrash: { cleaner.emptyTrash() }) { large.report = nil }
        }
        .sheet(item: $duplicates.report) { r in
            ReportSheet(report: r, onEmptyTrash: { cleaner.emptyTrash() }) { duplicates.report = nil }
        }
        .sheet(item: $uninstaller.report) { r in
            ReportSheet(report: r, onEmptyTrash: { cleaner.emptyTrash() }) { uninstaller.report = nil }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch section ?? .summary {
        case .summary: SummaryView(store: cleaner, section: $section)
        case .junk: JunkView(store: cleaner)
        case .large: LargeFilesView(store: large)
        case .duplicates: DuplicatesView(store: duplicates)
        case .uninstaller: UninstallerView(store: uninstaller)
        }
    }

    private func badge(for s: AppSection) -> Text? {
        if s == .junk, cleaner.phase == .ready, cleaner.totalSize > 0 { return Text(Fmt.bytes(cleaner.totalSize)) }
        return nil
    }
}

struct SidebarDisk: View {
    var body: some View {
        if let v = VolumeInfo.current() {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "internaldrive").foregroundStyle(.secondary)
                    Text(v.name).font(.caption.weight(.semibold))
                }
                Meter(value: v.fraction, height: 6)
                Text("\(Fmt.bytes(v.available)) libres").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct SettingsView: View {
    @AppStorage(Prefs.permanentKey) private var permanent = false
    @AppStorage(Prefs.totalFreedKey) private var totalFreed = 0
    @AppStorage(Prefs.downloadsMonthsKey) private var downloadsMonths = 3

    var body: some View {
        Form {
            Section("Limpieza") {
                Toggle("Borrar cachés y registros definitivamente", isOn: $permanent)
                Text("Por defecto todo va a la Papelera para que puedas recuperarlo. Actívalo para liberar el espacio al momento. Los instaladores, las descargas, los restos de apps, los archivos grandes, los duplicados y las apps siempre van a la Papelera.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Descargas sin usar desde hace", selection: $downloadsMonths) {
                    ForEach(Prefs.downloadsMonthOptions, id: \.self) { m in
                        Text(m == 1 ? "1 mes" : m == 12 ? "1 año" : "\(m) meses").tag(m)
                    }
                }
            }
            Section("Permisos") {
                Text("Para ver el tamaño de la Papelera y los datos de algunas apps, Limpiador puede necesitar «Acceso total al disco». No es obligatorio.")
                    .font(.callout)
                Button("Abrir Privacidad y seguridad…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            Section("Estadísticas") {
                LabeledContent("Espacio liberado con Limpiador", value: Fmt.bytes(Int64(totalFreed)))
                Button("Poner a cero") { totalFreed = 0 }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}
