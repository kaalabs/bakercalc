import Foundation
import Security

/// Where the active Gemini API key was loaded from.
public enum APIKeySource: Equatable, Sendable {
    case keychain
    case environment(variableName: String)
    case none

    public var statusDescription: String {
        switch self {
        case .keychain:
            return "Saved securely in macOS Keychain"
        case .environment(let name):
            return "Loaded from \(name) environment variable"
        case .none:
            return "Not configured"
        }
    }
}

/// Secure macOS Keychain storage for the user's Gemini API key,
/// with automatic fallback to `GEMINI_API_KEY` or `GOOGLE_API_KEY`.
public enum APIKeyStore {
    private static let service = "com.bakercalc.mac.gemini-api-key"
    private static let account = "default"

    public static func loadKey() -> (key: String?, source: APIKeySource) {
        if let stored = readKeychain(), !stored.isEmpty {
            return (stored, .keychain)
        }
        let env = ProcessInfo.processInfo.environment
        if let envKey = env["GEMINI_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines), !envKey.isEmpty {
            return (envKey, .environment(variableName: "GEMINI_API_KEY"))
        }
        if let envKey = env["GOOGLE_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines), !envKey.isEmpty {
            return (envKey, .environment(variableName: "GOOGLE_API_KEY"))
        }
        return (nil, .none)
    }

    @discardableResult
    public static func saveToKeychain(_ rawKey: String) -> Bool {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return deleteFromKeychain()
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            addQuery[kSecAttrLabel as String] = "BakerCalc Gemini API Key"
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            return addStatus == errSecSuccess
        }
        return false
    }

    @discardableResult
    public static func deleteFromKeychain() -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    private static func readKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
