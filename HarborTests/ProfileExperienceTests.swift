import Foundation
import Combine
import XCTest
@testable import Harbor

final class ProfileExperienceTests: XCTestCase {
    @MainActor
    func testContentLanguageIsIndependentAndRestoredForEachProfile() throws {
        try withProfiles { profiles, defaults, keys in
            let anime = try XCTUnwrap(profiles.save(name: "Anime", symbol: "sparkles", palette: 1, kind: .anime))
            let primary = profiles.activeID
            let model = ProfileExperienceModel(profile: anime, profiles: profiles, storage: keys.adapter)
            model.setContentLanguage(.arabic)
            model.setRegion("JP")
            XCTAssertNil(profiles.configuration(for: primary)?.contentLanguage)
            profiles.select(anime.id)
            XCTAssertEqual(profiles.activeContentLanguage, "ar-SA")
            let reopened = HarborProfiles(storage: defaults)
            XCTAssertEqual(reopened.configuration(for: anime.id)?.contentLanguage?.rawValue, "ar")
            XCTAssertEqual(reopened.activeContentLanguage, "ar-SA")
            XCTAssertEqual(reopened.activeCatalogRegion, "JP")
            reopened.select(primary)
            XCTAssertEqual(reopened.activeContentLanguage, HarborLanguage.stored().tmdbLanguage)
            XCTAssertEqual(ProviderRegistry.available(for: .cinema).map(\.id), [.cinemeta, .tmdb])
            XCTAssertEqual(ProviderRegistry.available(for: .anime).map(\.id), [.tmdb])
        }
    }

    @MainActor
    func testLegacyProfileKeepsProvidersAndRegionAfterObsoleteFieldsAreRemoved() throws {
        try withProfiles { profiles, defaults, _ in
            let id = profiles.activeID
            let key = ProfileConfigurationStore.storageKey(for: id)
            var previous = try XCTUnwrap(profiles.configuration(for: id))
            previous.catalogRegion = "JP"
            previous.providers.disabled.insert(.tmdb)
            let data = try JSONEncoder().encode(previous)
            var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            legacy["setupState"] = "completed"
            legacy["setupVersion"] = 1
            legacy["welcomeNotice"] = "pending"
            defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: key)
            let reopened = HarborProfiles(storage: defaults)
            XCTAssertEqual(reopened.configuration(for: id), previous)
            let saved = try XCTUnwrap(defaults.data(forKey: key))
            let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
            XCTAssertNil(fields["setupState"])
            XCTAssertNil(fields["setupVersion"])
            XCTAssertNil(fields["welcomeNotice"])
        }
    }

    @MainActor
    func testUnsavedCredentialDoesNotSurviveRelaunch() throws {
        try withProfiles { profiles, defaults, keys in
            let profile = profiles.active
            let model = ProfileExperienceModel(profile: profile, profiles: profiles, storage: keys.adapter)
            model.edit(.new("unit-only-unsaved"), for: .tmdb)
            XCTAssertFalse(model.save())
            XCTAssertTrue(keys.values.isEmpty)
            let reopened = HarborProfiles(storage: defaults)
            let restored = ProfileExperienceModel(profile: profile, profiles: reopened, storage: keys.adapter)
            XCTAssertTrue(restored.edits.isEmpty)
        }
    }

    @MainActor
    func testCommitSavedReferenceAndConfirmExactAffectedProfilesBeforeDeleting() throws {
        try withProfiles { profiles, _, keys in
            let credentials = ProfileProviderCredentials(profiles: profiles, storage: keys.adapter)
            let other = try XCTUnwrap(profiles.save(name: "Anime", symbol: "sparkles", palette: 1, kind: .anime))
            let main = profiles.activeID
            let reference = try XCTUnwrap(credentials.replace("unit-only-shared", for: .tmdb, in: main))
            let model = ProfileExperienceModel(profile: other, profiles: profiles, storage: keys.adapter)
            model.refreshSaved()
            XCTAssertEqual(model.saved[.tmdb]?.map(\.id), [reference])
            model.edit(.saved(reference), for: .tmdb)
            XCTAssertNil(profiles.configuration(for: other.id)?.providers.credentialReferences[.tmdb])
            XCTAssertTrue(model.save())
            XCTAssertEqual(Set(credentials.linkedProfiles(for: reference).map(\.id)), [main, other.id])
            XCTAssertThrowsError(try credentials.delete(reference, confirming: [other.id]))
            XCTAssertEqual(try credentials.storedSecret(for: reference), "unit-only-shared")
            try credentials.delete(reference, confirming: [main, other.id])
            XCTAssertNil(try credentials.credential(for: .tmdb, in: main))
            XCTAssertNil(try credentials.credential(for: .tmdb, in: other.id))
        }
    }

    @MainActor
    func testChangingProfilesDiscardsLateVerification() async throws {
        let suite = "ProfileExperienceTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profiles = HarborProfiles(storage: defaults)
        let local = MemoryKeychain()
        let main = profiles.active
        let other = try XCTUnwrap(profiles.save(name: "Anime", symbol: "sparkles", palette: 1, kind: .anime))
        let verifier = GatedExperienceValidator()
        let model = ProfileExperienceModel(profile: main, profiles: profiles, tester: ProviderConnectionTester(tmdb: verifier),
                                           storage: local.adapter)
        model.edit(.new("unit-only-secret"), for: .tmdb)
        model.verify(.tmdb)
        await verifier.waitForStart()
        profiles.select(other.id)
        profiles.select(main.id)
        model.cancelVerification()
        await verifier.finish()
        XCTAssertNotEqual(model.status(for: .tmdb), .connected)
        XCTAssertFalse(model.canContinue)
        XCTAssertFalse(model.save())
        XCTAssertTrue(local.values.isEmpty)
    }

    @MainActor
    func testRejectedVerificationCannotSaveNewCredential() async throws {
        let suite = "ProfileExperienceTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profiles = HarborProfiles(storage: defaults)
        let local = MemoryKeychain()
        let target = try XCTUnwrap(profiles.save(name: "Anime", symbol: "sparkles", palette: 1, kind: .anime))
        let model = ProfileExperienceModel(profile: target, profiles: profiles,
            tester: ProviderConnectionTester(tmdb: RejectedExperienceValidator()), storage: local.adapter)
        model.edit(.new("unit-only-invalid"), for: .tmdb)
        let verificationFinished = XCTestExpectation(description: "TMDB verification finishes")
        let observation = model.$statuses
            .compactMap { $0[.tmdb] }
            .first { $0 != .checking }
            .sink { _ in verificationFinished.fulfill() }
        defer { observation.cancel() }

        model.verify(.tmdb)
        let result = await XCTWaiter.fulfillment(of: [verificationFinished], timeout: 5)
        XCTAssertEqual(result, .completed)
        XCTAssertEqual(model.status(for: .tmdb), .failed(.invalidCredential))
        XCTAssertFalse(model.save())
        XCTAssertTrue(local.values.isEmpty)
    }

    @MainActor
    private func withProfiles(_ test: (HarborProfiles, UserDefaults, MemoryKeychain) throws -> Void) throws {
        let suite = "ProfileExperienceTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try test(HarborProfiles(storage: defaults), defaults, MemoryKeychain())
    }
}

private actor GatedExperienceValidator: TMDBKeyValidating {
    private var waiting: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?

    func validate(apiKey: String) async throws {
        await withCheckedContinuation { continuation in
            waiting = continuation
            started?.resume()
            started = nil
        }
    }

    func waitForStart() async {
        if waiting != nil { return }
        await withCheckedContinuation { started = $0 }
    }

    func finish() {
        waiting?.resume()
        waiting = nil
    }
}

private final class RejectedExperienceValidator: TMDBKeyValidating {
    func validate(apiKey: String) async throws { throw TMDBClientError.invalidKey }
}
