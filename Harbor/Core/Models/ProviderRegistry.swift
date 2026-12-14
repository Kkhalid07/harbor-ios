import Foundation

enum ProviderID: String, CaseIterable, Codable, Hashable, Sendable {
    case cinemeta, tmdb, mdblist, fanartTV = "fanart-tv", aioMetadata = "aio-metadata"
    case aniList = "anilist", kitsu, aniZip = "anizip", myAnimeList = "myanimelist", aniSkip = "aniskip"
}

enum ProviderCapability: String, CaseIterable, Codable, Hashable, Sendable {
    case metadata, ratings, posters, backdrops, logos, catalogs, search, episodes
    case idMapping, airingSchedule, skipSegments, watchTracking
}

struct ProviderDefinition {
    enum Authentication: Equatable {
        case none, apiKey, clientIDOrOAuth, addonConfiguration
    }

    enum Integration: Equatable {
        case existingAPI, existingAddon, externalAddon, planned
    }

    let id: ProviderID
    let nameKey: String
    let descriptionKey: String
    let profileKinds: Set<HarborContentKind>
    let capabilities: Set<ProviderCapability>
    let authentication: Authentication
    let integration: Integration
    let defaultPriority: Int
    let officialSite: String
    let credentialsPage: String?
    let usagePolicy: String?

    var name: String { HarborLocalization.text(nameKey) }
    var summary: String { HarborLocalization.text(descriptionKey) }
    var isIntegrated: Bool { integration == .existingAPI || integration == .existingAddon }

    var usageLimitsPage: String? {
        switch id {
        case .tmdb: return "https://developer.themoviedb.org/docs/rate-limiting"
        case .aniList: return "https://docs.anilist.co/guide/rate-limiting"
        case .mdblist, .fanartTV: return usagePolicy
        default: return nil
        }
    }
}

enum ProviderRegistry {
    static let providers: [ProviderDefinition] = [
        make(.cinemeta, "Cinemeta", "Stremio catalogs and film and series details.",
             [.cinema], [.metadata, .ratings, .posters, .backdrops, .logos, .catalogs, .search, .episodes],
             .none, .existingAddon, 10, "https://www.stremio.com/",
             policy: "https://github.com/Stremio/stremio-addon-sdk"),
        make(.tmdb, "TMDB", "Film and series metadata, artwork, ratings and catalogs.",
             [.cinema, .anime], [.metadata, .ratings, .posters, .backdrops, .catalogs, .episodes, .idMapping],
             .apiKey, .existingAPI, 20, "https://www.themoviedb.org/",
             credentials: "https://www.themoviedb.org/settings/api", policy: "https://developer.themoviedb.org/docs/faq"),
        make(.mdblist, "MDBList", "Ratings from supported film and series sources.",
             [.cinema], [.ratings], .apiKey, .planned, 30, "https://mdblist.com/",
             credentials: "https://mdblist.com/preferences/", policy: "https://docs.mdblist.com/docs/api_usage"),
        make(.fanartTV, "Fanart.tv", "Artwork and logos for films and series.",
             [.cinema], [.posters, .backdrops, .logos], .apiKey, .planned, 40, "https://fanart.tv/",
             credentials: "https://fanart.tv/get-an-api-key/", policy: "https://api.fanart.tv/"),
        make(.aioMetadata, "AIOMetadata", "A Stremio addon with capabilities declared by its manifest.",
             [.cinema, .anime], [.metadata, .catalogs, .search],
             .addonConfiguration, .externalAddon, 90, "https://github.com/cedya77/aiometadata",
             policy: "https://github.com/cedya77/aiometadata#readme"),
        make(.aniList, "AniList", "Anime discovery, ratings and airing schedules.",
             [.anime], [.metadata, .ratings, .posters, .backdrops, .catalogs, .search, .idMapping, .airingSchedule],
             .none, .planned, 30, "https://anilist.co/", policy: "https://docs.anilist.co/guide/terms-of-use"),
        make(.kitsu, "Kitsu", "Anime metadata, episodes and external IDs.",
             [.anime], [.metadata, .posters, .backdrops, .ratings, .catalogs, .search, .episodes, .idMapping],
             .none, .planned, 40, "https://kitsu.io/", policy: "https://kitsu.io/terms"),
        make(.aniZip, "AniZip", "Anime identifier and episode mappings.",
             [.anime], [.episodes, .idMapping, .posters, .backdrops, .logos],
             .none, .planned, 50, "https://api.ani.zip/"),
        make(.myAnimeList, "MyAnimeList", "Anime metadata, search and ratings.",
             [.anime], [.metadata, .ratings, .posters, .catalogs, .search],
             .clientIDOrOAuth, .planned, 60, "https://myanimelist.net/",
             credentials: "https://myanimelist.net/apiconfig", policy: "https://myanimelist.net/apiconfig/references/api/v2"),
        make(.aniSkip, "AniSkip", "Anime opening and ending skip times.",
             [.anime], [.skipSegments], .none, .planned, 70, "https://aniskip.com/",
             policy: "https://api.aniskip.com/docs")
    ]

    private static let definitions = Dictionary(uniqueKeysWithValues: providers.map { ($0.id, $0) })

    static func definition(_ id: ProviderID) -> ProviderDefinition? {
        definitions[id]
    }

    static func available(for kind: HarborContentKind) -> [ProviderDefinition] {
        providers.filter { $0.isIntegrated && $0.profileKinds.contains(kind) }
    }

    private static func make(
        _ id: ProviderID, _ name: String, _ description: String,
        _ kinds: Set<HarborContentKind>, _ capabilities: Set<ProviderCapability>,
        _ authentication: ProviderDefinition.Authentication, _ integration: ProviderDefinition.Integration,
        _ priority: Int, _ site: String, credentials: String? = nil, policy: String? = nil
    ) -> ProviderDefinition {
        ProviderDefinition(id: id, nameKey: name, descriptionKey: description, profileKinds: kinds,
                           capabilities: capabilities, authentication: authentication, integration: integration,
                           defaultPriority: priority, officialSite: site, credentialsPage: credentials, usagePolicy: policy)
    }
}