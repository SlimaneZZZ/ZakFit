import Foundation
import Testing
@testable import ZakFit

struct TokenStoreTests {
    // Trousseau réel du simulateur, sur un service propre au test pour ne pas toucher la session de l'app.
    @Test func keychainWritesReadsReplacesAndDeletes() throws {
        let store = KeychainTokenStore(service: "com.zakfit.tests.\(UUID().uuidString)")
        defer { try? store.deleteToken() }

        #expect(try store.readToken() == nil)
        try store.saveToken("first-token")
        #expect(try store.readToken() == "first-token")
        try store.saveToken("second-token")
        #expect(try store.readToken() == "second-token")
        try store.deleteToken()
        #expect(try store.readToken() == nil)
        // Effacer une entrée absente n'est pas une erreur.
        try store.deleteToken()
    }

    @Test func keychainEntryIsThisDeviceOnlyAfterFirstUnlock() throws {
        let service = "com.zakfit.tests.\(UUID().uuidString)"
        let store = KeychainTokenStore(service: service)
        defer { try? store.deleteToken() }
        try store.saveToken("token")
        try store.saveToken("replaced")

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var result: CFTypeRef?
        #expect(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
        let items = try #require(result as? [[String: Any]])
        #expect(items.count == 1)
        #expect(items.first?[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    @Test func firstLaunchPurgeRunsOnce() throws {
        let suiteName = "com.zakfit.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = InMemoryTokenStore(token: "left-by-previous-install")

        try FirstLaunchTokenPurge.run(defaults: defaults, tokenStore: store)
        #expect(try store.readToken() == nil)
        #expect(defaults.bool(forKey: FirstLaunchTokenPurge.flagKey))

        try store.saveToken("current-session")
        try FirstLaunchTokenPurge.run(defaults: defaults, tokenStore: store)
        #expect(try store.readToken() == "current-session")
    }

    @Test func firstLaunchPurgeRetriesWhenKeychainFails() throws {
        let suiteName = "com.zakfit.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = InMemoryTokenStore(token: "left-by-previous-install")
        store.failNextCalls(with: KeychainError(status: errSecInteractionNotAllowed))

        #expect(throws: KeychainError.self) {
            try FirstLaunchTokenPurge.run(defaults: defaults, tokenStore: store)
        }
        #expect(!defaults.bool(forKey: FirstLaunchTokenPurge.flagKey))
    }

    // I4 (sonde P7) : une entrée créée avec une autre accessibilité (ancienne version, autre réglage)
    // est corrigée par saveToken, qui passe alors par SecItemUpdate et non SecItemAdd.
    @Test func saveTokenFixesAccessibilityOfAnExistingEntry() throws {
        let service = "com.zakfit.tests.\(UUID().uuidString)"
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "session-token",
        ]
        var legacy = base
        legacy[kSecValueData as String] = Data("legacy".utf8)
        legacy[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        #expect(SecItemAdd(legacy as CFDictionary, nil) == errSecSuccess)
        let store = KeychainTokenStore(service: service)
        defer { try? store.deleteToken() }

        try store.saveToken("new")

        var query = base
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        #expect(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
        let items = try #require(result as? [[String: Any]])
        #expect(items.count == 1)
        #expect(items.first?[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        #expect(try store.readToken() == "new")
    }

    // M1 : un jeton enregistré après une purge en échec marque la purge comme faite.
    @Test func markDoneStopsLaterPurges() throws {
        let suiteName = "com.zakfit.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = InMemoryTokenStore(token: "fresh-session")

        FirstLaunchTokenPurge.markDone(defaults: defaults)
        try FirstLaunchTokenPurge.run(defaults: defaults, tokenStore: store)
        #expect(try store.readToken() == "fresh-session")
    }
}
