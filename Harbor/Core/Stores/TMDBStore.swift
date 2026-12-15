import Combine
import Foundation

@MainActor
final class TMDBCatalogStore: ObservableObject {
    static let shared = TMDBCatalogStore()

    @Published private(set) var homeTrending: [Meta] = [] {
        didSet { trendingRevision &+= 1 }
    }
    private(set) var trendingRevision = 0
    private(set) var weeklyCandidates: [Meta] = []
    private var lastWeeklyUpdate: Date?
    @Published private(set) var shelves: [TMDBShelf] = []
    @Published private(set) var isLoadingHome = false
    @Published private(set) var isLoadingDiscovery = false
    @Published private(set) var errorMessage: String?

    @Published private(set) var animeTitles: [Meta] = [] {
        didSet { animeRevision &+= 1 }
    }
    private(set) var animeRevision = 0
    @Published private(set) var isLoadingAnime = false
    private var animeSignature: String?
    private var animeRequestID = UUID()

    func loadAnime(apiKey: String, region: String, force: Bool = false) async {
        guard !Task.isCancelled else { return }
        guard !apiKey.isEmpty else {
            animeRequestID = UUID()
            animeSignature = nil
            isLoadingAnime = false
            if !animeTitles.isEmpty { animeTitles = [] }
            return
        }
        let signature = "\(apiKey)|\(region)|\(HarborProfiles.shared.activeContentLanguage)"
        guard force || animeSignature != signature else { return }
        let token = UUID()
        animeRequestID = token
        isLoadingAnime = true
        defer { if animeRequestID == token { isLoadingAnime = false } }
        let parameters = ["with_genres": "16", "with_keywords": "210024", "sort_by": "popularity.desc"]
        let movie = TMDBCollectionDefinition(id: "anime-movie", title: "", subtitle: "",
                                             endpoint: .discover(.movie), parameters: parameters)
        let series = TMDBCollectionDefinition(id: "anime-series", title: "", subtitle: "",
                                              endpoint: .discover(.series), parameters: parameters)
        async let movies = client.collection(apiKey: apiKey, definition: movie, region: region)
        async let shows = client.collection(apiKey: apiKey, definition: series, region: region)
        let movieResults = try? await movies
        let seriesResults = try? await shows
        guard !Task.isCancelled, animeRequestID == token,
              movieResults != nil || seriesResults != nil else { return }
        let movieTitles = movieResults ?? animeTitles.filter { $0.type == "movie" }
        let seriesTitles = seriesResults ?? animeTitles.filter { $0.type == "series" }
        animeTitles = (0..<max(movieTitles.count, seriesTitles.count)).flatMap { index in
            [movieTitles.indices.contains(index) ? movieTitles[index] : nil,
             seriesTitles.indices.contains(index) ? seriesTitles[index] : nil].compactMap { $0 }
        }
        if movieResults != nil && seriesResults != nil { animeSignature = signature }
    }

    private var homeSignature: String?
    private var discoverySignature: String?
    private var homeRequestID = UUID()
    private var discoveryRequestID = UUID()
    private let client: TMDBCollectionLoading

    init(client: TMDBCollectionLoading = TMDBClient.shared) {
        self.client = client
    }

    func loadHome(apiKey: String, region: String, force: Bool = false) async {
        let signature = "\(apiKey)|\(region)|\(HarborProfiles.shared.activeContentLanguage)"
        guard !apiKey.isEmpty else {
            homeRequestID = UUID()
            weeklyCandidates = []
            homeTrending = []
            homeSignature = nil
            lastWeeklyUpdate = nil
            isLoadingHome = false
            return
        }
        if !force, homeSignature == signature, let lastWeeklyUpdate,
           Date().timeIntervalSince(lastWeeklyUpdate) < 3600 { return }
        let requestID = UUID()
        homeRequestID = requestID
        isLoadingHome = true
        defer {
            if homeRequestID == requestID {
                isLoadingHome = false
            }
        }
        guard let trending = TMDBCollectionDefinition.requestedCollections().first else { return }
        do {
            let metas = try await client.collection(
                apiKey: apiKey,
                definition: trending,
                region: region
            )
            guard !Task.isCancelled, homeRequestID == requestID else { return }
            guard !metas.isEmpty else { return }
            weeklyCandidates = metas
            homeTrending = Array(metas.prefix(10))
            lastWeeklyUpdate = Date()
            homeSignature = signature
            errorMessage = nil
        } catch {
            guard !Task.isCancelled, homeRequestID == requestID else { return }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? HarborLocalization.text("TMDB is unavailable.")
        }
    }

    func loadDiscovery(apiKey: String, region: String, force: Bool = false) async {
        let signature = "\(apiKey)|\(region)|\(HarborProfiles.shared.activeContentLanguage)"
        guard !apiKey.isEmpty else {
            discoveryRequestID = UUID()
            shelves = []
            discoverySignature = nil
            isLoadingDiscovery = false
            return
        }
        guard force || discoverySignature != signature else { return }
        let requestID = UUID()
        discoveryRequestID = requestID
        isLoadingDiscovery = true
        defer {
            if discoveryRequestID == requestID {
                isLoadingDiscovery = false
            }
        }

        let definitions = TMDBCollectionDefinition.requestedCollections()
        var loaded = Array<[Meta]?>(repeating: nil, count: definitions.count)
        await withTaskGroup(of: (Int, [Meta]).self) { group in
            for (index, definition) in definitions.enumerated() {
                group.addTask { [client] in
                    let metas = try? await client.collection(
                        apiKey: apiKey,
                        definition: definition,
                        region: region
                    )
                    return (index, metas ?? [])
                }
            }
            for await (index, metas) in group {
                guard index < loaded.count else { continue }
                loaded[index] = metas
            }
        }

        let populated = definitions.enumerated().compactMap { index, definition -> TMDBShelf? in
            guard let metas = loaded[index], !metas.isEmpty else { return nil }
            return TMDBShelf(
                id: definition.id,
                title: definition.title,
                subtitle: definition.subtitle,
                metas: Array(metas.prefix(24))
            )
        }
        guard !Task.isCancelled, discoveryRequestID == requestID else { return }
        guard !populated.isEmpty else {
            errorMessage = HarborLocalization.text("TMDB did not return any discovery collections.")
            return
        }
        shelves = populated
        discoverySignature = signature
        errorMessage = nil
    }

    func reset() {
        animeRequestID = UUID()
        animeTitles = []
        isLoadingAnime = false
        animeSignature = nil
        homeRequestID = UUID()
        discoveryRequestID = UUID()
        homeTrending = []
        shelves = []
        isLoadingHome = false
        isLoadingDiscovery = false
        weeklyCandidates = []
        lastWeeklyUpdate = nil
        homeSignature = nil
        discoverySignature = nil
        errorMessage = nil
    }
}
