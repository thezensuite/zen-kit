import Foundation
import LocalAuthentication
import Security
import XCTest
@testable import ZenProductEvents

private final class Store: @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?
    var identity: SharedIdentity {
        SharedIdentity(read: {
            self.lock.lock()
            defer { self.lock.unlock() }
            return (self.data == nil ? errSecItemNotFound : errSecSuccess, self.data)
        }, add: { value in
            self.lock.lock()
            defer { self.lock.unlock() }
            guard self.data == nil else { return errSecDuplicateItem }
            self.data = value
            return errSecSuccess
        })
    }
}

private actor Recorder {
    var events = [ZenAnalytics.Event]()
    func record(_ value: ZenAnalytics.Event) -> Int {
        events.append(value)
        return 204
    }
}

final class ZenAnalyticsTests: XCTestCase {
    func testKeychainQuery() {
        let query = SharedIdentity.query("TESTGROUP1.com.thezensuite.analytics")
        XCTAssertEqual(query[kSecAttrSynchronizable] as? Bool, false)
        XCTAssertEqual(query[kSecUseDataProtectionKeychain] as? Bool, true)
        XCTAssertEqual(query[kSecAttrAccessGroup] as? String, "TESTGROUP1.com.thezensuite.analytics")
        XCTAssertEqual((query[kSecUseAuthenticationContext] as? LAContext)?.interactionNotAllowed, true)
    }

    func testNoFallbackOrOverwrite() {
        for status in [errSecInteractionNotAllowed, errSecMissingEntitlement, errSecAuthFailed, errSecSuccess] {
            let source = SharedIdentity(read: { (status, Data("invalid".utf8)) },
                                        add: { _ in XCTFail("Unexpected write"); return errSecSuccess })
            XCTAssertNil(source.resolve())
        }
        XCTAssertNil(SharedIdentity(read: { (errSecItemNotFound, nil) },
                                    add: { _ in errSecMissingEntitlement }).resolve())
    }

    func testConcurrentFirstLaunch() async {
        let store = Store()
        var ids = Set<UUID>()
        await withTaskGroup(of: UUID?.self) { group in
            for _ in 0..<32 { group.addTask { store.identity.resolve() } }
            for await value in group {
                XCTAssertNotNil(value)
                if let value { ids.insert(value) }
            }
        }
        XCTAssertEqual(ids.count, 1)
        XCTAssertEqual(store.identity.resolve(), ids.first)
        XCTAssertNotEqual(Store().identity.resolve(), ids.first)
    }

    func testProductOwnership() async throws {
        let store = Store()
        let recorder = Recorder()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        for product in ZenAnalytics.Product.allCases {
            XCTAssertNil(ZenAnalytics.configured(product))
            XCTAssertNil(product.distribution(in: "org.example.other"))
            let modes = product == .ZenSuite ? ["suite"] : ["standalone", "plugin"]
            for mode in modes {
                let host = mode == "standalone" ? product.rawValue : "ZenSuite"
                XCTAssertEqual(product.distribution(in: "com.thezensuite." + host), mode)
                let client = ZenAnalytics(product, distribution: mode, version: "1.0.0",
                    identity: store.identity, file: dir.appendingPathComponent(product.rawValue + mode),
                    send: { await recorder.record($0) })
                client.launched()
                client.manage(.enabled, tool: .SwitchZen)
                client.completed()
            }
        }
        for _ in 0..<200 {
            if await recorder.events.count >= 17 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let events = await recorder.events
        XCTAssertEqual(events.count, 17)
        XCTAssertEqual(Set(events.map(\.deviceID)).count, 1)
        XCTAssertEqual(Set(events.map(\.eventID)).count, 17)
        XCTAssertEqual(events.filter { $0.event == "app_launched" }.count, 6)
        XCTAssertEqual(events.filter { $0.tool != nil }.map(\.product), [.ZenSuite])
        for product in ZenAnalytics.Product.allCases where product != .ZenSuite {
            let success = events.filter { $0.event == product.action && $0.product == product }
            XCTAssertEqual(success.map(\.distribution).sorted(), ["plugin", "standalone"])
        }
    }
}
