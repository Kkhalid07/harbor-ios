import UIKit
import XCTest
@testable import Harbor

final class ProfilesAndPlaybackTests: XCTestCase {
    func testAnimeClassificationRequiresExplicitMetadata() {
        func item(_ type: String, _ genres: [String]) -> Meta {
            Meta(id: "sample", type: type, name: "Sample", poster: nil, background: nil, logo: nil,
                 description: nil, releaseInfo: nil, imdbRating: nil, genres: genres, runtime: nil,
                 country: nil, network: nil, videos: nil)
        }
        XCTAssertFalse(HomeView.isAnime(item("movie", ["Animation"])))
        XCTAssertTrue(HomeView.isAnime(item("series", [" Anime "])))
        XCTAssertTrue(HomeView.isAnime(item("anime", [])))
    }

    func testProfileAvatarRequiresHTTPSWithoutCredentials() throws {
        XCTAssertNil(HarborProfile.avatarURL(from: "http://example.org/a.png"))
        XCTAssertNil(HarborProfile.avatarURL(from: "https://secret@example.org/a.png"))
        XCTAssertNil(HarborProfile.avatarURL(from: "file:///a.png"))
        let url = try XCTUnwrap(HarborProfile.avatarURL(from: "https://example.org/a.png"))
        var profile = HarborProfile(id: UUID(), name: "One", symbol: "person", palette: 0)
        profile.avatarLink = url.absoluteString
        XCTAssertEqual(try JSONDecoder().decode(HarborProfile.self, from: JSONEncoder().encode(profile)).avatarLink,
                       url.absoluteString)
        XCTAssertNil(HarborProfile(id: UUID(), name: "Two", symbol: "person", palette: 0).avatarLink)
    }
    func testLegacyProfileDecodesWithoutContentSettings() throws {
        let original = HarborProfile(id: HarborProfile.primaryID, name: "Old", symbol: "person.fill", palette: 0)
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(HarborProfile.self, from: encoded)
        XCTAssertEqual(decoded.enabledKinds, [.cinema])
        XCTAssertEqual(decoded.id, original.id)
    }

    func testCustomProfileAndLiveTargetsPreserveSemantics() throws {
        let profile = HarborProfile(id: UUID(), name: "Mixed", symbol: "book", palette: 0,
                                    contentKind: .custom, customKinds: [.reading, .live])
        let decoded = try JSONDecoder().decode(HarborProfile.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(decoded.enabledKinds, [.reading, .live])
        let channel = StreamTarget(metaId: "channel", type: "channel", title: "Channel",
                                   videoId: nil, base: nil, metaName: "Channel", poster: nil, background: nil)
        XCTAssertTrue(channel.isLive)
    }
    @MainActor
    func testExistingKeysStayWithPrimaryProfileAndNewProfileRestores() throws {
        let name = "HarborProfileTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set([ "rate": 1.75 ], forKey: "harbor.playback.preferences")
        let store = HarborProfiles(storage: defaults)
        XCTAssertEqual(store.activeID, HarborProfile.primaryID)
        XCTAssertEqual(HarborProfiles.scoped("authKey", for: store.activeID), "authKey")
        XCTAssertEqual(PlayerPreferences.load(from: defaults).rate, 1.75)
        let second = try XCTUnwrap(store.save(name: "  Guest  ", symbol: "star.fill", palette: 2))
        store.select(second.id)
        XCTAssertEqual(store.active.name, "Guest")
        XCTAssertNotEqual(HarborProfiles.scoped("authKey", for: second.id), "authKey")
        XCTAssertEqual(PlayerPreferences.load(from: defaults).rate, 1.0)
        var guestPreferences = PlayerPreferences.defaults
        guestPreferences.rate = 0.75
        guestPreferences.save(to: defaults)
        XCTAssertEqual(HarborProfiles(storage: defaults).activeID, second.id)
        store.select(HarborProfile.primaryID)
        XCTAssertEqual(PlayerPreferences.load(from: defaults).rate, 1.75)
        store.select(second.id)
        XCTAssertEqual(PlayerPreferences.load(from: defaults).rate, 0.75)
        XCTAssertFalse(store.remove(second.id))
        store.select(HarborProfile.primaryID)
        XCTAssertTrue(store.remove(second.id))
        XCTAssertFalse(store.remove(HarborProfile.primaryID))
    }

    @MainActor
    func testOrientationPolicyLocksOnlyIPhoneAndOnlyVideoUsesLandscape() {
        XCTAssertEqual(HarborOrientation.mask(isPhone: true, showingVideo: false), .portrait)
        XCTAssertEqual(HarborOrientation.mask(isPhone: true, showingVideo: true), .landscape)
        XCTAssertEqual(HarborOrientation.mask(isPhone: false, showingVideo: false), .all)
        XCTAssertEqual(HarborOrientation.mask(isPhone: false, showingVideo: true), .all)
    }

    func testLaunchBundleDoesNotIncludeTheRetiredAudioCue() {
        XCTAssertNil(Bundle.main.url(forResource: "HarborLaunchCue", withExtension: "wav"))
    }

    func testArabicTypographySelectsThmanyahWeightsAndRejectsOtherFamilies() throws {
        XCTAssertNil(HarborTypography.arabicFonts(for: .english))
        XCTAssertNil(HarborTypography.resolveThmanyahFaces(["OtherFont-Regular"]))
        let fonts = try XCTUnwrap(HarborTypography.resolveThmanyahFaces(
            ["ThmanyahSans-Regular", "ThmanyahSans-Medium", "ThmanyahSans-Bold"]
        ))
        XCTAssertEqual(fonts.name(for: .body), "ThmanyahSans-Regular")
        XCTAssertEqual(fonts.name(for: .control), "ThmanyahSans-Medium")
        XCTAssertEqual(fonts.name(for: .page), "ThmanyahSans-Bold")
        let regular = try XCTUnwrap(HarborTypography.resolveThmanyahFaces(["ThmanyahSans-Regular"]))
        XCTAssertEqual(regular.name(for: .page), "ThmanyahSans-Regular")
    }

    func testEnrichedArtworkUpdatesAtTheSameCloudTimestamp() throws {
        let poster = try XCTUnwrap(URL(string: "https://example.test/poster.jpg"))
        let backdrop = try XCTUnwrap(URL(string: "https://example.test/backdrop.jpg"))
        let original = LibraryItem(id: "tt123", type: "movie", name: "Sample", poster: nil, background: "",
                                   posterShape: nil, removed: false, temp: false, ctime: nil,
                                   mtime: "2026-01-01", state: nil, behaviorHints: nil)
        var enriched = original
        enriched.poster = poster.absoluteString
        XCTAssertNotEqual(original, enriched)
        XCTAssertEqual(enriched.artworkURLs, [poster])
        enriched.background = backdrop.absoluteString
        XCTAssertEqual(enriched.artworkURLs, [backdrop, poster])
    }

    func testAddonQueriesRemainAfterTheResourcePath() throws {
        let manifest = "https://example.test/config%2Fpath/manifest.json?token=a%2Fb%3D&mode=one%26two"
        let result = try AddonClient.streamURL(base: manifest, type: "series", id: "tt123:1:2")
        XCTAssertEqual(result.absoluteString,
                       "https://example.test/config%2Fpath/stream/series/tt123:1:2.json?token=a%2Fb%3D&mode=one%26two")
        XCTAssertEqual(try AddonClient.manifestURL(for: manifest).absoluteString, manifest)
    }

    func testSignedURLAndAllowedUserAgentSurviveDecoding() throws {
        let response = try decode("{\"streams\":[{\"url\":\"https://example.test/a%20b.m3u8?sig=a%2Fb%3D&next=x%26y\",\"behaviorHints\":{\"notWebReady\":true,\"proxyHeaders\":{\"request\":{\"user-agent\":\"Stremio/4.1\"}}}}]}")
        let stream = try XCTUnwrap(response.streams.first)
        let request = try StreamPlaybackRequest.resolve(stream).get()
        XCTAssertEqual(request.url.absoluteString, "https://example.test/a%20b.m3u8?sig=a%2Fb%3D&next=x%26y")
        XCTAssertEqual(request.userAgent, "Stremio/4.1")
        XCTAssertEqual(request.vlcOptions, [":http-user-agent=Stremio/4.1"])
        XCTAssertTrue(try XCTUnwrap(StreamScorer.score(raw: stream, id: 1)).playable)
    }

    func testRejectsCredentialsExternalSourcesAndUnsafeHeaders() throws {
        let response = try decode("{\"streams\":[{\"url\":\"https://example.test/video\",\"behaviorHints\":{\"notWebReady\":true,\"proxyHeaders\":{\"request\":{\"Authorization\":\"Bearer private\"}}}},{\"url\":\"http://name:secret@example.test/video\"},{\"ytId\":\"abc\"},{\"url\":\"https://example.test/a%ZZ\"},{\"url\":\"https://example.test/v\",\"behaviorHints\":{\"proxyHeaders\":{\"request\":{\"Referer\":\"https://origin.test/private\"}}}}]}")
        XCTAssertEqual(response.streams.map(StreamPlaybackRequest.resolve), [
            .failure(.unsupportedHeaders), .failure(.invalidURL), .failure(.unsupportedSource),
            .failure(.invalidURL), .failure(.unsupportedHeaders)
        ])
    }

    func testPlaybackWatchdogDistinguishesStartupFromStalledPlayback() {
        var watchdog = PlaybackWatchdog(now: 0)
        XCTAssertNil(watchdog.failure(at: 23.9, buffering: true))
        XCTAssertEqual(watchdog.failure(at: 24, buffering: true), .startupTimeout)
        watchdog.progressed(at: 25)
        XCTAssertNil(watchdog.failure(at: 56, buffering: false))
        XCTAssertEqual(watchdog.failure(at: 56, buffering: true), .stalled)
        watchdog.paused(at: 56)
        XCTAssertNil(watchdog.failure(at: 57, buffering: true))
        XCTAssertFalse(PlaybackFailure.unavailable.canRetryAutomatically)
    }

    private func decode(_ json: String) throws -> StreamResponse {
        try JSONDecoder().decode(StreamResponse.self, from: Data(json.utf8))
    }
}
