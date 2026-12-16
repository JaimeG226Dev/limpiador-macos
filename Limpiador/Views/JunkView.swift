import SwiftUI

struct JunkView: View {
    let store: CleanerStore
    @State private var expanded: Set<JunkKind> = [.appCaches]
    @State private var confirm = false
    @State private var confirmTrash = false
    @State private var trashError: String?

    var body: some View {
        VStack(spacing: 0) {
            Scrolling {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(title: "Limpieza",
                                 subtitle: "Elige qué limpiar. Las apps abiertas se omiten automáticamente.") {
                        if store.phase == .ready {
                            PillButton(title: "Volver a analizar", icon: "arrow.clockwise", prominent: false) { store.scan() }
                        }
                    }
                    content
                }
                .padding(28)
            }
            if store.phase == .ready {
                BottomBar {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(store.selectedItems.count) elementos seleccionados").font(.callout.weight(.medium))
                        Text(Prefs.permanentDelete ? "Las cachés y registros se borran definitivamente" : "Se moverán a la Papelera")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    PillButton(title: "Limpiar \(Fmt.bytes(store.selectedSize))", icon: "sparkles",
                               disabled: store.selectedItems.isEmpty) { confirm = true }
                }
            }
        }
        .cleanConfirmation(store: store, isPresented: $confirm)
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .idle:
            Card {
                EmptyState(icon: "sparkles", title: "Todavía no has analizado tu Mac",
                           message: "El análisis no borra nada. Después podrás revisar cada elemento antes de limpiar.",
                           actionTitle: "Analizar") { store.scan() }
            }
        case .scanning, .cleaning:
            Card {
                HStack(spacing: 14) {
                    Spinner()
                    Text(store.phase == .scanning ? "Analizando \(store.step.lowercased())…" : "Limpiando…")
                        .foregroundStyle(.secondary)
                    if store.phase == .cleaning { Meter(value: store.progress).frame(width: 220) }
                }
                .padding(.vertical, 24)
            }
        case .ready:
            if store.items.isEmpty {
                Card {
                    EmptyState(icon: "checkmark.seal", title: "Tu Mac está limpio",
                               message: "No se ha encontrado nada que se pueda limpiar sin riesgo.")
                }
            }
            ForEach(store.kinds) { kind in
                category(kind)
            }
            trashCard
        }
    }

    private func category(_ kind: JunkKind) -> some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    CheckBox(state: store.state(kind)) { store.toggle(kind) }
                    IconTile(symbol: kind.icon, color: kind.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title).font(.headline)
                        Text(kind.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Fmt.bytes(store.selectedTotal(kind))).font(.body.monospacedDigit().weight(.semibold))
                        Text("de \(Fmt.bytes(store.total(kind)))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded.contains(kind) ? 90 : 0))
                }
                .padding(16)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.snappy) {
                        if expanded.contains(kind) { expanded.remove(kind) } else { expanded.insert(kind) }
                    }
                }

                if expanded.contains(kind) {
                    Divider()
                    LazyVStack(spacing: 0) {
                        ForEach(store.items(kind)) { item in
                            row(item)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func row(_ item: JunkItem) -> some View {
        HStack(spacing: 12) {
            CheckBox(state: store.selection.contains(item.id) ? .on : .off, disabled: item.inUse) { store.toggle(item) }
            if let app = item.appURL {
                FileIcon(url: app, size: 26)
            } else if item.kind == .oldDownloads {
                FileIcon(url: item.url, size: 26)
            } else {
                Image(systemName: item.kind == .installers ? "shippingbox" : item.kind == .leftovers ? "puzzlepiece.extension" : "folder")
                    .font(.system(size: 16))
                    .foregroundStyle(item.kind.color)
                    .frame(width: 26, height: 26)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(1)
                if let note = item.note {
                    Label(note, systemImage: item.inUse ? "lock.fill" : "info.circle")
                        .font(.caption).foregroundStyle(item.inUse ? .orange : .secondary)
                    if item.kind == .leftovers || item.kind == .oldDownloads {
                        Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                } else {
                    Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            SizeText(bytes: item.size)
        }
        .padding(.horizontal, 16)
        .padding(.leading, 30)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { store.toggle(item) }
        .help(item.parts.map(Paths.display).joined(separator: "\n"))
        .contextMenu {
            if item.parts.count > 1 {
                ForEach(item.parts, id: \.path) { url in
                    Button("Mostrar \(Paths.display(url))") { revealInFinder(url) }
                }
            } else {
                Button("Mostrar en el Finder") { revealInFinder(item.url) }
            }
        }
    }

    private var trashCard: some View {
        Card {
            HStack(spacing: 12) {
                IconTile(symbol: "trash.fill", color: .gray)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Papelera").font(.headline)
                    Group {
                        if let size = store.trash.size {
                            Text(size > 0 ? "\(Fmt.bytes(size)) en \(store.trash.count ?? 0) elementos. Vaciarla los borra definitivamente."
                                          : "Está vacía.")
                        } else {
                            Text("Para ver su tamaño, da a Limpiador «Acceso total al disco» (Ajustes).")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    if let trashError { Text(trashError).font(.caption).foregroundStyle(.red) }
                }
                Spacer()
                PillButton(title: "Vaciar…", icon: "trash", prominent: false, destructive: true,
                           disabled: store.trash.size == 0) { confirmTrash = true }
            }
        }
        .alert("¿Vaciar la Papelera?", isPresented: $confirmTrash) {
            Button("Vaciar", role: .destructive) { trashError = store.emptyTrash() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Todo lo que hay en la Papelera se borrará definitivamente y ya no podrás recuperarlo.")
        }
    }
}
