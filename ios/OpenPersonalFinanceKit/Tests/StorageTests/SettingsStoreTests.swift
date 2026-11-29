import Domain
import Foundation
import Security
import Synchronization
import Testing

@testable import Storage

struct SettingsStoreTests {
    @Test func storedSettingsRoundTripsToDomain() throws {
        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let original = ServerSettings(endpoint: endpoint, apiKey: "secret-key-123")

        let encoded = try JSONEncoder().encode(StoredServerSettings(original))
        let decoded = try JSONDecoder().decode(StoredServerSettings.self, from: encoded)
        let roundTripped = try decoded.toDomain()

        #expect(roundTripped == original)
    }

    @Test func savesLoadsAndUpdatesWithAppGroupAndAfterFirstUnlock() async throws {
        let keychain = StubKeychainClient()
        let store = SettingsStore(keychain: keychain)

        #expect(try await store.load() == nil)

        let firstURL = try #require(URL(string: "https://budget.example.com/api"))
        let first = ServerSettings(endpoint: firstURL, apiKey: "key-one")
        try await store.save(first)
        #expect(try await store.load() == first)

        let savedAttributes = keychain.lastSavedAttributes()
        #expect(savedAttributes.accessGroup == AppGroupDirectory.identifier)
        #expect(savedAttributes.accessible == (kSecAttrAccessibleAfterFirstUnlock as String))
        #expect(savedAttributes.service == SettingsStore.defaultService)
        #expect(savedAttributes.account == SettingsStore.account)

        let secondURL = try #require(URL(string: "https://budget2.example.com/api"))
        let second = ServerSettings(endpoint: secondURL, apiKey: "key-two")
        try await store.save(second)
        #expect(try await store.load() == second)
    }

    @Test func fallsBackWhenAccessGroupEntitlementIsMissing() async throws {
        let keychain = StubKeychainClient(rejectAccessGroup: true)
        let store = SettingsStore(keychain: keychain)

        let endpoint = try #require(URL(string: "https://budget.example.com/api"))
        let settings = ServerSettings(endpoint: endpoint, apiKey: "key-one")
        try await store.save(settings)

        #expect(try await store.load() == settings)
        #expect(keychain.lastSavedAttributes().accessGroup == nil)
    }

    @Test func throwsMalformedDataOnCorruptPayload() async {
        let keychain = StubKeychainClient(rawData: Data("not-json".utf8))
        let store = SettingsStore(keychain: keychain)

        await #expect(throws: SettingsStoreError.malformedData) {
            _ = try await store.load()
        }
    }

    @Test func throwsKeychainFailureOnUnexpectedStatus() async {
        let keychain = StubKeychainClient(forcedStatus: errSecAuthFailed)
        let store = SettingsStore(keychain: keychain)

        await #expect(throws: SettingsStoreError.keychainFailure(errSecAuthFailed)) {
            _ = try await store.load()
        }
    }
}

private final class StubKeychainClient: KeychainClient {
    struct Attributes: Sendable {
        var service: String?
        var account: String?
        var accessGroup: String?
        var accessible: String?
    }

    private struct State: Sendable {
        var data: Data?
        var attributes = Attributes()
    }

    private let rejectAccessGroup: Bool
    private let forcedStatus: OSStatus?
    private let state: Mutex<State>

    init(
        rawData: Data? = nil,
        rejectAccessGroup: Bool = false,
        forcedStatus: OSStatus? = nil
    ) {
        self.rejectAccessGroup = rejectAccessGroup
        self.forcedStatus = forcedStatus
        state = Mutex(State(data: rawData))
    }

    func lastSavedAttributes() -> Attributes {
        state.withLock { $0.attributes }
    }

    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, data: Data?) {
        if let forcedStatus { return (forcedStatus, nil) }
        if rejectAccessGroup, query[kSecAttrAccessGroup as String] != nil {
            return (errSecMissingEntitlement, nil)
        }
        return state.withLock { current in
            guard let data = current.data else {
                return (errSecItemNotFound, nil)
            }
            return (errSecSuccess, data)
        }
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        if let forcedStatus { return forcedStatus }
        if rejectAccessGroup, attributes[kSecAttrAccessGroup as String] != nil {
            return errSecMissingEntitlement
        }
        let data = attributes[kSecValueData as String] as? Data
        let extracted = Self.extractAttributes(from: attributes)
        return state.withLock { current in
            current.data = data
            current.attributes = extracted
            return errSecSuccess
        }
    }

    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        if let forcedStatus { return forcedStatus }
        if rejectAccessGroup, query[kSecAttrAccessGroup as String] != nil {
            return errSecMissingEntitlement
        }
        let data = attributes[kSecValueData as String] as? Data
        let accessible = attributes[kSecAttrAccessible as String] as? String
        let queryAttributes = Self.extractAttributes(from: query)
        return state.withLock { current in
            guard current.data != nil else {
                return errSecItemNotFound
            }
            current.data = data
            current.attributes = Attributes(
                service: queryAttributes.service,
                account: queryAttributes.account,
                accessGroup: queryAttributes.accessGroup,
                accessible: accessible
            )
            return errSecSuccess
        }
    }

    private static func extractAttributes(from dictionary: [String: Any]) -> Attributes {
        Attributes(
            service: dictionary[kSecAttrService as String] as? String,
            account: dictionary[kSecAttrAccount as String] as? String,
            accessGroup: dictionary[kSecAttrAccessGroup as String] as? String,
            accessible: dictionary[kSecAttrAccessible as String] as? String
        )
    }
}
