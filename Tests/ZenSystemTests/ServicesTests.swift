import XCTest
@testable import ZenSystem

@MainActor
private final class Fixture: SystemClient {
    var login: ZenLoginState = .off
    var trusted = false
    var updates: ZenUpdateState = .manual
    var events = [String]()
    var needsApproval = false
    var failLogin = false
    func start() { events.append("start") }
    func changeLogin(_ enabled: Bool) throws {
        events.append(enabled ? "enable" : "disable")
        if failLogin { throw CocoaError(.fileWriteNoPermission) }
        login = enabled ? (needsApproval ? .approvalRequired : .on) : .off
    }
    func approveLogin() { events.append("approve") }
    func changeUpdates(_ enabled: Bool) {
        events.append(enabled ? "auto" : "manual")
        updates = enabled ? .automatic : .manual
    }
    func check() { events.append("check") }
}

final class ServicesTests: XCTestCase {
    @MainActor func testInitAndRefreshOnlyReadState() {
        let fixture = Fixture()
        let service = ZenServices(client: fixture)
        XCTAssertFalse(service.trusted)
        fixture.trusted = true
        fixture.login = .on
        fixture.updates = .automatic
        service.refresh()
        XCTAssertTrue(service.trusted)
        XCTAssertEqual(service.login, .on)
        XCTAssertEqual(service.updates, .automatic)
        XCTAssertTrue(fixture.events.isEmpty)
    }

    @MainActor func testLoginIsIdempotentAndCanBeDisabled() {
        let fixture = Fixture()
        let service = ZenServices(client: fixture)
        service.setLogin(true)
        service.setLogin(true)
        service.setLogin(false)
        XCTAssertEqual(fixture.events, ["enable", "disable"])
        XCTAssertEqual(service.login, .off)
    }

    @MainActor func testApprovalCannotBeMistakenForRegistration() {
        let fixture = Fixture()
        fixture.needsApproval = true
        let service = ZenServices(client: fixture)
        service.setLogin(true)
        XCTAssertEqual(service.login, .approvalRequired)
        service.setLogin(true)
        XCTAssertEqual(fixture.events, ["enable", "approve", "approve"])
        fixture.login = .on
        service.refresh()
        XCTAssertEqual(service.login, .on)
    }

    @MainActor func testFailureKeepsRealStateAndAllowsRetry() {
        let fixture = Fixture()
        let service = ZenServices(client: fixture)
        fixture.failLogin = true
        service.setLogin(true)
        XCTAssertNotNil(service.loginError)
        XCTAssertEqual(service.login, .off)
        fixture.failLogin = false
        service.setLogin(true)
        XCTAssertNil(service.loginError)
        XCTAssertEqual(service.login, .on)
    }

    @MainActor func testUnavailableUpdaterIgnoresActions() {
        let fixture = Fixture()
        fixture.updates = .unavailable
        let service = ZenServices(client: fixture)
        service.setAutomaticUpdates(true)
        service.checkNow()
        XCTAssertTrue(fixture.events.isEmpty)
    }

    @MainActor func testUpdateActionsReadBackState() {
        let fixture = Fixture()
        let service = ZenServices(client: fixture)
        service.start()
        service.setAutomaticUpdates(true)
        XCTAssertEqual(service.updates, .automatic)
        service.setAutomaticUpdates(false)
        XCTAssertEqual(service.updates, .manual)
        service.checkNow()
        XCTAssertEqual(fixture.events, ["start", "auto", "manual", "check"])
    }

    @MainActor func testPreviewDoesNotAccessLiveServices() {
        let service = ZenServices(previewLogin: .off, trusted: false, updates: .unavailable)
        service.start()
        service.setLogin(true)
        service.checkNow()
        service.setAutomaticUpdates(true)
        service.refresh()
        XCTAssertTrue(service.isPreview)
        XCTAssertFalse(service.trusted)
        XCTAssertEqual(service.login, .off)
        XCTAssertEqual(service.updates, .unavailable)
    }

    @MainActor func testUpdaterRequiresAFeedAndPublicKey() {
        let url = "https://example.com/appcast.xml"
        let key = Data(repeating: 7, count: 32).base64EncodedString()
        XCTAssertFalse(MacClient.configured([:]))
        XCTAssertFalse(MacClient.configured(["SUFeedURL": url, "SUPublicEDKey": "placeholder"]))
        XCTAssertFalse(MacClient.configured(["SUFeedURL": "http://example.com", "SUPublicEDKey": key]))
        XCTAssertTrue(MacClient.configured(["SUFeedURL": url, "SUPublicEDKey": key]))
    }

    func testInvalidShortcutDoesNotRegister() {
        XCTAssertNil(ZenShortcut(keyCode: -1, modifiers: 0, signature: 1))
        XCTAssertNil(ZenShortcut.pressedID(nil, signature: 1))
    }
}
