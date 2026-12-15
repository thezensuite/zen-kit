import Foundation

/// Inject a value into policy tests. Always use #available for calling a new SDK API.
public struct ZenOSVersion: Equatable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(_ major: Int, _ minor: Int = 0, _ patch: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public static let current: Self = {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return Self(os.majorVersion, os.minorVersion, os.patchVersion)
    }()
}
