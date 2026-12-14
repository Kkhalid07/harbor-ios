import Combine
import XCTest
@testable import Harbor

final class ProfileExperienceTests: XCTestCase {
    @MainActor
    func testWelcomeNoticeIsIndependentOfManualSetupAndOnlyForNewSupportedProfiles() throws {
        try withProfiles { profiles, defaults, _ in
            XCTAssertNil(profiles.takeWelcomeNotice(for: HarborProfile.primaryID))
            for kind in HarborContentKind.allCases {
                let profile = try XCTUnwrap(profiles.save(name: kind.rawValue, symbol: "person", palette: 0, kind: kind))
                XCTAssertNil(profiles.takeWelcomeNotice(for: profile.id))
                profiles.select(profile.id)
                if kind == .cinema || kind == .anime {
                    XCTAssertEqual(profiles.takeWelcomeNotice(for: profile.id), kind)
                    XCTAssertEqual(profiles.configuration(for: profile.id)?.welcomeNotice, .shown)
                    XCTAssertEqual(profiles.configuration(for: profile.id)?.setupState, .pending)
                    XCTAssertNil(profiles.takeWelcomeNotice(for: profile.id))
                    XCTAssertNil(HarborProfiles(storage: defaults).takeWelcomeNotice(for: profile.id))
                } else {
                    XCTAssertNil(profiles.takeWelcomeNotice(for: profile.id))
                }
            }
        }
        XCTAssertEqual(ProviderRegistry.available(for: .cinema).map(\.id), [.cinemeta, .tmdb])
        XCTAssertEqual(ProviderRegistry.available(for: .anime).map(\.id), [.tmdb])
    }

    @MainActor
    func testPreexistingPendingSetupDoesNotOptIntoWelcomeNotice() throws {
        try withProfiles { profiles, defaults, _ in
            let existing = HarborProfile(id: UUID(), name: "Existing", symbol: "person", palette: 0, contentKind: .anime)
            defaults.set(try JSONEncoder().encode(profiles.profiles + [existing]), forKey: "harbor.profiles.records")
            let oldConfiguration = ProfileConfiguration(profileID: existing.id, catalogRegion: "US", setupState: .pending)
            defaults.set(try JSONEncoder().encode(oldConfiguration), forKey: ProfileConfigurationStore.storageKey(for: existing.id))
            let reopened = HarborProfiles(storage: defaults)
            reopened.select(existing.id)
            XCTAssertNil(reopened.takeWelcomeNotice(for: existing.id))
            XCTAssertEqual(reopened.configuration(for: existing.id)?.setupState, .pending)
        }
    }

    @MainActor
    func testDraftDoesNotWriteSecretsOrRegionAndCanResumeAfterRelaunch() throws {
        try withProfiles { profiles, defaults, keychain in
            let anime = try XCTUnwrap(profiles.save(name: "Anime", symbol: "sparkles", palette: 1, kind: .anime))
            let model = ProfileExperienceModel(profile: anime, profiles: profiles, storage: keychain.adapter)
            XCTAssertEqual(model.configuration?.setupState, .pending)
            model.recordSetup(.incomplete)
            model.setRegion("JP", immediate: false)
            model.edit(.new("unit-only-unsaved"), for: .tmdb)
            XCTAssertFalse(model.save(completeSetup: true))
            model.cancelVerification()
            XCTAssertTrue(keychain.values.isEmpty)
            XCTAssertEqual(profiles.configuration(for: anime.id)?.catalogRegion, "US")

            let reopened = HarborProfiles(storage: defaults)
            let resumed = ProfileExperienceModel(profile: anime, profiles: reopened, storage: keychain.adapter)
            XCTAssertEqual(resumed.configuration?.setupState, .incomplete)
            XCTAssertTrue(resumed.edits.isEmpty)
            resumed.recordSetup(.skipped)
            XCTAssertEqual(reopened.configuration(for: anime.id)?.setupState, .skipped)
            resumed.setRegion("JP", immediate: false)
            XCTAssertTrue(resumed.save(completeSetup: true))
            resumed.recordSetup(.incomplete)
            let final = HarborProfiles(storage: defaults).configuration(for: anime.id)
            XCTAssertEqual(final?.catalogRegion, "JP")
            XCTAssertEqual(final?.setupState, .completed)
            XCTAssertEqual(final?.setupVersion, ProfileConfiguration.currentSetupVersion)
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
            XCTAssertTrue(model.save(completeSetup: true))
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
        XCTAssertFalse(model.save(completeSetup: true))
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
        XCTAssertFalse(model.save(completeSetup: false))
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
