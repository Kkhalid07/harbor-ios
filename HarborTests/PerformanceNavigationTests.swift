import XCTest
@testable import Harbor

final class PerformanceNavigationTests: XCTestCase {
    // MARK: - Tab retention

    func testTabRetentionKeepsSelectedHomeAndMostRecentTab() {
        let retained = HarborTabRetention.retained(
            opened: ["home", "discover", "movies", "series"],
            selected: "series",
            recency: ["home", "discover", "movies", "series"]
        )
        XCTAssertEqual(retained, ["home", "movies", "series"])
    }

    func testTabRetentionNeverDropsSelectedOrHome() {
        let retained = HarborTabRetention.retained(
            opened: ["home", "discover", "movies", "series"],
            selected: "discover",
            recency: ["home", "discover", "movies", "series"],
            limit: 2
        )
        XCTAssertEqual(retained, ["home", "discover"])
        XCTAssertTrue(retained.contains("discover"))
        XCTAssertTrue(retained.contains("home"))
    }

    func testTabRetentionLeavesSmallWorkingSetsAlone() {
        let opened: Set<String> = ["home", "library", "settings"]
        XCTAssertEqual(
            HarborTabRetention.retained(opened: opened, selected: "settings", recency: ["home", "library", "settings"]),
            opened
        )
    }

    // MARK: - Network accounting

    func testNetworkActivityRecordsOneOutcomePerRequest() async {
        let activity = HarborNetworkActivity()
        _ = try? await activity.perform { () -> Int in 1 }
        _ = try? await activity.perform { () -> Int in throw URLError(.cancelled) }
        _ = try? await activity.perform { () -> Int in throw URLError(.timedOut) }

        let snapshot = activity.snapshot
        XCTAssertEqual(snapshot.active, 0)
        XCTAssertEqual(snapshot.completed, 1)
        XCTAssertEqual(snapshot.cancelled, 1)
        XCTAssertEqual(snapshot.failed, 1)
    }

    func testNetworkActivityResetKeepsActiveRequests() async {
        let activity = HarborNetworkActivity()
        let gate = AsyncGate()
        let request = Task {
            try await activity.perform {
                await gate.wait()
                return 0
            }
        }
        for _ in 0..<100 where activity.snapshot.active == 0 {
            await Task.yield()
        }
        XCTAssertEqual(activity.snapshot.active, 1)
        activity.resetTotals()
        XCTAssertEqual(activity.snapshot.active, 1)

        await gate.open()
        _ = try? await request.value
        XCTAssertEqual(activity.snapshot.active, 0)
        XCTAssertEqual(activity.snapshot.completed, 1)
    }

    // MARK: - Diagnostics

    @MainActor
    func testPerformanceReportStaysFreeOfLinksAndCredentials() async {
        let report = await PerformanceDiagnostics.shared.report()
        XCTAssertTrue(report.contains("Harbor performance diagnostics"))
        XCTAssertTrue(report.contains("Git commit:"))
        XCTAssertFalse(report.lowercased().contains("http://"))
        XCTAssertFalse(report.lowercased().contains("https://"))
        XCTAssertFalse(report.lowercased().contains("authkey"))
        XCTAssertFalse(report.lowercased().contains("token"))
        XCTAssertFalse(report.contains(FileManager.default.temporaryDirectory.path))
    }

    // MARK: - Anime home

    func testAnimePresentationDoesNotRewriteAddonIdentifiers() {
        let video = MetaVideo(id: "custom-anime:episode-7", season: 1, episode: 7)
        let meta = Meta(id: "custom-anime", type: "anime", name: "Fixture", poster: nil,
                        background: nil, logo: nil, description: nil, releaseInfo: nil, imdbRating: nil,
                        genres: ["Anime"], runtime: nil, country: nil, network: nil, videos: [video])
        XCTAssertTrue(meta.matchesAnimeMediaType("series"))
        XCTAssertFalse(meta.matchesAnimeMediaType("movie"))
        XCTAssertEqual(meta.type, "anime")
        XCTAssertEqual(meta.videos?.first?.id, "custom-anime:episode-7")
    }

    func testAddonCatalogRequiresAnExplicitAnimeSignal() {
        let animation = AddonCatalogDef(type: "movie", id: "animation", name: "Animation", extra: nil)
        let dedicated = AddonCatalogDef(type: "series", id: "top-anime", name: "Popular", extra: nil)
        let excluded = AddonCatalogDef(type: "series", id: "non-anime", name: nil, extra: nil)
        let filter = AddonCatalogDef(type: "series", id: "popular", name: nil,
                                     extra: [.init(name: "genre", isRequired: false, options: ["Animation", "Anime"])])
        XCTAssertFalse(animation.declaresAnime)
        XCTAssertTrue(dedicated.declaresAnime)
        XCTAssertFalse(excluded.declaresAnime)
        XCTAssertEqual(filter.animeGenreOption, "Anime")
    }

    func testAnimeHomeUsesTheSameSectionOrderAsCinema() {
        let expected: [HomeView.HomeSection] = [
            .featured,
            .continueWatching,
            .streamingServices,
            .trending,
            .seriesSuggestions,
            .moviesSuggestions,
        ]
        XCTAssertEqual(HomeView.sectionPlan(animeOnly: false), expected)
        XCTAssertEqual(HomeView.sectionPlan(animeOnly: true), expected)
    }

    func testAnimeStreamingServicesMapToCuratedProviderIDs() {
        XCTAssertTrue(TMDBStreamingProvider.anime.contains { $0.id == "crunchyroll" })
        XCTAssertTrue(TMDBStreamingProvider.anime.contains { $0.id == "netflix" })
        XCTAssertEqual(
            TMDBStreamingProvider.anime.count,
            Set(TMDBStreamingProvider.anime.map(\.id)).count,
            "Every anime service must appear once"
        )
        for provider in TMDBStreamingProvider.anime {
            XCTAssertFalse(provider.providerIDs.isEmpty, "\(provider.id) must map to TMDB provider IDs")
        }
    }

    @MainActor
    func testAnimeCatalogUsesExplicitAnimeFiltersAndCachesSuccessfulLoad() async {
        let client = CountingTMDBCollectionLoader()
        let store = TMDBCatalogStore(client: client)
        await store.loadAnime(apiKey: "key", region: "US")
        await store.loadAnime(apiKey: "key", region: "US")
        XCTAssertEqual(client.callCount, 2)
        XCTAssertEqual(Set(client.collectionIDs), ["anime-movie", "anime-series"])
        XCTAssertTrue(client.collectionParameters.allSatisfy {
            $0["with_genres"] == "16" && $0["with_keywords"] == "210024"
        })
        XCTAssertTrue(store.homeTrending.isEmpty)
        await store.loadAnime(apiKey: "", region: "US")
        XCTAssertTrue(store.animeTitles.isEmpty)
    }

    // MARK: - Duplicate and stale requests

    @MainActor
    func testCatalogStoreAvoidsDuplicateHomeRequests() async {
        let client = CountingTMDBCollectionLoader()
        let store = TMDBCatalogStore(client: client)

        await store.loadHome(apiKey: "key", region: "US")
        await store.loadHome(apiKey: "key", region: "US")

        XCTAssertEqual(client.callCount, 1, "A repeated signature must reuse the loaded home shelf")
        XCTAssertEqual(store.homeTrending.first?.name, "US result")
    }

    @MainActor
    func testServiceViewModelDiscardsAStaleRegionCatalog() async {
        let loader = DelayedTMDBServiceLoader()
        let viewModel = TMDBServiceViewModel(client: loader)
        let provider = TMDBStreamingProvider.crunchyroll

        let slowRequest = Task {
            await viewModel.load(provider: provider, apiKey: "key", region: "US", animeOnly: true)
        }
        try? await Task.sleep(nanoseconds: 5_000_000)
        await viewModel.load(provider: provider, apiKey: "key", region: "GB", animeOnly: true)
        await slowRequest.value

        XCTAssertEqual(viewModel.catalog.movies.first?.name, "GB result")
        XCTAssertFalse(viewModel.isLoading)
    }

    @MainActor
    func testServiceViewModelForwardsAnimeOnlyToTheLoader() async {
        let loader = DelayedTMDBServiceLoader()
        let viewModel = TMDBServiceViewModel(client: loader)

        await viewModel.load(
            provider: .crunchyroll, apiKey: "key", region: "GB", animeOnly: true
        )

        XCTAssertEqual(loader.lastAnimeOnly, true)
    }

    // MARK: - Build metadata

    func testBuildMetadataIsUsable() {
        XCTAssertFalse(HarborBuildInfo.version.isEmpty)
        XCTAssertFalse(HarborBuildInfo.build.isEmpty)
        let commit = HarborBuildInfo.gitCommit
        let isShortHash = commit.range(of: "^[0-9a-f]{7,}$", options: .regularExpression) != nil
        XCTAssertTrue(commit == "unknown" || isShortHash, "CI must stamp a short commit hash")
    }
}

/// Small async latch so a network-activity test can hold a request open.
private actor AsyncGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var opened = false

    func wait() async {
        if opened { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func open() {
        opened = true
        continuation?.resume()
        continuation = nil
    }
}

/// Returns one shelf per call and counts calls, so the store's signature guard
/// can be verified without touching the network.
private final class CountingTMDBCollectionLoader: @unchecked Sendable, TMDBCollectionLoading {
    private let lock = NSLock()
    private var calls = 0
    private var definitions: [TMDBCollectionDefinition] = []

    var collectionIDs: [String] {
        lock.lock()
        defer { lock.unlock() }
        return definitions.map(\.id)
    }

    var collectionParameters: [[String: String]] {
        lock.lock()
        defer { lock.unlock() }
        return definitions.map(\.parameters)
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    func collection(
        apiKey _: String,
        definition: TMDBCollectionDefinition,
        region: String
    ) async throws -> [Meta] {
        lock.lock()
        calls += 1
        definitions.append(definition)
        lock.unlock()
        return [Self.meta(named: "\(region) result")]
    }

    static func meta(named name: String) -> Meta {
        Meta(
            id: "tmdb:movie:1",
            type: "movie",
            name: name,
            poster: nil,
            background: nil,
            logo: nil,
            description: nil,
            releaseInfo: nil,
            imdbRating: nil,
            genres: nil,
            runtime: nil,
            country: nil,
            network: nil,
            videos: nil
        )
    }
}

/// Answers the first region slowly so a second load can supersede it.
private final class DelayedTMDBServiceLoader: @unchecked Sendable, TMDBServiceLoading {
    private let lock = NSLock()
    private var animeOnlyFlag: Bool?

    var lastAnimeOnly: Bool? {
        lock.lock()
        defer { lock.unlock() }
        return animeOnlyFlag
    }

    func serviceCatalog(
        apiKey _: String,
        provider _: TMDBStreamingProvider,
        region: String,
        page _: Int,
        animeOnly: Bool
    ) async throws -> TMDBServiceCatalog {
        lock.lock()
        animeOnlyFlag = animeOnly
        lock.unlock()
        let delay: UInt64 = region == "US" ? 100_000_000 : 1_000_000
        try await Task.sleep(nanoseconds: delay)
        return TMDBServiceCatalog(
            movies: [CountingTMDBCollectionLoader.meta(named: "\(region) result")],
            series: []
        )
    }
}
