import Foundation
import Security

enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: Bundle.main.bundleIdentifier ?? "com.mergebell.app",
        kSecAttrAccount as String: "gitlab-token",
    ]

    static func read() -> String {
        var match = query
        match[kSecReturnData as String] = true
        match[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(match as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return ""
        }

        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ token: String) throws {
        SecItemDelete(query as CFDictionary)
        guard !token.isEmpty else {
            return
        }

        var item = query
        item[kSecAttrLabel as String] = "\(AppInfo.name) token"
        item[kSecValueData as String] = Data(token.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw AppError(message: SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)")
        }
    }
}
