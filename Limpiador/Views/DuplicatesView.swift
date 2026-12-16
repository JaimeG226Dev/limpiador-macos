import SwiftUI

struct DuplicatesView: View {
    let store: DuplicatesStore
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            Scrolling {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(title: "Duplicados",
                                 subtitle: "Encuentra archivos idénticos en tu carpeta personal y mira dónde está cada copia. Siempre se conserva al menos una.") {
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
                        Text("\(store.selection.count) \(store.selection.count == 1 ? "copia" : "copias") · \(Fmt.bytes(store.selectedSize))").font(.callout.weight(.medium))
                        Text("Se moverán a la Papelera; el resto de copias se conservan").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    PillButton(title: "Deseleccionar", prominent: false) { store.selection = [] }
                    PillButton(title: "Mover a la Papelera", icon: "trash", disabled: store.working) { confirm = true }
                }
            }
        }
        .alert("¿Mover \(store.selection.count) copias a la Papelera?", isPresented: $confirm) {
            Button("Mover a la Papelera") { store.trashSelected() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Ocupan \(Fmt.bytes(store.selectedSize)). De cada archivo se conserva al menos una copia, y podrás recuperar las demás desde la Papelera hasta que la vacíes.")
        }
    }

    private var filters: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                filterRow("Tamaño mínimo") {
                    ForEach(DuplicatesStore.sizeOptions, id: \.self) { size in
                        Chip(title: Fmt.bytes(size), selected: store.minSize == size) { store.minSize = size }
                    }
                }
                filterRow("Tipo") {
                    Chip(title: "Todos", selected: store.kindFilter == nil) { store.kindFilter = nil }
                    ForEach(FileKind.allCases) { kind in
                        Chip(title: kind.title, selected: store.kindFilter == kind) { store.kindFilter = kind }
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
                    VStack(alignment: .leading, spacing: 6) {
                        if store.toCompare == 0 {
                            Text("Revisando archivos… \(store.listed.formatted()) comprobados").foregroundStyle(.secondary)
                        } else {
                            Text("Comparando contenido… \(store.compared.formatted()) de \(store.toCompare.formatted())").foregroundStyle(.secondary)
                            Meter(value: Double(store.compared) / Double(max(store.toCompare, 1))).frame(width: 280)
                        }
                    }
                }
                .padding(.vertical, 24)
            }
        } else if !store.scanned {
            Card {
                EmptyState(icon: "doc.on.doc", title: "Busca archivos repetidos",
                           message: "Solo se consideran duplicados los archivos con exactamente el mismo contenido, byte a byte, aunque tengan otro nombre. No se entra en la Biblioteca, en apps ni en bibliotecas como Fotos.",
                           actionTitle: "Buscar") { store.scan() }
            }
        } else if store.needsRescan {
            Card {
                EmptyState(icon: "arrow.clockwise", title: "Busca de nuevo para incluir archivos más pequeños",
                           message: "La última búsqueda solo revisó archivos de \(Fmt.bytes(store.scannedMinimum)) o más.",
                           actionTitle: "Buscar de nuevo") { store.scan() }
            }
        } else if store.visible.isEmpty {
            Card {
                EmptyState(icon: "checkmark.seal", title: "No hay duplicados con esos filtros",
                           message: "No se han encontrado archivos idénticos. Prueba con un tamaño mínimo menor u otro tipo de archivo.")
            }
        } else {
            HStack {
                Text("\(store.visible.count) \(store.visible.count == 1 ? "archivo duplicado" : "archivos duplicados") · \(Fmt.bytes(store.reclaimable)) recuperables")
                    .font(.callout.weight(.medium))
                Spacer()
                PillButton(title: "Marcar copias", icon: "checklist", prominent: false) { store.selectAllButOriginal() }
                    .help("Marca todas las copias menos la más antigua de cada archivo")
            }
            LazyVStack(spacing: 12) {
                ForEach(store.visible) { group in
                    groupCard(group)
                }
            }
        }
    }

    private func groupCard(_ group: DuplicateGroup) -> some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    FileIcon(url: group.files[0].url, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name).font(.body.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                        Text("\(group.files.count) copias idénticas · \(Fmt.bytes(group.size)) cada una")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        SizeText(bytes: group.reclaimable)
                        Text("recuperables").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                Divider()
                ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                    if index > 0 { Divider().padding(.leading, 46) }
                    copyRow(file, in: group, isOriginal: index == 0)
                }
            }
            .padding(.bottom, 4)
        }
    }

    private func copyRow(_ file: DuplicateFile, in group: DuplicateGroup, isOriginal: Bool) -> some View {
        let selected = store.selection.contains(file.id)
        let allowed = store.canSelect(file, in: group)
        return HStack(spacing: 12) {
            CheckBox(state: selected ? .on : .off, disabled: !allowed) { store.toggle(file, in: group) }
                .help(allowed ? "" : "Debe quedar al menos una copia")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(file.path)
                        .font(.callout.monospaced())
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    if isOriginal {
                        Text("Más antigua")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.accent.opacity(0.15)))
                            .foregroundStyle(Theme.accent)
                    }
                }
                HStack(spacing: 6) {
                    if let created = file.created { Text("Creada " + Fmt.relative(created)) }
                    if let modified = file.modified {
                        Text("·")
                        Text("Modificada " + Fmt.relative(modified))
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
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { store.toggle(file, in: group) }
        .contextMenu {
            Button("Mostrar en el Finder") { revealInFinder(file.url) }
            Button("Abrir") { NSWorkspace.shared.open(file.url) }
            Button("Copiar ruta") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(file.url.path, forType: .string)
            }
        }
    }
}
