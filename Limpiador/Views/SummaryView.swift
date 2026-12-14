import SwiftUI

struct SummaryView: View {
    let store: CleanerStore
    @Binding var section: AppSection?
    @AppStorage(Prefs.totalFreedKey) private var totalFreed = 0
    @State private var confirm = false

    var body: some View {
        Scrolling {
            VStack(alignment: .leading, spacing: 20) {
                ScreenHeader(title: "Resumen",
                             subtitle: "Libera espacio sin riesgos: revisas todo antes de borrar y puedes recuperarlo desde la Papelera.")
                diskCard
                scanCard
                safetyCard
            }
            .padding(28)
        }
        .cleanConfirmation(store: store, isPresented: $confirm)
    }

    // MARK: Disco

    private var diskCard: some View {
        Card {
            if let v = VolumeInfo.current() {
                HStack(spacing: 24) {
                    ZStack {
                        Ring(value: v.fraction, lineWidth: 11)
                        VStack(spacing: 0) {
                            Text("\(Int((v.fraction * 100).rounded())) %").font(.system(size: 22, weight: .bold, design: .rounded))
                            Text("usado").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 96, height: 96)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "internaldrive.fill").foregroundStyle(Theme.accent)
                            Text(v.name).font(.headline)
                        }
                        Text("\(Fmt.bytes(v.available)) disponibles de \(Fmt.bytes(v.total))")
                            .font(.title3.weight(.semibold))
                        StorageBar(volume: v, junk: store.phase == .ready ? store.totalSize : 0)
                        HStack(spacing: 14) {
                            Legend(color: .secondary.opacity(0.5), text: "Usado")
                            if store.phase == .ready && store.totalSize > 0 {
                                Legend(color: .orange, text: "Se puede limpiar")
                            }
                            Legend(color: Theme.teal, text: "Libre")
                            Spacer()
                            if totalFreed > 0 {
                                Label("Liberado con Limpiador: \(Fmt.bytes(Int64(totalFreed)))", systemImage: "sparkles")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                Text("No se pudo leer la información del disco.").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Análisis

    @ViewBuilder
    private var scanCard: some View {
        Card(padding: 22) {
            switch store.phase {
            case .idle:
                HStack(spacing: 24) {
                    Button { store.scan() } label: {
                        ZStack {
                            Circle().fill(Theme.gradient)
                                .shadow(color: Theme.blue.opacity(0.35), radius: 12, y: 6)
                            VStack(spacing: 4) {
                                Image(systemName: "sparkles").font(.system(size: 30, weight: .semibold))
                                Text("Analizar").font(.headline)
                            }
                            .foregroundStyle(.white)
                        }
                        .frame(width: 124, height: 124)
                    }
                    .buttonStyle(PressStyle())

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Busca lo que sobra").font(.title3.weight(.semibold))
                        Text("Cachés, registros, datos de desarrollo e instaladores que ya no necesitas. Analizar no borra nada: después eliges qué limpiar.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            case .scanning, .cleaning:
                HStack(spacing: 16) {
                    Spinner(size: 34)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(store.phase == .scanning ? "Analizando…" : "Limpiando…").font(.title3.weight(.semibold))
                        if store.phase == .cleaning {
                            Meter(value: store.progress).frame(width: 280)
                        } else {
                            Text(store.step).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 20)
            case .ready:
                results
            }
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.bytes(store.totalSize))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.gradient)
                    Text("se pueden limpiar · \(Fmt.bytes(store.selectedSize)) seleccionados")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                PillButton(title: "Volver a analizar", icon: "arrow.clockwise", prominent: false) { store.scan() }
            }

            VStack(spacing: 10) {
                ForEach(store.kinds) { kind in
                    HStack(spacing: 12) {
                        IconTile(symbol: kind.icon, color: kind.color, size: 30)
                        Text(kind.title).font(.body.weight(.medium))
                        Spacer()
                        Text("\(Fmt.bytes(store.selectedTotal(kind))) de \(Fmt.bytes(store.total(kind)))")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                if let size = store.trash.size, size > 0 {
                    HStack(spacing: 12) {
                        IconTile(symbol: "trash.fill", color: .gray, size: 30)
                        Text("Papelera").font(.body.weight(.medium))
                        Spacer()
                        Text(Fmt.bytes(size)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }

            HStack {
                PillButton(title: "Revisar detalles", icon: "list.bullet", prominent: false) { section = .junk }
                Spacer()
                PillButton(title: "Limpiar \(Fmt.bytes(store.selectedSize))", icon: "sparkles",
                           disabled: store.selectedItems.isEmpty) { confirm = true }
            }
        }
    }

    // MARK: Seguridad

    private var safetyCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Cómo te protege Limpiador", systemImage: "checkmark.shield.fill")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
                Grid(alignment: .topLeading, horizontalSpacing: 24, verticalSpacing: 12) {
                    GridRow {
                        SafetyPoint(icon: "trash", text: "Todo va a la Papelera: puedes recuperarlo hasta que la vacíes.")
                        SafetyPoint(icon: "lock", text: "Nunca toca archivos del sistema ni datos de Apple.")
                    }
                    GridRow {
                        SafetyPoint(icon: "app.badge.checkmark", text: "Omite las cachés de las apps que están abiertas.")
                        SafetyPoint(icon: "hand.raised", text: "Nada se borra sin que lo revises y confirmes.")
                    }
                }
            }
        }
    }
}

private struct SafetyPoint: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 20)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Legend: View {
    let color: Color
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct StorageBar: View {
    let volume: VolumeInfo
    let junk: Int64

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let total = Double(max(volume.total, 1))
            let junkW = w * Double(min(junk, volume.used)) / total
            let usedW = w * Double(volume.used) / total - junkW
            HStack(spacing: 2) {
                Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: max(0, usedW))
                if junkW > 1 { Rectangle().fill(Color.orange).frame(width: junkW) }
                Rectangle().fill(Theme.teal.opacity(0.8))
            }
            .clipShape(Capsule())
        }
        .frame(height: 10)
    }
}

// MARK: - Confirmación de limpieza

extension View {
    func cleanConfirmation(store: CleanerStore, isPresented: Binding<Bool>) -> some View {
        alert("¿Limpiar \(store.selectedItems.count) elementos?", isPresented: isPresented) {
            Button("Limpiar") { store.clean() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(Prefs.permanentDelete
                 ? "Las cachés, registros y datos de desarrollo seleccionados (\(Fmt.bytes(store.selectedSize))) se borrarán definitivamente; las apps los volverán a crear cuando los necesiten. Los instaladores irán a la Papelera."
                 : "Se moverán a la Papelera \(Fmt.bytes(store.selectedSize)). Puedes recuperar cualquier cosa desde ahí hasta que la vacíes.")
        }
    }
}
