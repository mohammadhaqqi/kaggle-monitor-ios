import Foundation
import Security

/// Tokens live only in the iOS Keychain, never in files or UserDefaults.
enum Keychain {
    private static let service = "KaggleMonitor"

    private static func query(_ id: Int) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "token-\(id)",
        ]
    }

    static func get(_ id: Int) -> String? {
        var q = query(id)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func set(_ id: Int, _ token: String) -> Bool {
        let data = Data(token.utf8)
        let q = query(id)
        if SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecSuccess {
            return true
        }
        var add = q
        add[kSecValueData as String] = data
        // Readable after the first unlock, so a background refresh can still use it with the screen locked.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func remove(_ id: Int) {
        SecItemDelete(query(id) as CFDictionary)
    }
}
