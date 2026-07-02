import Foundation
import Security

public protocol SecretStore: Sendable {
    func store(_ secret: String, for reference: String) async throws
    func read(reference: String) async throws -> String?
    func delete(reference: String) async throws
}

public actor InMemorySecretStore: SecretStore {
    private var secrets: [String: String] = [:]

    public init() {}

    public func store(_ secret: String, for reference: String) async throws {
        secrets[reference] = secret
    }

    public func read(reference: String) async throws -> String? {
        secrets[reference]
    }

    public func delete(reference: String) async throws {
        secrets.removeValue(forKey: reference)
    }
}

public struct KeychainSecretStore: SecretStore {
    private let service: String

    public init(service: String = "com.sarthchawla.DevAssistWidget") {
        self.service = service
    }

    public func store(_ secret: String, for reference: String) async throws {
        let data = Data(secret.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: reference
        ]

        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError(status: status)
        }
    }

    public func read(reference: String) async throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: reference,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError(status: status)
        }
        guard let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func delete(reference: String) async throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: reference
        ]
        SecItemDelete(query as CFDictionary)
    }
}

public struct KeychainError: Error, CustomStringConvertible, Sendable {
    public let status: OSStatus

    public var description: String {
        SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
    }
}

public extension CredentialInput {
    func resolve(using store: SecretStore, providerID: ProviderID) async throws -> String {
        switch self {
        case .apiToken(let value):
            return value
        case .keychainReference(let reference):
            guard let token = try await store.read(reference: reference), !token.isEmpty else {
                throw MonitorError.missingToken(providerID)
            }
            return token
        }
    }
}
