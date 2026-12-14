import SwiftUI
import AppKit

@main
struct LimpiadorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Limpiador", id: "main") {
            ContentView()
                .frame(minWidth: 940, minHeight: 640)
        }
        .defaultSize(width: 1060, height: 760)

        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-snapshot"), i + 1 < args.count {
            Snapshots.render(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        if args.contains("-selftest") {
            Task { @MainActor in
                await SelfTest.run()
                exit(0)
            }
        }
        #endif
    }
}
