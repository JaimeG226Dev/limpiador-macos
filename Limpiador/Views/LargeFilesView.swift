import SwiftUI

struct LargeFilesView: View {
    let store: LargeFilesStore
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            Scrolling {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(title: "Archivos grandes",
                                 subtitle: "Encuentra archivos pesados en tu carpeta personal. Nada se marca por defecto: tú decides.") {
                        if store.scanning {
                            PillButton(title: "Detener", icon: "stop.fill", prominent: false) { store.cancel() }
                        } else {
                            PillButton(title: store.scanned ? "Buscar de nuevo" : "Buscar", icon: "magnifyingglass") { store.scan() }
                        }
                    }
                    filters
                    results
                }
                .padding(28)
            }
            if !store.selection.isEmpty {
                BottomBar {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(store.selection.count) \(store.selection.count == 1 ? "archivo" : "archivos") · \(Fmt.bytes(store.selectedSize))").font(.callout.weight(.medium))
                        Text("Se moverán a la Papelera").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    PillButton(title: "Deseleccionar", prominent: false) { store.selection = [] }
                    PillButton(title: "Mover a la Papelera", icon: "trash", disabled: store.working) { confirm = true }
                }
            }
        }
        .alert("¿Mover \(store.selection.count) archivos a la Papelera?", isPresented: $confirm) {
            Button("Mover a la Papelera") { store.trashSelected() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Ocupan \(Fmt.bytes(store.selectedSize)). Podrás recuperarlos desde la Papelera hasta que la vacíes.")
        }
    }

    private var filters: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                filterRow("Tamaño mínimo") {
                    ForEach(LargeFilesStore.sizeOptions, id: \.self) { size in
                        Chip(title: Fmt.bytes(size), selected: store.minSize == size) { store.minSize = size }
                    }
                }
                filterRow("Tipo") {
                    Chip(title: "Todos", selected: store.kindFilter == nil) { store.kindFilter = nil }
                    ForEach(FileKind.allCases) { kind in
                        Chip(title: kind.title, selected: store.kindFilter == kind) { store.kindFilter = kind }
                    }
                }
                filterRow("Sin usar") {
                    ForEach(AgeFilter.allCases) { age in
                        Chip(title: age.title, selected: store.ageFilter == age) { store.ageFilter = age }
                    }
                }
            }
        }
    }

    private func filterRow<C: View>(_ title: String, @ViewBuilder chips: () -> C) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.callout.weight(.medium)).frame(width: 110, alignment: .leading)
            chips()
        }
    }

    @ViewBuilder
    private var results: some View {
        if store.scanning {
            Card {
                HStack(spacing: 14) {
                    Spinner()
                    Text("Revisando archivos… \(store.scannedCount.formatted()) comprobados").foregroundStyle(.secondary)
                }
                .padding(.vertical, 24)
            }
        } else if !store.scanned {
            Card {
                EmptyState(icon: "doc.viewfinder", title: "Busca archivos que ocupan mucho",
                           message: "Se revisa tu carpeta personal, sin entrar en la Biblioteca, en apps ni en bibliotecas como Fotos. macOS puede pedirte permiso para ver Escritorio, Documentos y Descargas.",
                           actionTitle: "Buscar") { store.scan() }
            }
        } else if store.visible.isEmpty {
            Card {
                EmptyState(icon: "checkmark.seal", title: "No hay archivos con esos filtros",
                           message: "Prueba con un tamaño mínimo menor u otro tipo de archivo.")
            }
        } else {
            Card(padding: 0) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(store.visible.enumerated()), id: \.element.id) { index, file in
                        if index > 0 { Divider().padding(.leading, 60) }
                        row(file)
                    }
                }
                .padding(.vertical, 4)
            }
            Text("\(store.visible.count) archivos · \(Fmt.bytes(store.visible.reduce(0) { $0 + $1.size })) en total")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ file: LargeFile) -> some View {
        HStack(spacing: 12) {
            CheckBox(state: store.selection.contains(file.id) ? .on : .off) { store.toggle(file) }
            FileIcon(url: file.url, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(file.folder).lineLimit(1).truncationMode(.middle)
                    if let used = file.lastUsed {
                        Text("·")
                        Text("Usado " + Fmt.relative(used))
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { revealInFinder(file.url) } label: {
                Image(systemName: "magnifyingglass.circle.fill").font(.title3).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Mostrar en el Finder")
            SizeText(bytes: file.size).frame(minWidth: 70, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { store.toggle(file) }
        .contextMenu {
            Button("Mostrar en el Finder") { revealInFinder(file.url) }
            Button("Abrir") { NSWorkspace.shared.open(file.url) }
        }
    }
}
