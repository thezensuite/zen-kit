import AppKit
import XCTest
@testable import ZenCompatibility

final class CompatibilityTests: XCTestCase {
    func testCurrentMatchesHost() {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        XCTAssertEqual(ZenOSVersion.current, ZenOSVersion(os.majorVersion, os.minorVersion, os.patchVersion))
    }

    func testExplicitAllowlistAndPermissionPrecedence() {
        for major in [14, 15, 26, 27, 28, 100] {
            for trusted in [false, true] {
                let os = ZenOSVersion(major, 1, 2)
                let result = ZenCapability.evaluate(on: os, supportedMajors: [15, 26],
                                                    requiresAccessibility: true, trusted: trusted)
                let expected: ZenCapability = (major == 15 || major == 26)
                    ? (trusted ? .available : .needsAccessibility) : .unsupportedSystem
                XCTAssertEqual(result, expected)
                XCTAssertEqual(ZenCapability.evaluate(on: os, requiresAccessibility: false, trusted: trusted), .available)
            }
        }
        XCTAssertEqual(ZenCapability.evaluate(supportedMajors: [], requiresAccessibility: false, trusted: true),
                       .unsupportedSystem)
    }

    func testPermissionLabelChangesAtMinorBoundary() {
        for os in [ZenOSVersion(27), ZenOSVersion(27, 2, 1)] {
            XCTAssertEqual(ZenPermissions.accessibilityName(on: os), "Device Control and Data Access")
        }
        for os in [ZenOSVersion(15), ZenOSVersion(26), ZenOSVersion(27, 3), ZenOSVersion(28)] {
            XCTAssertEqual(ZenPermissions.accessibilityName(on: os), "Accessibility")
        }
    }

    @MainActor func testChecksAreSilentAndReflectRevocation() {
        var trusted = false
        var events = [String]()
        let access = ZenPermissions(check: { trusted }, prompt: { events.append("prompt") },
                                    open: { events.append($0.absoluteString) })
        XCTAssertFalse(access.isTrusted)
        XCTAssertTrue(events.isEmpty)
        let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        access.openAccessibilitySettings()
        XCTAssertEqual(events, ["prompt", address])
        trusted = true
        XCTAssertTrue(access.isTrusted)
        access.openAccessibilitySettings()
        trusted = false
        XCTAssertFalse(access.isTrusted)
        XCTAssertEqual(events, ["prompt", address, address])
    }

    func testFrameRejectsMissingAndMismatchedValues() throws {
        var origin = CGPoint(x: -300, y: 10)
        var size = CGSize(width: 40, height: 20)
        let point = try XCTUnwrap(AXValueCreate(.cgPoint, &origin))
        let extent = try XCTUnwrap(AXValueCreate(.cgSize, &size))
        XCTAssertEqual(ZenAX.frame(position: point, size: extent), CGRect(origin: origin, size: size))
        XCTAssertNil(ZenAX.frame(position: nil, size: extent))
        XCTAssertNil(ZenAX.frame(position: point, size: point))
        XCTAssertNil(ZenAX.frame(position: "x" as CFString, size: extent))
    }

    func testInvalidTimeoutAndElementTypes() {
        let root = AXUIElementCreateApplication(getpid())
        for interval: Float in [0, -1, .nan, .infinity] {
            XCTAssertEqual(ZenAX.setTimeout(interval, on: root), .illegalArgument)
        }
        XCTAssertNil(ZenAX.asElement(nil))
        XCTAssertNil(ZenAX.asElement("test" as CFString))
        XCTAssertTrue(CFEqual(ZenAX.asElement(root), root))
    }
}
