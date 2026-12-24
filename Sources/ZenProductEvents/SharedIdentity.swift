import Foundation
import LocalAuthentication
import Security

// Each signed host must have the same provisioned Keychain Sharing group.
// Plug-ins run with their host's entitlements. Never derive an ID from hardware.
public struct SharedIdentity: Sendable {
    typealias Read = @Sendable () -> (OSStatus, Data?)
    typealias Add = @Sendable (Data) -> OSStatus
    private let read: Read
    private let add: Add

    init(read: @escaping Read, add: @escaping Add) {
        self.read = read
        self.add = add
    }

    public init(accessGroup: String) {
        self.init(read: {
            var query = Self.query(accessGroup)
            query[kSecReturnData] = true
            query[kSecMatchLimit] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            return (status, result as? Data)
        }, add: { bytes in
            var query = Self.query(accessGroup)
            query[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            query[kSecValueData] = bytes
            return SecItemAdd(query as CFDictionary, nil)
        })
    }

    static func query(_ group: String) -> [CFString: Any] {
        let context = LAContext()
        context.interactionNotAllowed = true
        return [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "com.thezensuite.analytics",
            kSecAttrAccount: "shared-id-v1",
            kSecAttrAccessGroup: group,
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
            kSecUseAuthenticationContext: context
        ]
    }

    // Run off the UI thread, only after collection has been enabled.
    func resolve() -> UUID? {
        let (status, bytes) = read()
        if status == errSecSuccess { return Self.decode(bytes) }
        guard status == errSecItemNotFound else { return nil }
        let candidate = UUID()
        switch add(Data(candidate.uuidString.utf8)) {
        case errSecSuccess: return candidate
        case errSecDuplicateItem:
            // Another app won the first-launch race. Never overwrite its ID.
            let (retry, winner) = read()
            return retry == errSecSuccess ? Self.decode(winner) : nil
        default: return nil
        }
    }

    private static func decode(_ bytes: Data?) -> UUID? {
        guard let bytes, let value = String(data: bytes, encoding: .utf8),
              let uuid = UUID(uuidString: value), uuid.uuid.6 >> 4 == 4,
              uuid.uuid.8 >> 6 == 2 else { return nil }
        return uuid
    }
}
