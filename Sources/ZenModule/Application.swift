import AppKit
import ZenSystem

/// Thin standalone shell. A suite uses ZenModuleHost with its own app delegate.
@MainActor
public final class ZenApplication: NSObject, NSApplicationDelegate {
    private let host: ZenModuleHost
    private let id: String
    private var terminating = false

    private init(_ module: any ZenModule, services: ZenServices) throws {
        host = try ZenModuleHost(modules: [module], services: services, namespace: module.id,
                                 standalone: true, openSettings: nil)
        id = module.id
    }

    public static func run(_ module: any ZenModule, services: ZenServices? = nil) {
        let app = NSApplication.shared
        do {
            let delegate = try ZenApplication(module, services: services ?? ZenServices())
            app.setActivationPolicy(.accessory)
            app.delegate = delegate
            withExtendedLifetime(delegate) { app.run() }
        } catch {
            NSLog("Cannot configure module: %@", String(describing: error))
            exit(1)
        }
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            try host.enable(id)
            host.services.start()
        } catch {
            NSLog("Cannot activate module: %@", String(describing: error))
            exit(1)
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        host.present(id)
        return true
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminating else { return .terminateLater }
        terminating = true
        Task { @MainActor in
            await host.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
