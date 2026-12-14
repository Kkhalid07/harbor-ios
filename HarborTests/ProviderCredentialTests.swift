import XCTest
@testable import Harbor

final class ProviderCredentialTests: XCTestCase {
    @MainActor
    func testSharedAndDifferentCredentialsStayIsolatedWhenDeletingAProfile() throws {
        try withProfiles { profiles, _, storage in
            let credentials = ProfileProviderCredentials(profiles: profiles, storage: storage.adapter)
            let first = try XCTUnwrap(profiles.save(name: "Cinema", symbol: "film", palette: 1))
            let second = try XCTUnwrap(profiles.save(name: "Anime", symbol: "sparkles", palette: 2, kind: .anime))
            let shared = try XCTUnwrap(credentials.replace("unit-only-one", for: .tmdb, in: first.id))
            try credentials.attach(shared, to: second.id)
            XCTAssertEqual(try credentials.replace("unit-only-one", for: .tmdb, in: second.id), shared)
            XCTAssertEqual(storage.values.count, 1)
            let stored = try XCTUnwrap(storage.values.values.first)
            XCTAssertEqual(try JSONDecoder().decode([UUID: String].self, from: stored).count, 1)
            XCTAssertThrowsError(try credentials.removeUnreferenced(shared))

            let newKey = try XCTUnwrap(credentials.replace("unit-only-two", for: .tmdb, in: first.id))
            XCTAssertNotEqual(newKey, shared)
            XCTAssertEqual(try credentials.credential(for: .tmdb, in: first.id), "unit-only-two")
            XCTAssertEqual(try credentials.credential(for: .tmdb, in: second.id), "unit-only-one")
            let configuration = try XCTUnwrap(profiles.configuration(for: first.id))
            let serialized = try JSONEncoder().encode(configuration)
            XCTAssertFalse(String(decoding: serialized, as: UTF8.self).contains("unit-only-"))

            try credentials.attach(shared, to: first.id)
            XCTAssertTrue(profiles.remove(first.id))
            XCTAssertEqual(try credentials.credential(for: .tmdb, in: second.id), "unit-only-one")
            XCTAssertThrowsError(try credentials.removeUnreferenced(shared))
            XCTAssertEqual(try credentials.detach(.tmdb, from: second.id), shared)
            try credentials.removeUnreferenced(shared)
            XCTAssertNil(try credentials.credential(for: .tmdb, in: second.id))
        }
    }

    @MainActor
    func testFailedLegacyMigrationKeepsOldKeyThenCanRetry() throws {
        try withProfiles { profiles, _, storage in
            let credentials = ProfileProviderCredentials(profiles: profiles, storage: storage.adapter)
            let profileID = HarborProfile.primaryID
            storage.values["tmdb-api-key"] = Data("unit-only-old".utf8)
            storage.canWrite = false
            XCTAssertEqual(try credentials.credential(for: .tmdb, in: profileID), "unit-only-old")
            XCTAssertNil(profiles.configuration(for: profileID)?.providers.credentialReferences[.tmdb])
            XCTAssertNotNil(storage.values["tmdb-api-key"])

            storage.canWrite = true
            XCTAssertEqual(try credentials.credential(for: .tmdb, in: profileID), "unit-only-old")
            XCTAssertNotNil(profiles.configuration(for: profileID)?.providers.credentialReferences[.tmdb])
            XCTAssertNotNil(storage.values["tmdb-api-key"])
            XCTAssertEqual(try credentials.credential(for: .tmdb, in: profileID), "unit-only-old")
            XCTAssertNil(storage.values["tmdb-api-key"])
        }
    }

    @MainActor
    func testReadingAndLiveProfilesUseLegacyStorage() throws {
        try withProfiles { profiles, _, storage in
            let credentials = ProfileProviderCredentials(profiles: profiles, storage: storage.adapter)
            for kind in [HarborContentKind.reading, .live, .custom] {
                let profile = try XCTUnwrap(profiles.save(name: kind.rawValue, symbol: "book", palette: 0, kind: kind))
                XCTAssertNil(try credentials.replace("unit-only-legacy", for: .tmdb, in: profile.id))
                XCTAssertEqual(try credentials.credential(for: .tmdb, in: profile.id), "unit-only-legacy")
                XCTAssertNil(profiles.configuration(for: profile.id))
                XCTAssertNotNil(storage.values[HarborProfiles.scoped("tmdb-api-key", for: profile.id)])
            }
        }
    }

    @MainActor
    func testChangingKindPreservesAccessToPreviouslySavedCredential() throws {
        try withProfiles { profiles, _, storage in
            let credentials = ProfileProviderCredentials(profiles: profiles, storage: storage.adapter)
            let profile = try XCTUnwrap(profiles.save(name: "Library", symbol: "film", palette: 1))
            _ = try credentials.replace("unit-only-retained", for: .tmdb, in: profile.id)
            _ = profiles.save(id: profile.id, name: profile.name, symbol: profile.symbol, palette: 1, kind: .reading)
            XCTAssertNil(profiles.configuration(for: profile.id))
            XCTAssertEqual(try credentials.credential(for: .tmdb, in: profile.id), "unit-only-retained")
            XCTAssertNotNil(try credentials.detach(.tmdb, from: profile.id))
            XCTAssertNil(try credentials.credential(for: .tmdb, in: profile.id))
        }
    }

    @MainActor
    private func withProfiles(
        _ test: (HarborProfiles, UserDefaults, MemoryKeychain) throws -> Void
    ) throws {
        let suite = "ProviderCredentialTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try test(HarborProfiles(storage: defaults), defaults, MemoryKeychain())
    }
}

@MainActor
final class MemoryKeychain {
    var values: [String: Data] = [:]
    var canWrite = true

    var adapter: ProviderCredentialVault.Storage {
        .init(read: { self.values[$0] }, write: { account, data in
            guard self.canWrite else { return false }
            self.values[account] = data
            return true
        }, remove: { account in
            self.values.removeValue(forKey: account)
            return true
        })
    }
}