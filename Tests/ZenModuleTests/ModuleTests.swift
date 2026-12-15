import SwiftUI
import XCTest
import ZenSystem
@testable import ZenModule

@MainActor
private final class Probe: ZenModule {
    let id = "test.\(UUID().uuidString)"
    let name = "Probe"
    var sessions: [Session] = []
    func makeSession(in context: ZenModuleContext) -> any ZenSession {
        let session = Session(context)
        sessions.append(session)
        return session
    }
}

@MainActor
private final class Session: ZenSession {
    let context: ZenModuleContext
    var events: [String] = []
    var onStop: (() -> Void)?
    init(_ context: ZenModuleContext) { self.context = context }
    func start() { events.append("start") }
    func stop() async {
        onStop?()
        await Task.yield()
        events.append("stop")
    }
    func presentFeature() { events.append("present") }
    func settingsView() -> AnyView { context.settings(Text("Settings")) }
}

final class ModuleTests: XCTestCase {
    @MainActor func testLifecycleAndDuplicateOwnership() async throws {
        let probe = Probe()
        let services = ZenServices(previewLogin: .off, trusted: false, updates: .unavailable)
        XCTAssertThrowsError(try ZenModuleHost(modules: [probe, probe], services: services))
        let host = try ZenModuleHost(modules: [probe], services: services)
        let other = try ZenModuleHost(modules: [probe], services: services)
        XCTAssertThrowsError(try host.enable("missing"))
        XCTAssertTrue(probe.sessions.isEmpty)
        XCTAssertNil(host.settingsView(for: probe.id))
        try host.enable(probe.id)
        try host.enable(probe.id)
        XCTAssertEqual(probe.sessions.count, 1)
        host.present(probe.id)
        XCTAssertNotNil(host.settingsView(for: probe.id))
        XCTAssertThrowsError(try other.enable(probe.id))
        probe.sessions[0].onStop = {
            do { try host.enable(probe.id); XCTFail("Reentrant enable") } catch {}
            do { try other.enable(probe.id); XCTFail("Early lease release") } catch {}
        }
        try await host.disable(probe.id)
        try await host.disable(probe.id)
        probe.sessions[0].onStop = nil
        XCTAssertEqual(probe.sessions[0].events, ["start", "present", "stop"])
        try other.enable(probe.id)
        await other.shutdown()
        try host.enable(probe.id)
        await host.shutdown()
        XCTAssertEqual(probe.sessions.count, 3)
        XCTAssertEqual(probe.sessions.last?.events, ["start", "stop"])
        XCTAssertThrowsError(try host.enable(probe.id))
    }

    @MainActor func testIndependentStoresAndSharedServices() async throws {
        let a = Probe(), b = Probe()
        let services = ZenServices(previewLogin: .off, trusted: false, updates: .unavailable)
        var opened = ""
        let host = try ZenModuleHost(modules: [a, b], services: services, namespace: "test.host") { opened = $0 }
        try host.enable(a.id)
        try host.enable(b.id)
        let left = a.sessions[0].context, right = b.sessions[0].context
        defer {
            left.defaults.removePersistentDomain(forName: left.storageID)
            right.defaults.removePersistentDomain(forName: right.storageID)
        }
        XCTAssertTrue(left.services === right.services)
        XCTAssertFalse(left.standalone)
        left.defaults.set(28, forKey: "size")
        right.defaults.set(200, forKey: "size")
        XCTAssertEqual(left.defaults.integer(forKey: "size"), 28)
        XCTAssertEqual(right.defaults.integer(forKey: "size"), 200)
        right.requestSettings?()
        XCTAssertEqual(opened, b.id)
        await host.shutdown()
        XCTAssertFalse(host.isEnabled(a.id))
        XCTAssertFalse(host.isEnabled(b.id))
    }
}
