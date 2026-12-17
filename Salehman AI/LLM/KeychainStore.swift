import Foundation
import Security

enum KeychainStore {

    /// Service identifier — falls back to a stable string if the bundle ID
    /// isn't readable (e.g. in unit-test contexts where the host bundle
    /// isn't yet set up).
    nonisolated private static let service = "org.example.salehman.study.local-only"

    // MARK: - Account identifiers

    enum Account: String {

        case nvidiaAPIKey   = "nvidia-api-key"

        case unslothStudioAPIKey = "unsloth-studio-api-key"

        case hfToken = "hf-token"
        case vllmAPIKey = "vllm-api-key"
    }

    // MARK: - CRUD

    /// Read the value at `account`. Returns nil if missing or unreadable.
    nonisolated static func read(_ account: Account) -> String? {
        guard NSClassFromString("XCTestCase") == nil, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return nil }
        let query: [String: Any] = [
            kSecClass as String:            kSecClassGenericPassword,
            kSecAttrService as String:      service,
            kSecAttrAccount as String:      account.rawValue,
            kSecReturnData as String:       true,
            kSecMatchLimit as String:       kSecMatchLimitOne,
        ]
        var item: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let str  = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @discardableResult
    nonisolated static func write(_ value: String, to account: Account) -> Bool {
        guard NSClassFromString("XCTestCase") == nil, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return false }
        guard let data = value.data(using: .utf8) else { return false }

        let baseQuery: [String: Any] = [
            kSecClass as String:        kSecClassGenericPassword,
            kSecAttrService as String:  service,
            kSecAttrAccount as String:  account.rawValue,
        ]
        let attrs: [String: Any] = [kSecValueData as String: data]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attrs as CFDictionary)
        if updateStatus == errSecSuccess { return true }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data

        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        return addStatus == errSecSuccess
    }

    /// Delete the entry at `account`. Idempotent — silently succeeds when
    /// there is nothing to delete.
    @discardableResult
    nonisolated static func delete(_ account: Account) -> Bool {
        guard NSClassFromString("XCTestCase") == nil, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return false }
        let query: [String: Any] = [
            kSecClass as String:        kSecClassGenericPassword,
            kSecAttrService as String:  service,
            kSecAttrAccount as String:  account.rawValue,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// Convenience: does an entry exist at all?
    nonisolated static func has(_ account: Account) -> Bool {
        read(account) != nil
    }
}
