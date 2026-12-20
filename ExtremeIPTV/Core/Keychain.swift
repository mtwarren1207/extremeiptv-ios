import Foundation
import Security

/// A tiny wrapper around the iPhone Keychain (the encrypted store iOS keeps for passwords).
enum Keychain {
    private static let service = "com.micah.extremeiptv"

    private static func baseQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }

    static func data(for key: String) -> Data? {
        var q = baseQuery(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    /// Saves the data (nil deletes it)
    static func set(_ data: Data?, for key: String) {
        SecItemDelete(baseQuery(key) as CFDictionary)
        guard let data else { return }
        var q = baseQuery(key)
        q[kSecValueData as String] = data
        // Readable after the phone has been unlocked once since restart, so playback can resume in the background.
        // "ThisDeviceOnly": never copied to iCloud or to another phone.
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        if status != errSecSuccess {
            Task { @MainActor in ErrorLog.shared.record("Could not save the login in the Keychain (error \(status)).") }
        }
    }
}
