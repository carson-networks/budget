import Domain
import Foundation
import Security
import os

package enum SettingsStoreError: Error, Equatable, Sendable {
    case keychainFailure(OSStatus)
    case malformedData
}

struct StoredServerSettings: Codable, Equatable, Sendable {
    let endpoint: String
    let apiKey: String

    init(_ settings: ServerSettings) {
        endpoint = settings.endpoint.absoluteString
        apiKey = settings.apiKey
    }

    func toDomain() throws -> ServerSettings {
        guard let url = URL(string: endpoint) else {
            throw SettingsStoreError.malformedData
        }
        return ServerSettings(endpoint: url, apiKey: apiKey)
    }
}

protocol KeychainClient: Sendable {
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, data: Data?)
    func add(_ attributes: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus
}

struct SecurityKeychainClient: KeychainClient {
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, data: Data?) {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return (status, item as? Data)
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        SecItemAdd(attributes as CFDictionary, nil)
    }

    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }
}

package actor SettingsStore: SettingsStoring {
    static let defaultService = "net.carsonnetworks.OpenPersonalFinance"
    static let account = "serverSettings"

    private let service: String
    private let accessGroup: String?
    private let keychain: any KeychainClient

    package init(
        service: String = defaultService,
        accessGroup: String? = AppGroupDirectory.identifier
    ) {
        self.init(service: service, accessGroup: accessGroup, keychain: SecurityKeychainClient())
    }

    init(
        service: String = defaultService,
        accessGroup: String? = AppGroupDirectory.identifier,
        keychain: any KeychainClient
    ) {
        self.service = service
        self.accessGroup = accessGroup
        self.keychain = keychain
    }

    package func load() throws -> ServerSettings? {
        let data = try readData(useAccessGroup: accessGroup != nil)
        guard let data else { return nil }
        let stored: StoredServerSettings
        do {
            stored = try JSONDecoder().decode(StoredServerSettings.self, from: data)
        } catch {
            throw SettingsStoreError.malformedData
        }
        return try stored.toDomain()
    }

    package func save(_ settings: ServerSettings) throws {
        let data = try JSONEncoder().encode(StoredServerSettings(settings))
        try writeData(data, useAccessGroup: accessGroup != nil)
    }

    private func readData(useAccessGroup: Bool) throws -> Data? {
        var query = baseQuery(useAccessGroup: useAccessGroup)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        let result = keychain.copyMatching(query)
        if result.status == errSecMissingEntitlement, useAccessGroup {
            Log.logger.warning("Keychain access group unavailable; falling back to default keychain")
            return try readData(useAccessGroup: false)
        }
        if result.status == errSecItemNotFound {
            return nil
        }
        guard result.status == errSecSuccess else {
            Log.logger.error("Keychain read failed with status \(result.status, privacy: .public)")
            throw SettingsStoreError.keychainFailure(result.status)
        }
        guard let data = result.data else {
            throw SettingsStoreError.malformedData
        }
        return data
    }

    private func writeData(_ data: Data, useAccessGroup: Bool) throws {
        let query = baseQuery(useAccessGroup: useAccessGroup)
        let updateAttributes: [String: Any] = [
            kSecValueData as String: data,
            // Background runs read credentials while the phone is locked; backups carry them across devices.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let updateStatus = keychain.update(query, attributes: updateAttributes)
        if updateStatus == errSecMissingEntitlement, useAccessGroup {
            Log.logger.warning("Keychain access group unavailable; falling back to default keychain")
            try writeData(data, useAccessGroup: false)
            return
        }
        if updateStatus == errSecSuccess {
            return
        }
        guard updateStatus == errSecItemNotFound else {
            Log.logger.error("Keychain update failed with status \(updateStatus, privacy: .public)")
            throw SettingsStoreError.keychainFailure(updateStatus)
        }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let addStatus = keychain.add(addQuery)
        if addStatus == errSecMissingEntitlement, useAccessGroup {
            Log.logger.warning("Keychain access group unavailable; falling back to default keychain")
            try writeData(data, useAccessGroup: false)
            return
        }
        guard addStatus == errSecSuccess else {
            Log.logger.error("Keychain add failed with status \(addStatus, privacy: .public)")
            throw SettingsStoreError.keychainFailure(addStatus)
        }
    }

    private func baseQuery(useAccessGroup: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: Self.account,
        ]
        if useAccessGroup, let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}
