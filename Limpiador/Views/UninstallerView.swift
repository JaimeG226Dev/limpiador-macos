import SwiftUI

struct UninstallerView: View {
    @Bindable var store: UninstallerStore
    @Environment(\.snapshotMode) private var snapshot
    @State private var confirm = false

    var body: some View {
        HStack(spacing: 0) {
            appList
                .frame(width: 290)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .onAppear { if store.apps.isEmpty && !snapshot { store.load() } }
        .alert("No se puede desinstalar", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.error ?? "")
        }
    }

    // MARK: Lista de apps

    private var appList: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Desinstalador").font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Elimina una app y los archivos que deja en tu Mac.").font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                if snapshot {
                    Text("Buscar").foregroundStyle(.tertiary)
                    Spacer()
                } else {
                    TextField("Buscar", text: $store.search).textFieldStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.1)))

            if store.loading && store.apps.isEmpty {
                HStack { Spinner(size: 20); Text("Buscando apps…").foregroundStyle(.secondary) }
                    .padding(.top, 20)
                Spacer()
            } else {
                Scrolling {
                    LazyVStack(spacing: 2) {
                        ForEach(store.filtered) { app in
                            appRow(app)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.primary.opacity(0.025))
    }

    private func appRow(_ app: InstalledApp) -> some View {
        let selected = store.selectedID == app.id
        return HStack(spacing: 10) {
            FileIcon(url: app.url, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).lineLimit(1)
                Text(store.sizes[app.id].map(Fmt.bytes) ?? "Calculando…")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(selected ? .white.opacity(0.85) : .secondary)
            }
            Spacer()
            if store.isRunning(app) {
                Circle().fill(Color.green).frame(width: 7, height: 7).help("Abierta")
            }
        }
        .foregroundStyle(selected ? .white : .primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.clear)))
        .contentShape(Rectangle())
        .onTapGesture { store.select(app) }
    }

    // MARK: Detalle

    @ViewBuilder
    private var detail: some View {
        if let app = store.selected {
            VStack(spacing: 0) {
                Scrolling {
                    VStack(alignment: .leading, spacing: 18) {
                        header(app)
                        if store.isRunning(app) {
                            HStack(spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                Text("La app está abierta. Ciérrala para poder desinstalarla.").font(.callout)
                                Spacer()
                                PillButton(title: "Cerrar app", prominent: false) { store.quit(app) }
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.12)))
                        }
                        files(app)
                        Label("Todo se mueve a la Papelera. Algunas apps (antivirus, controladores, VPN…) traen su propio desinstalador: úsalo si lo tienen.",
                              systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(28)
                }
                BottomBar {
                    Text("Se eliminarán \(Fmt.bytes(store.selectedSize))").font(.callout.weight(.medium))
                    Spacer()
                    PillButton(title: store.includeApp ? "Desinstalar" : "Eliminar restos", icon: "trash",
                               destructive: true,
                               disabled: store.working || store.isRunning(app) || (!store.includeApp && store.leftoverSelection.isEmpty)) {
                        confirm = true
                    }
                }
            }
            .alert(store.includeApp ? "¿Desinstalar \(app.name)?" : "¿Eliminar los restos de \(app.name)?", isPresented: $confirm) {
                Button(store.includeApp ? "Desinstalar" : "Eliminar", role: .destructive) { store.uninstall() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se moverán a la Papelera \(Fmt.bytes(store.selectedSize)). Si te arrepientes, puedes recuperarlo desde ahí.")
            }
        } else {
            EmptyState(icon: "app.dashed", title: "Elige una app",
                       message: "Verás la app y todos los archivos que ha ido dejando en tu Mac: preferencias, cachés, datos y registros.")
        }
    }

    private func header(_ app: InstalledApp) -> some View {
        HStack(spacing: 16) {
            FileIcon(url: app.url, size: 68)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name).font(.title.weight(.bold))
                Text([app.version.isEmpty ? nil : "Versión \(app.version)", app.bundleID].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary)
                if app.fromAppStore {
                    Label("App Store", systemImage: "bag.fill").font(.caption.weight(.medium)).foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func files(_ app: InstalledApp) -> some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                fileRow(check: store.includeApp, toggle: { store.includeApp.toggle() },
                        icon: AnyView(FileIcon(url: app.url, size: 26)),
                        title: app.url.lastPathComponent, subtitle: Paths.display(app.url.deletingLastPathComponent()),
                        tag: "App", size: store.sizes[app.id], url: app.url)

                if store.loadingLeftovers {
                    Divider().padding(.leading, 52)
                    HStack { Spinner(size: 16); Text("Buscando restos…").font(.callout).foregroundStyle(.secondary) }
                        .padding(14)
                } else if store.leftovers.isEmpty {
                    Divider().padding(.leading, 52)
                    Text("No se han encontrado restos de esta app.")
                        .font(.callout).foregroundStyle(.secondary)
                        .padding(14)
                } else {
                    ForEach(store.leftovers) { l in
                        Divider().padding(.leading, 52)
                        fileRow(check: store.leftoverSelection.contains(l.id), toggle: { store.toggle(l) },
                                icon: AnyView(Image(systemName: DiskUsage.isDirectory(l.url) ? "folder.fill" : "doc.fill")
                                    .foregroundStyle(Theme.accent).frame(width: 26, height: 26)),
                                title: l.url.lastPathComponent,
                                subtitle: l.byName ? "Coincide por nombre: revísalo" : Paths.display(l.url.deletingLastPathComponent()),
                                tag: l.location, size: l.size, url: l.url)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func fileRow(check: Bool, toggle: @escaping () -> Void, icon: AnyView, title: String, subtitle: String,
                         tag: String, size: Int64?, url: URL) -> some View {
        HStack(spacing: 12) {
            CheckBox(state: check ? .on : .off, action: toggle)
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(tag)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Capsule().fill(Theme.accent.opacity(0.12)))
                .foregroundStyle(Theme.accent)
            SizeText(bytes: size ?? 0).frame(minWidth: 64, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .contextMenu { Button("Mostrar en el Finder") { revealInFinder(url) } }
    }
}
