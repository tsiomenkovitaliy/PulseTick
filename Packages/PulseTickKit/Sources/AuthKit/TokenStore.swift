import Foundation
import Security

/// Хранилище токенов (например, Keychain).
public protocol TokenStore: Sendable {
    func read() -> AuthTokens?
    func save(_ tokens: AuthTokens) throws
    func clear() throws
}

public final class KeychainTokenStore: TokenStore {
    private let service = "com.yourcompany.PulseTick"
    private let account = "authTokens"

    public init() {}

    public func read() -> AuthTokens? {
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

        return try? JSONDecoder().decode(AuthTokens.self, from: data)
    }

    public func save(_ tokens: AuthTokens) throws {
        let data = try JSONEncoder().encode(tokens)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecSuccess {
            let upd = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            guard upd == errSecSuccess else { throw NSError(domain: "Keychain", code: Int(upd)) }
        } else {
            var add = query
            add[kSecValueData as String] = data
            let ins = SecItemAdd(add as CFDictionary, nil)
            guard ins == errSecSuccess else { throw NSError(domain: "Keychain", code: Int(ins)) }
        }
    }

    public func clear() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: "Keychain", code: Int(status))
        }
    }
}

