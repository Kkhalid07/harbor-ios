import XCTest
@testable import Harbor

final class ProviderRegistryTests: XCTestCase {
    func testUniqueRegistryIDsAndSupportedProfiles() {
        XCTAssertEqual(Set(ProviderRegistry.providers.map(\.id)), Set(ProviderID.allCases))
        XCTAssertEqual(ProviderRegistry.providers.count, ProviderID.allCases.count)
        XCTAssertEqual(ProviderRegistry.available(for: .cinema).map(\.id), [.cinemeta, .tmdb])
        XCTAssertEqual(ProviderRegistry.available(for: .anime).map(\.id), [.tmdb])
        for kind in [HarborContentKind.reading, .live, .custom] {
            XCTAssertTrue(ProviderRegistry.available(for: kind).isEmpty)
        }
        XCTAssertEqual(ProviderRegistry.definition(.aioMetadata)?.integration, .externalAddon)
        XCTAssertEqual(ProviderRegistry.definition(.aniSkip)?.capabilities, [.skipSegments])
        XCTAssertFalse(ProviderRegistry.definition(.fanartTV)?.isIntegrated ?? true)
        XCTAssertFalse(ProviderRegistry.definition(.tmdb)?.capabilities.contains(.watchTracking) ?? true)
    }

    func testPriorityAndFallbackRespectAvailabilityCapabilityAndDisablement() {
        var preferences = ProfileProviderPreferences.defaults(for: .cinema)
        preferences.enabled.insert(.mdblist)
        preferences.selections[.metadata] = .init(primary: .tmdb, fallback: .cinemeta)
        preferences.priority = [.cinemeta, .mdblist, .tmdb]
        XCTAssertEqual(preferences.candidates(for: .metadata, kind: .cinema) { _ in true }, [.tmdb, .cinemeta])
        XCTAssertEqual(preferences.candidates(for: .metadata, kind: .cinema) { $0 != .tmdb }, [.cinemeta])
        XCTAssertEqual(preferences.candidates(for: .search, kind: .cinema) { _ in true }, [.cinemeta])
        XCTAssertEqual(preferences.candidates(for: .metadata, kind: .anime) { _ in true }, [.tmdb])
        preferences.disabled.insert(.tmdb)
        XCTAssertTrue(preferences.candidates(for: .metadata, kind: .anime) { _ in true }.isEmpty)
        XCTAssertEqual(preferences.candidates(for: .metadata, kind: .cinema) { _ in true }, [.cinemeta])
    }

    @MainActor
    func testVersionOneMigratesProviderPreferencesSeparatelyForEachProfile() throws {
        let suite = "ProviderRegistryTests.\(UUID())"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let anime = HarborProfile(id: UUID(), name: "Anime", symbol: "sparkles", palette: 2, contentKind: .anime)
        storage.set(try JSONEncoder().encode([anime]), forKey: "harbor.profiles.records")
        let old: [String: Any] = ["schemaVersion": 1, "profileID": anime.id.uuidString,
                                  "catalogRegion": "JP", "setupState": "pending"]
        let animeKey = ProfileConfigurationStore.storageKey(for: anime.id)
        storage.set(try JSONSerialization.data(withJSONObject: old), forKey: animeKey)
        let profiles = HarborProfiles(storage: storage)
        let migrated = try XCTUnwrap(profiles.configuration(for: anime.id))
        XCTAssertEqual(migrated.schemaVersion, ProfileConfiguration.currentSchemaVersion)
        XCTAssertEqual(migrated.catalogRegion, "JP")
        XCTAssertEqual(migrated.setupState, .pending)
        XCTAssertEqual(migrated.providers.enabled, [.tmdb])

        XCTAssertTrue(profiles.updateConfiguration(for: anime.id) { config in
            config.providers.disabled.insert(.tmdb)
            config.setupState = .skipped
            config.setupVersion = 1
        })
        let reopened = HarborProfiles(storage: storage)
        XCTAssertEqual(reopened.configuration(for: anime.id)?.providers.disabled, [.tmdb])
        XCTAssertEqual(reopened.configuration(for: anime.id)?.setupState, .skipped)
        XCTAssertEqual(reopened.configuration(for: anime.id)?.setupVersion, 1)
        XCTAssertEqual(reopened.configuration(for: HarborProfile.primaryID)?.providers.enabled, [.cinemeta, .tmdb])
        XCTAssertEqual(reopened.configuration(for: HarborProfile.primaryID)?.providers.disabled, [])
    }
}