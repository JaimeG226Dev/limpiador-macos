import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum Theme {
    static let teal = Color(red: 0.16, green: 0.78, blue: 0.72)
    static let blue = Color(red: 0.20, green: 0.48, blue: 0.98)
    static let accent = Color(red: 0.17, green: 0.62, blue: 0.90)
    static let gradient = LinearGradient(colors: [teal, blue], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let card = Color(nsColor: .controlBackgroundColor)
}

// MARK: - Modo captura (para generar imágenes de la documentación)

private struct SnapshotModeKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var snapshotMode: Bool {
        get { self[SnapshotModeKey.self] }
        set { self[SnapshotModeKey.self] = newValue }
    }
}

/// ScrollView que se convierte en una pila normal al generar capturas
struct Scrolling<Content: View>: View {
    @Environment(\.snapshotMode) private var snapshot
    @ViewBuilder let content: Content

    var body: some View {
        if snapshot { content } else { ScrollView { content } }
    }
}

// MARK: - Controles

enum CheckState { case on, off, mixed }

struct CheckBox: View {
    let state: CheckState
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(state == .off ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Theme.gradient))
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(state == .off ? Color.secondary.opacity(0.45) : .clear, lineWidth: 1.5)
                if state != .off {
                    Image(systemName: state == .on ? "checkmark" : "minus")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 18, height: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
    }
}

struct PillButton: View {
    let title: String
    var icon: String? = nil
    var prominent = true
    var destructive = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.callout.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Capsule().fill(fill))
            .foregroundStyle(prominent ? .white : (destructive ? .red : .primary))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }

    private var fill: AnyShapeStyle {
        if prominent { return destructive ? AnyShapeStyle(Color.red.gradient) : AnyShapeStyle(Theme.gradient) }
        return AnyShapeStyle(Color.secondary.opacity(0.14))
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(selected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.secondary.opacity(0.12))))
                .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - Contenedores

struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }
}

struct ScreenHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 26, weight: .bold, design: .rounded))
                Text(subtitle).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            trailing
        }
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct BottomBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) { content }
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
        }
        .background(.bar)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Theme.gradient)
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            if let actionTitle, let action {
                PillButton(title: actionTitle, action: action).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

// MARK: - Indicadores

struct Spinner: View {
    var size: CGFloat = 28
    @State private var spin = false

    var body: some View {
        Circle()
            .trim(from: 0.05, to: 0.75)
            .stroke(Theme.gradient, style: StrokeStyle(lineWidth: size / 8, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(spin ? 360 : 0))
            .onAppear {
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spin = true }
            }
    }
}

struct Meter: View {
    let value: Double
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(Theme.gradient)
                    .frame(width: max(height, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

struct Ring: View {
    let value: Double
    var lineWidth: CGFloat = 12

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(value, 0), 1))
                .stroke(Theme.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 34

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(color.gradient)
            .frame(width: size, height: size)
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white))
    }
}

// MARK: - Iconos de archivos y apps

@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(for url: URL) -> NSImage {
        if let cached = cache[url.path] { return cached }
        let image = FileManager.default.fileExists(atPath: url.path)
            ? NSWorkspace.shared.icon(forFile: url.path)
            : NSWorkspace.shared.icon(for: url.pathExtension == "app" ? .applicationBundle
                                        : (UTType(filenameExtension: url.pathExtension) ?? .data))
        cache[url.path] = image
        return image
    }
}

struct FileIcon: View {
    let url: URL
    var size: CGFloat = 28

    var body: some View {
        Image(nsImage: IconCache.icon(for: url))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

struct SizeText: View {
    let bytes: Int64
    var body: some View {
        Text(Fmt.bytes(bytes))
            .font(.callout.monospacedDigit().weight(.medium))
            .foregroundStyle(.secondary)
    }
}

func revealInFinder(_ url: URL) {
    NSWorkspace.shared.activateFileViewerSelecting([url])
}

// MARK: - Resultado

struct ReportSheet: View {
    let report: CleanReport
    var onEmptyTrash: (() -> String?)? = nil
    let onClose: () -> Void
    @State private var confirmEmpty = false
    @State private var emptied = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: report.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(report.failures.isEmpty ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color.orange.gradient))
            Text(report.title).font(.title2.weight(.bold))
            Text(headline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if !report.failures.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No se pudo limpiar (\(report.failures.count)):").font(.callout.weight(.semibold))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(report.failures) { f in
                                Text("• \(f.name): \(f.reason)").font(.caption).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxHeight: 120)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
            }

            if let error { Text(error).font(.caption).foregroundStyle(.red) }

            HStack {
                if report.usedTrash, let onEmptyTrash, !emptied {
                    PillButton(title: "Vaciar Papelera…", icon: "trash", prominent: false) { confirmEmpty = true }
                        .alert("¿Vaciar la Papelera?", isPresented: $confirmEmpty) {
                            Button("Vaciar", role: .destructive) {
                                error = onEmptyTrash()
                                emptied = error == nil
                            }
                            Button("Cancelar", role: .cancel) {}
                        } message: {
                            Text("Todo lo que hay en la Papelera se borrará definitivamente y ya no podrás recuperarlo.")
                        }
                }
                Spacer()
                PillButton(title: "Listo", action: onClose)
            }
            .padding(.top, 6)
        }
        .padding(28)
        .frame(width: 440)
    }

    private var headline: String {
        if report.count == 0 && report.freed == 0 { return "No se ha eliminado nada." }
        if emptied { return "Papelera vaciada: \(Fmt.bytes(report.freed)) liberados." }
        if report.usedTrash {
            return "\(Fmt.bytes(report.freed)) movidos a la Papelera (\(report.count) elementos). Puedes recuperar cualquier cosa desde ahí; vacíala para liberar el espacio."
        }
        return "\(Fmt.bytes(report.freed)) liberados (\(report.count) elementos)."
    }
}
