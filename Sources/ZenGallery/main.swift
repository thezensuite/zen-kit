import SwiftUI
import ZenUI
import ZenSystem
import ZenSnapshots

@MainActor
func renderGallery() throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let record = CommandLine.arguments.contains("--record")
    let folder = URL(fileURLWithPath: "Tests/References", isDirectory: true)
    let fixtures: [(String, ZenServices)] = [
        ("enabled", ZenServices(previewLogin: .on, trusted: true, updates: .automatic)),
        ("denied", ZenServices(previewLogin: .off, trusted: false, updates: .manual)),
        ("approval", ZenServices(previewLogin: .approvalRequired, trusted: true, updates: .manual)),
        ("disabled", ZenServices(previewLogin: .off, trusted: true, updates: .unavailable)),
        ("error", ZenServices(previewLogin: .off, trusted: false, updates: .manual,
                              loginError: "Could not change launch at login. Check Login Items in System Settings."))
    ]
    for (name, services) in fixtures {
        let view = ZenSettings(tabs: ZenTabs("Clipboard", "Privacy"), services: services, height: 532,
            accessibilityHint: "Enable direct paste or use ⌘V after selecting a clip.", initial: .system) { _ in
            EmptyView()
        } footer: {
            Label("Recording off", systemImage: "pause.circle").foregroundStyle(.secondary)
        }
        try ZenSnapshot.verify(view, name: name, directory: folder, record: record)
        print("\(name) · light and dark")
    }
}

do { try MainActor.assumeIsolated { try renderGallery() } }
catch { fputs("Gallery failed: \(error)\n", stderr); exit(1) }
