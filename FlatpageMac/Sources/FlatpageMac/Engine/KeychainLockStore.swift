import CryptoKit
import Foundation
import Security

/// Persists passcode hash, cooldown timestamps, and tamper-resistant rules backup inside macOS Keychain.
/// Deleting local JSON or UserDefaults files cannot bypass limits or reset the 10-minute wait timer.
public final class KeychainLockStore: Sendable {
    public struct LockPayload: Codable, Equatable, Sendable {
        public var salt: String
        public var passcodeHash: String
        public var cooldownUnlockAt: Date?     // When 10-minute wait completes
        public var cooldownExpiresAt: Date?    // Window during which loosening is permitted (15 min)
        public var rulesSnapshotJSON: Data?    // Backup copy of strict limits/blocked sites

        public init(
            salt: String,
            passcodeHash: String,
            cooldownUnlockAt: Date? = nil,
            cooldownExpiresAt: Date? = nil,
            rulesSnapshotJSON: Data? = nil
        ) {
            self.salt = salt
            self.passcodeHash = passcodeHash
            self.cooldownUnlockAt = cooldownUnlockAt
            self.cooldownExpiresAt = cooldownExpiresAt
            self.rulesSnapshotJSON = rulesSnapshotJSON
        }
    }

    private let service = "com.overcast.paper.limits.keychain"
    private let account = "lock-state-v1"

    public init() {}

    public func load() -> LockPayload? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(LockPayload.self, from: data)
    }

    @discardableResult
    public func save(_ payload: LockPayload) -> Bool {
        guard let data = try? JSONEncoder().encode(payload) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return updateStatus == errSecSuccess
    }

    public func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    public static func hashPasscode(_ passcode: String, salt: String) -> String {
        let input = Data("\(salt)::\(passcode)".utf8)
        let digest = SHA256.hash(data: input)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func setPasscode(_ passcode: String, rulesBackup: Data?) -> Bool {
        let salt = UUID().uuidString
        let hash = Self.hashPasscode(passcode, salt: salt)
        let payload = LockPayload(salt: salt, passcodeHash: hash, cooldownUnlockAt: nil, cooldownExpiresAt: nil, rulesSnapshotJSON: rulesBackup)
        return save(payload)
    }

    public func verifyPasscode(_ passcode: String) -> Bool {
        guard let payload = load() else { return true }
        return Self.hashPasscode(passcode, salt: payload.salt) == payload.passcodeHash
    }
}
