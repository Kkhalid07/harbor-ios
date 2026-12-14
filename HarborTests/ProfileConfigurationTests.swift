import XCTest
@testable import Harbor

final class ProfileConfigurationTests: XCTestCase {
    @MainActor
    func testMigratesExistingProfilesFromTheirOwnRegionKeys() throws {
        try withStorage { storage in
            let anime = HarborProfile(id: UUID(), name: "Anime", symbol: "sparkles", palette: 2, contentKind: .anime)
            let records = try JSONEncoder().encode([anime])
            storage.set(records, forKey: "harbor.profiles.records")
            storage.set("SA", forKey: "harbor.region")
            let animeLegacyKey = HarborProfiles.scoped("harbor.region", for: anime.id)
            storage.set("JP", forKey: animeLegacyKey)
            let watchState = ["rate": 1.25]
            let playbackKey = HarborProfiles.scoped("harbor.playback.preferences", for: anime.id)
            storage.set(watchState, forKey: playbackKey)

            let profiles = HarborProfiles(storage: storage)
            XCTAssertEqual(profiles.activeID, HarborProfile.primaryID)
            XCTAssertEqual(profiles.activeCatalogRegion, "SA")
            XCTAssertEqual(profiles.configuration(for: profiles.activeID)?.setupState, .existingProfile)
            profiles.select(anime.id)
            XCTAssertEqual(profiles.activeCatalogRegion, "JP")
            XCTAssertEqual(profiles.configuration(for: anime.id)?.profileID, anime.id)
            XCTAssertEqual(profiles.configuration(for: anime.id)?.setupState, .existingProfile)

            XCTAssertEqual(storage.data(forKey: "harbor.profiles.records"), records)
            XCTAssertEqual(storage.string(forKey: "harbor.region"), "SA")
            XCTAssertEqual(storage.string(forKey: animeLegacyKey), "JP")
            XCTAssertEqual(storage.dictionary(forKey: playbackKey)?["rate"] as? Double, 1.25)
        }
    }

    @MainActor
    func testNewProfilesKeepIndependentConfigurationAcrossEditsAndRelaunch() throws {
        try withStorage { storage in
            let profiles = HarborProfiles(storage: storage)
            profiles.setCatalogRegion("CA", for: HarborProfile.primaryID)
            let anime = try XCTUnwrap(profiles.save(name: "Anime", symbol: "sparkles", palette: 2, kind: .anime))
            XCTAssertEqual(profiles.configuration(for: anime.id)?.catalogRegion, "US")
            XCTAssertEqual(profiles.configuration(for: anime.id)?.setupState, .pending)
            XCTAssertEqual(profiles.activeCatalogRegion, "CA")

            profiles.setCatalogRegion("JP", for: anime.id)
            profiles.select(anime.id)
            XCTAssertEqual(profiles.activeCatalogRegion, "JP")
            _ = profiles.save(id: anime.id, name: "Renamed", symbol: anime.symbol, palette: anime.palette, kind: .anime)

            let reopened = HarborProfiles(storage: storage)
            XCTAssertEqual(reopened.activeID, anime.id)
            XCTAssertEqual(reopened.activeCatalogRegion, "JP")
            XCTAssertEqual(reopened.configuration(for: anime.id)?.setupState, .pending)
            reopened.select(HarborProfile.primaryID)
            XCTAssertEqual(reopened.activeCatalogRegion, "CA")
        }
    }

    @MainActor
    func testMigrationDoesNotReplaceNewerEditsWithLegacyValues() throws {
        try withStorage { storage in
            let id = HarborProfile.primaryID
            storage.set("SA", forKey: "harbor.region")
            let profiles = HarborProfiles(storage: storage)
            profiles.setCatalogRegion("FR", for: id)
            XCTAssertEqual(storage.string(forKey: "harbor.region"), "FR")

            storage.set("CA", forKey: "harbor.region")
            let key = ProfileConfigurationStore.storageKey(for: id)
            let configuration = try XCTUnwrap(storage.data(forKey: key))
            for _ in 0..<2 {
                XCTAssertEqual(HarborProfiles(storage: storage).activeCatalogRegion, "FR")
                XCTAssertEqual(storage.data(forKey: key), configuration)
            }
        }
    }

    @MainActor
    func testUnknownSchemaCorruptionAndMismatchedIdentityKeepOriginalRecord() throws {
        try withStorage { storage in
            let profile = HarborProfile(id: UUID(), name: "Anime", symbol: "sparkles", palette: 2, contentKind: .anime)
            let store = ProfileConfigurationStore(storage: storage)
            let legacy = HarborProfiles.scoped("harbor.region", for: profile.id)
            storage.set("JP", forKey: legacy)
            let key = ProfileConfigurationStore.storageKey(for: profile.id)
            let matching = ProfileConfiguration(profileID: profile.id, catalogRegion: "FR", setupState: .pending)
            let encoded = try JSONEncoder().encode(matching)
            var future = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            future["schemaVersion"] = ProfileConfiguration.currentSchemaVersion + 1
            let futureData = try JSONSerialization.data(withJSONObject: future)
            let foreignData = try JSONEncoder().encode(
                ProfileConfiguration(profileID: UUID(), catalogRegion: "FR", setupState: .pending)
            )

            for unreadable in [Data("unreadable".utf8), futureData, foreignData] {
                storage.set(unreadable, forKey: key)
                storage.set("JP", forKey: legacy)
                XCTAssertNil(store.configuration(for: profile))
                XCTAssertEqual(store.catalogRegion(for: profile), "JP")
                store.setCatalogRegion("CA", for: profile)
                XCTAssertEqual(store.catalogRegion(for: profile), "CA")
                XCTAssertEqual(storage.data(forKey: key), unreadable)
            }
        }
    }

    @MainActor
    func testOutOfScopeProfilesKeepTheirLegacySettingsOnly() throws {
        try withStorage { storage in
            let profiles = HarborProfiles(storage: storage)
            for kind in [HarborContentKind.reading, .live, .custom] {
                let profile = try XCTUnwrap(profiles.save(name: kind.rawValue, symbol: "book", palette: 0,
                                                           kind: kind, customKinds: [.cinema, .anime]))
                profiles.select(profile.id)
                profiles.setCatalogRegion("GB", for: profile.id)
                XCTAssertEqual(profiles.activeCatalogRegion, "GB")
                XCTAssertNil(profiles.configuration(for: profile.id))
                XCTAssertNil(storage.object(forKey: ProfileConfigurationStore.storageKey(for: profile.id)))
                XCTAssertEqual(storage.string(forKey: HarborProfiles.scoped("harbor.region", for: profile.id)), "GB")
            }
        }
    }

    @MainActor
    func testColdStartUsesPrimaryPlaceholderWithoutDiscardingProfileData() throws {
        try withStorage { storage in
            let previousSession = HarborProfiles(storage: storage)
            let anime = try XCTUnwrap(previousSession.save(name: "Anime", symbol: "sparkles", palette: 2, kind: .anime))
            previousSession.setCatalogRegion("JP", for: anime.id)
            previousSession.select(anime.id)
            let scopedProgress = HarborProfiles.scoped("test.watch.progress", for: anime.id)
            storage.set(42, forKey: scopedProgress)
            XCTAssertEqual(HarborProfiles.storedID(in: storage), anime.id)

            let coldStart = HarborProfiles(storage: storage, restoreSelection: false)
            XCTAssertEqual(coldStart.activeID, HarborProfile.primaryID)
            XCTAssertEqual(HarborProfiles.storedID(in: storage), HarborProfile.primaryID)
            XCTAssertEqual(coldStart.profiles, previousSession.profiles)
            XCTAssertEqual(coldStart.configuration(for: anime.id)?.catalogRegion, "JP")
            XCTAssertEqual(storage.integer(forKey: scopedProgress), 42)
            coldStart.select(anime.id)
            XCTAssertEqual(coldStart.activeCatalogRegion, "JP")
        }
    }

    @MainActor
    func testProfileCapAppliesAtSaveAndReleasesCapacityAfterDeletion() throws {
        try withStorage { storage in
            let store = HarborProfiles(storage: storage)
            var added: [HarborProfile] = []
            for index in 1..<HarborProfiles.maximumProfiles {
                added.append(try XCTUnwrap(store.save(name: "Profile \(index)", symbol: "person.fill", palette: 0)))
            }
            XCTAssertEqual(store.profiles.count, 6)
            XCTAssertFalse(store.canCreateProfile)
            XCTAssertNil(store.save(name: "Overflow", symbol: "person.fill", palette: 0))
            XCTAssertFalse(store.remove(HarborProfile.primaryID))

            let last = try XCTUnwrap(added.last)
            XCTAssertNotNil(store.save(id: last.id, name: "Renamed", symbol: last.symbol, palette: last.palette))
            XCTAssertTrue(store.remove(last.id))
            XCTAssertTrue(store.canCreateProfile)
            XCTAssertNotNil(store.save(name: "Replacement", symbol: "person.fill", palette: 0))
            XCTAssertEqual(HarborProfiles(storage: storage).profiles.count, 6)
        }
    }

    @MainActor
    func testAsynchronousCreationReservationsShareTheSameCapacity() throws {
        try withStorage { storage in
            let store = HarborProfiles(storage: storage)
            for index in 1..<(HarborProfiles.maximumProfiles - 1) {
                XCTAssertNotNil(store.save(name: "Existing \(index)", symbol: "person.fill", palette: 0))
            }
            let reserved = UUID()
            XCTAssertTrue(store.reserveCreation(for: reserved))
            XCTAssertFalse(store.reserveCreation(for: reserved))
            XCTAssertFalse(store.reserveCreation(for: UUID()))
            XCTAssertNil(store.save(name: "Unreserved", symbol: "person.fill", palette: 0))
            store.cancelCreation(for: reserved)
            XCTAssertTrue(store.canCreateProfile)
            XCTAssertTrue(store.reserveCreation(for: reserved))
            XCTAssertNotNil(store.save(id: reserved, name: "Reserved", symbol: "person.fill", palette: 0))
            XCTAssertEqual(store.profiles.count, 6)
        }
    }

    @MainActor
    func testLegacyProfilesOverCapArePreservedInTheirOriginalOrder() throws {
        try withStorage { storage in
            let primary = HarborProfile(id: HarborProfile.primaryID, name: "", symbol: "person.fill", palette: 0)
            let legacy = [primary] + (1...7).map {
                HarborProfile(id: UUID(), name: "Legacy \($0)", symbol: "person.fill", palette: 0)
            }
            let savedRecords = try JSONEncoder().encode(legacy)
            storage.set(savedRecords, forKey: "harbor.profiles.records")

            let store = HarborProfiles(storage: storage)
            XCTAssertEqual(store.profiles, legacy)
            XCTAssertEqual(storage.data(forKey: "harbor.profiles.records"), savedRecords)
            XCTAssertNil(store.save(name: "Overflow", symbol: "person.fill", palette: 0))
            store.select(legacy[2].id)
            XCTAssertEqual(store.profiles, legacy)
            XCTAssertTrue(store.remove(legacy[7].id))
            XCTAssertFalse(store.canCreateProfile)
            XCTAssertTrue(store.remove(legacy[6].id))
            XCTAssertFalse(store.canCreateProfile)
            XCTAssertTrue(store.remove(legacy[5].id))
            XCTAssertTrue(store.canCreateProfile)
        }
    }

    @MainActor
    func testRemovingProfileClearsOnlyItsConfigurationAndLocalData() throws {
        try withStorage { storage in
            let profiles = HarborProfiles(storage: storage)
            let removed = try XCTUnwrap(profiles.save(name: "To remove", symbol: "person", palette: 0))
            let retained = try XCTUnwrap(profiles.save(name: "Keep", symbol: "person", palette: 0))
            let library = HarborProfiles.scoped("harbor.local-library.v1.account", for: removed.id)
            let otherLibrary = HarborProfiles.scoped("harbor.local-library.v1.account", for: retained.id)
            storage.set(1, forKey: library)
            storage.set(true, forKey: library + ".imported")
            storage.set(2, forKey: otherLibrary)
            XCTAssertTrue(profiles.remove(removed.id))
            XCTAssertFalse(profiles.remove(removed.id))
            XCTAssertNil(storage.object(forKey: library))
            XCTAssertNil(storage.object(forKey: library + ".imported"))
            XCTAssertNil(profiles.retainedConfiguration(for: removed.id))
            XCTAssertEqual(storage.integer(forKey: otherLibrary), 2)
            XCTAssertNotNil(profiles.retainedConfiguration(for: retained.id))
            XCTAssertFalse(profiles.remove(HarborProfile.primaryID))
        }
    }

    @MainActor
    private func withStorage(_ test: (UserDefaults) throws -> Void) throws {
        let name = "HarborProfileConfigurationTests.\(UUID())"
        let storage = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { storage.removePersistentDomain(forName: name) }
        try test(storage)
    }
}