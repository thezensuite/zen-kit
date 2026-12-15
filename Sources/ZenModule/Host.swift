import AppKit
import SwiftUI
import ZenSystem
import ZenUI

/// Registration is inert. Only makeSession may create feature state.
@MainActor
public protocol ZenModule {
    var id: String { get }
    var name: String { get }
    var legacyIDs: [String] { get }
    func makeSession(in context: ZenModuleContext) -> any ZenSession
}

extension ZenModule {
    public var legacyIDs: [String] { [] }
}

/// A fresh instance per activation. stop must finish all outstanding work before returning.
@MainActor
public protocol ZenSession: AnyObject {
    func start()
    func stop() async
    func presentFeature()
    func settingsView() -> AnyView
}

@MainActor
public struct ZenModuleContext {
    public let services: ZenServices
    public let defaults: UserDefaults
    public let storageID: String
    public let standalone: Bool
    public let requestSettings: (() -> Void)?

    public func settings<V: View>(_ view: V) -> AnyView {
        let configured = view.defaultAppStorage(defaults)
        return standalone ? AnyView(configured) : AnyView(configured.zenEmbeddedSettings())
    }
}

public enum ZenModuleError: Error, Equatable {
    case duplicate(String), unknown(String), busy(String), unavailable(String), inUse(String)
}

/// Both the standalone app and the suite take the same per-user advisory lock.
/// Keep the inode in place so a new opener cannot race an unlock and unlink.
private final class ModuleLease {
    private let descriptor: Int32

    init(id: String) throws {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
            .appendingPathComponent("ZenSuite/ModuleLocks", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let file = directory.appendingPathComponent("zen-module-\(id).lock")
        let fd = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw ZenModuleError.unavailable(id) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            throw ZenModuleError.inUse(id)
        }
        descriptor = fd
    }

    deinit { close(descriptor) }
}

@MainActor
public final class ZenModuleHost {
    public let services: ZenServices
    public let modules: [any ZenModule]
    private let standalone: Bool
    private let namespace: String
    private let openSettings: ((String) -> Void)?
    private var running: [String: (session: any ZenSession, lease: ModuleLease)] = [:]
    private var changing = Set<String>()
    private var closing = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public convenience init(modules: [any ZenModule], services: ZenServices? = nil,
                            namespace: String = Bundle.main.bundleIdentifier ?? "ZenSuite",
                            openSettings: ((String) -> Void)? = nil) throws {
        try self.init(modules: modules, services: services ?? ZenServices(), namespace: namespace,
                      standalone: false, openSettings: openSettings)
    }

    init(modules: [any ZenModule], services: ZenServices, namespace: String,
         standalone: Bool, openSettings: ((String) -> Void)?) throws {
        var ids = Set<String>()
        for module in modules {
            guard module.id.range(of: #"^[a-zA-Z0-9.-]+$"#, options: .regularExpression) != nil
            else { throw ZenModuleError.unavailable(module.id) }
            guard ids.insert(module.id).inserted else { throw ZenModuleError.duplicate(module.id) }
        }
        self.services = services
        self.modules = modules
        self.namespace = namespace
        self.standalone = standalone
        self.openSettings = openSettings
    }

    public func isEnabled(_ id: String) -> Bool { running[id] != nil }

    /// Start shared services exactly once when the host is ready, independently of feature toggles.
    public func startServices() { services.start() }

    public func enable(_ id: String) throws {
        guard !closing, changing.insert(id).inserted else { throw ZenModuleError.busy(id) }
        defer { didChange(id) }
        guard running[id] == nil else { return }
        guard let module = modules.first(where: { $0.id == id }) else { throw ZenModuleError.unknown(id) }
        let lease = try ModuleLease(id: id)
        for bundle in [id] + module.legacyIDs {
            if NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
                .contains(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) {
                throw ZenModuleError.inUse(id)
            }
        }
        let storageID = standalone ? id : "\(namespace).modules.\(id)"
        guard let store = standalone ? UserDefaults.standard : UserDefaults(suiteName: storageID)
        else { throw ZenModuleError.unavailable(id) }
        let context = ZenModuleContext(services: services, defaults: store, storageID: storageID,
            standalone: standalone, requestSettings: openSettings.map { callback in { callback(id) } })
        let session = module.makeSession(in: context)
        running[id] = (session, lease)
        session.start()
    }

    public func disable(_ id: String) async throws {
        guard modules.contains(where: { $0.id == id }) else { throw ZenModuleError.unknown(id) }
        guard changing.insert(id).inserted else { throw ZenModuleError.busy(id) }
        defer { didChange(id) }
        guard let entry = running[id] else { return }
        await entry.session.stop()
        running.removeValue(forKey: id)
    }

    private func didChange(_ id: String) {
        changing.remove(id)
        if changing.isEmpty {
            let pending = waiters
            waiters.removeAll()
            for waiter in pending { waiter.resume() }
        }
    }

    public func present(_ id: String) {
        if !changing.contains(id) { running[id]?.session.presentFeature() }
    }

    public func settingsView(for id: String) -> AnyView? {
        changing.contains(id) ? nil : running[id]?.session.settingsView()
    }

    /// Call before releasing the host or replying to applicationShouldTerminate.
    public func shutdown() async {
        closing = true
        while !changing.isEmpty { await withCheckedContinuation { waiters.append($0) } }
        for module in modules.reversed() where running[module.id] != nil {
            try? await disable(module.id)
        }
        while !changing.isEmpty { await withCheckedContinuation { waiters.append($0) } }
    }
}
