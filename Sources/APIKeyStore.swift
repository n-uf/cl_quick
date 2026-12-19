// APIKeyStore: the one file in cl_quick that touches the Keychain, and only for its own entry: a generic password with the
// service "cl_quick API key" and the account the profile's id, for a profile's Console API key. It asks for exactly that
// service and account, by name: it never lists or searches the Keychain, never asks for another service or another kind of
// item, and never reads Claude Code's own items (its sign-in is Claude Code's alone). Checks/signin.sh lints every other
// file for any Keychain name at all and this one for what it may not hold, and proves the lint on probe files.
//
// Nothing here runs in a check: every check uses MemoryAPIKeyStore (APIKey.swift), and main.swift is the one place that
// installs this store, only for the running app.

import Foundation
import Security

final class KeychainAPIKeyStore: APIKeyStoring {
    static let service = "cl_quick API key"

    init() {}

    /// The item of one profile, by its exact service and account.
    private func item(_ profile: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service, kSecAttrAccount as String: profile]
    }

    func save(_ key: String, profile: String) -> Bool {
        guard let data = key.data(using: .utf8) else { return false }
        // the masked stand-in rides along as the item's comment, so the card can show it without reading the key
        let fields: [String: Any] = [kSecValueData as String: data, kSecAttrComment as String: APIKeyText.mask(key),
                                     kSecAttrLabel as String: Self.service]
        let updated = SecItemUpdate(item(profile) as CFDictionary, fields as CFDictionary)
        if updated == errSecSuccess { return true }
        guard updated == errSecItemNotFound else { return false }
        var new = item(profile)
        for (k, v) in fields { new[k] = v }
        new[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }

    func read(profile: String) -> String? {
        var q = item(profile)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func masked(profile: String) -> String? {
        var q = item(profile)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let attrs = out as? [String: Any] else { return nil }
        return (attrs[kSecAttrComment as String] as? String) ?? (APIKeyText.prefix + "…")
    }

    /// Gone when it is deleted or was never there; anything else (the Keychain refused) is a key that is still kept.
    func remove(profile: String) -> Bool {
        let status = SecItemDelete(item(profile) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
