import Foundation

enum TMDBClientError: LocalizedError {
    case invalidKey
    case invalidURL
    case invalidResponse
    case http(Int)
    case connection(ProviderConnectionFailure)

    var errorDescription: String? {
        switch self {
        case .invalidKey: return HarborLocalization.text("Enter a valid TMDB v3 API key.")
        case .invalidURL: return HarborLocalization.text("Harbor could not create the TMDB request.")
        case .invalidResponse: return HarborLocalization.text("TMDB returned an unreadable response.")
        case .connection(let failure): return failure.message
        case .http(401): return HarborLocalization.text("TMDB rejected this API key.")
        case .http(429): return HarborLocalization.text("TMDB is temporarily rate limiting requests.")
        case .http(let code): return HarborLocalization.text("TMDB request failed (HTTP %@).", code)
        }
    }
}

private struct TMDBErrorPayload: Decodable {
    let statusCode: Int?

    enum CodingKeys: String, CodingKey { case statusCode = "status_code" }
}

final class TMDBClient: Sendable {
    private final class OriginGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            guard let destination = request.url,
                  destination.scheme == "https", destination.host?.lowercased() == "api.themoviedb.org",
                  destination.port == nil || destination.port == 443,
                  destination.user == nil, destination.password == nil else {
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }
    static let shared = TMDBClient()

    private static let apiBase = "https://api.themoviedb.org/3"
    private static let imageBase = "https://image.tmdb.org/t/p"

    private let session: URLSession
    private let originGuard = OriginGuard()

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = 20
            configuration.requestCachePolicy = .returnCacheDataElseLoad
            // TMDB v3 authenticates in the URL. Keep these cached responses in memory only.
            configuration.urlCache = URLCache(memoryCapacity: 4 * 1024 * 1024, diskCapacity: 0, diskPath: nil)
            self.session = URLSession(configuration: configuration)
        }
    }

    func validate(apiKey: String) async throws {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TMDBClientError.invalidKey }
        let configuration: TMDBConfiguration = try await request(
            path: "configuration", apiKey: trimmed, freshValidation: true
        )
        guard !configuration.images.secureBaseURL.isEmpty else { throw TMDBClientError.invalidResponse }
    }

    func collection(
        apiKey: String,
        definition: TMDBCollectionDefinition,
        region: String
    ) async throws -> [Meta] {
        let effectiveRegion = Self.normalizedRegion(region)
        let language = await HarborProfiles.shared.activeContentLanguage
        let path: String
        var parameters = ["page": "1"]
        let kind: TMDBMediaKind?
        switch definition.endpoint {
        case .trendingAll:
            path = "trending/all/week"
            kind = nil
        case .topRated(let mediaKind):
            path = "\(mediaKind.rawValue)/top_rated"
            parameters["region"] = effectiveRegion
            kind = mediaKind
        case .discover(let mediaKind):
            path = "discover/\(mediaKind.rawValue)"
            parameters = definition.parameters
            parameters["page"] = "1"
            parameters["include_adult"] = "false"
            if mediaKind == .movie { parameters["region"] = effectiveRegion }
            kind = mediaKind
        }
        return try await catalog(
            path: path, apiKey: apiKey, parameters: parameters, language: language, kind: kind
        )
    }

    func serviceBackdrop(
        apiKey: String,
        provider: TMDBStreamingProvider,
        region: String,
        animeOnly: Bool = false
    ) async throws -> URL? {
        let selectedRegion = Self.normalizedRegion(region)
        var parameters = ["page": "1", "sort_by": "popularity.desc", "watch_region": selectedRegion,
                          "with_watch_monetization_types": "flatrate",
                          "with_watch_providers": provider.providerIDs.map(String.init).joined(separator: "|")]
        if animeOnly {
            parameters["with_genres"] = "16"
            parameters["with_keywords"] = "210024"
        }
        let titles = try await catalog(
            path: "discover/movie", apiKey: apiKey,
            parameters: parameters,
            language: await HarborProfiles.shared.activeContentLanguage, kind: .movie
        )
        return titles.prefix(8).compactMap { $0.background.flatMap(URL.init(string:)) }.first
    }

    func serviceCatalog(
        apiKey: String,
        provider: TMDBStreamingProvider,
        region: String,
        page: Int = 1,
        animeOnly: Bool = false
    ) async throws -> TMDBServiceCatalog {
        let effectiveRegion = Self.normalizedRegion(region)
        let language = await HarborProfiles.shared.activeContentLanguage
        let providerIDs = provider.providerIDs.map(String.init).joined(separator: "|")
        var common = [
            "page": String(page),
            "sort_by": "popularity.desc",
            "vote_count.gte": "100",
            "watch_region": effectiveRegion,
            "with_watch_monetization_types": "flatrate",
            "with_watch_providers": providerIDs,
        ]
        if animeOnly {
            // Animation genre plus TMDB's anime keyword keeps regular movies
            // and series out of the anime profile's service pages.
            common["with_genres"] = "16"
            common["with_keywords"] = "210024"
        }
        let movieParameters = common.merging(["region": effectiveRegion]) { current, _ in current }
        let seriesParameters = common
        async let movies = catalog(
            path: "discover/movie",
            apiKey: apiKey,
            parameters: movieParameters,
            language: language,
            kind: .movie
        )
        async let series = catalog(
            path: "discover/tv",
            apiKey: apiKey,
            parameters: seriesParameters,
            language: language,
            kind: .series
        )
        return try await TMDBServiceCatalog(movies: movies, series: series)
    }

    private func catalog(
        path: String,
        apiKey: String,
        parameters: [String: String],
        language: String,
        kind: TMDBMediaKind?
    ) async throws -> [Meta] {
        var query = parameters
        query["language"] = language
        let page: TMDBPage<TMDBCatalogItem> = try await request(
            path: path, apiKey: apiKey, parameters: query
        )
        var fallbackByID: [String: TMDBCatalogItem] = [:]
        if language == HarborLanguage.arabic.tmdbLanguage,
           page.results.contains(where: {
               Self.firstAvailable($0.overview) == nil ||
                   Self.firstAvailable($0.title, $0.name, $0.originalTitle, $0.originalName) == nil
           }) {
            query["language"] = "en-US"
            let fallback: TMDBPage<TMDBCatalogItem>? = try? await request(
                path: path, apiKey: apiKey, parameters: query
            )
            for item in fallback?.results ?? [] {
                guard let itemKind = kind ?? item.resolvedKind else { continue }
                fallbackByID["\(itemKind.rawValue):\(item.id)"] = item
            }
        }
        return page.results.compactMap { item in
            guard let itemKind = kind ?? item.resolvedKind else { return nil }
            let fallback = fallbackByID["\(itemKind.rawValue):\(item.id)"]
            return item.meta(kind: itemKind, fallback: fallback)
        }
    }


    func similarTitles(apiKey: String, meta: Meta) async throws -> [Meta] {
        let language = await HarborProfiles.shared.activeContentLanguage
        var reference = TMDBReference(metaID: meta.id)
        if reference == nil, meta.id.range(of: "^tt[0-9]+$", options: .regularExpression) != nil {
            let matches: TMDBExternalMatch = try await request(
                path: "find/\(meta.id)", apiKey: apiKey,
                parameters: ["external_source": "imdb_id", "language": language]
            )
            let kind: TMDBMediaKind = meta.type == "series" ? .series : .movie
            if let match = (kind == .series ? matches.series : matches.movies).first {
                reference = TMDBReference(kind: kind, id: match.id)
            }
        }
        guard let reference else { return [] }
        return try await catalog(path: "\(reference.kind.rawValue)/\(reference.id)/similar",
                                 apiKey: apiKey, parameters: ["page": "1"],
                                 language: language, kind: reference.kind)
    }

    func detailMeta(apiKey: String, meta: Meta) async throws -> Meta {
        let language = await HarborProfiles.shared.activeContentLanguage
        let reference: TMDBReference
        let isTMDBSource: Bool
        if let directReference = TMDBReference(metaID: meta.id) {
            reference = directReference
            isTMDBSource = true
        } else if language == HarborLanguage.arabic.tmdbLanguage,
                  meta.id.range(of: "^tt[0-9]+$", options: .regularExpression) != nil,
                  meta.type == "movie" || meta.type == "series" {
            let result: TMDBExternalMatch = try await request(
                path: "find/\(meta.id)", apiKey: apiKey,
                parameters: ["external_source": "imdb_id", "language": language]
            )
            let kind: TMDBMediaKind = meta.type == "series" ? .series : .movie
            let match = kind == .series ? result.series.first : result.movies.first
            guard let match else { return meta }
            reference = TMDBReference(kind: kind, id: match.id)
            isTMDBSource = false
        } else {
            return meta
        }
        let path = "\(reference.kind.rawValue)/\(reference.id)"
        let detail: TMDBDetail = try await request(
            path: path,
            apiKey: apiKey,
            parameters: ["append_to_response": "external_ids", "language": language]
        )
        let originalLanguage = Self.firstAvailable(detail.originalLanguage) ?? "en-US"
        var fallback: TMDBDetail?
        if language == HarborLanguage.arabic.tmdbLanguage,
           !originalLanguage.hasPrefix("ar"),
           Self.firstAvailable(detail.overview) == nil {
            fallback = try? await request(
                path: path, apiKey: apiKey, parameters: ["language": originalLanguage]
            )
        }
        if !isTMDBSource {
            // Keep addon and library identifiers and episode data for stream resolution.
            return Meta(
                id: meta.id, type: meta.type,
                name: Self.firstAvailable(detail.title, detail.name, meta.name) ?? meta.name,
                poster: meta.poster, background: meta.background, logo: meta.logo,
                description: Self.firstAvailable(detail.overview, meta.description, fallback?.overview),
                releaseInfo: meta.releaseInfo, imdbRating: meta.imdbRating,
                genres: detail.genres?.map { HarborLocalization.text($0.name) } ?? meta.genres,
                runtime: meta.runtime, country: meta.country, network: meta.network, videos: meta.videos
            )
        }
        let stableID = detail.externalIDs?.imdbID.flatMap { $0.isEmpty ? nil : $0 } ?? meta.id
        var videos: [MetaVideo]? = meta.videos
        if reference.kind == .series {
            videos = await seriesVideos(
                apiKey: apiKey,
                tmdbID: reference.id,
                stableSeriesID: stableID,
                seasons: detail.seasons ?? [],
                language: language,
                originalLanguage: originalLanguage
            )
        }
        return Meta(
            id: stableID,
            type: reference.kind.harborType,
            name: Self.firstAvailable(detail.title, detail.name, detail.originalTitle, detail.originalName) ?? meta.name,
            poster: Self.imageURL(detail.posterPath, size: "w500") ?? meta.poster,
            background: Self.imageURL(detail.backdropPath, size: "w1280") ?? meta.background,
            logo: meta.logo,
            description: Self.firstAvailable(detail.overview, fallback?.overview, meta.description),
            releaseInfo: Self.year(detail.releaseDate ?? detail.firstAirDate) ?? meta.releaseInfo,
            imdbRating: Self.rating(detail.voteAverage) ?? meta.imdbRating,
            genres: detail.genres?.map { HarborLocalization.text($0.name) } ?? meta.genres,
            runtime: Self.runtime(detail.runtime ?? detail.episodeRunTime?.first) ?? meta.runtime,
            country: detail.originCountry?.first ?? meta.country,
            network: detail.networks?.first?.name ?? meta.network,
            videos: videos
        )
    }

    private func seriesVideos(
        apiKey: String,
        tmdbID: Int,
        stableSeriesID: String,
        seasons: [TMDBSeasonSummary],
        language: String,
        originalLanguage: String
    ) async -> [MetaVideo] {
        let seasonNumbers = seasons
            .map(\.seasonNumber)
            .filter { $0 > 0 }
            .prefix(30)
        return await withTaskGroup(of: [MetaVideo].self) { group in
            for seasonNumber in seasonNumbers {
                group.addTask { [self] in
                    let path = "tv/\(tmdbID)/season/\(seasonNumber)"
                    guard let season: TMDBSeasonDetail = try? await request(
                        path: path, apiKey: apiKey, parameters: ["language": language]
                    ) else { return [] }
                    var fallback: [Int: TMDBEpisode] = [:]
                    if language == HarborLanguage.arabic.tmdbLanguage,
                       !originalLanguage.hasPrefix("ar"),
                       season.episodes.contains(where: { Self.firstAvailable($0.overview) == nil || Self.firstAvailable($0.name) == nil }) {
                        let original: TMDBSeasonDetail? = try? await request(
                            path: path, apiKey: apiKey, parameters: ["language": originalLanguage]
                        )
                        for episode in original?.episodes ?? [] { fallback[episode.episodeNumber] = episode }
                    }
                    return season.episodes.map { episode in
                        let original = fallback[episode.episodeNumber]
                        let title = Self.firstAvailable(episode.name, original?.name)
                        return MetaVideo(
                            id: "\(stableSeriesID):\(seasonNumber):\(episode.episodeNumber)",
                            name: title,
                            title: title,
                            season: seasonNumber,
                            episode: episode.episodeNumber,
                            released: Self.date(episode.airDate),
                            thumbnail: Self.imageURL(episode.stillPath, size: "w780"),
                            overview: Self.firstAvailable(episode.overview, original?.overview)
                        )
                    }
                }
            }
            var all: [MetaVideo] = []
            for await season in group { all += season }
            return all.sorted {
                ($0.season ?? 0, $0.episode ?? 0) < ($1.season ?? 0, $1.episode ?? 0)
            }
        }
    }

    func watchProviderLogos(apiKey: String, region: String) async throws -> [Int: URL] {
        struct Provider: Decodable {
            let id: Int
            let logoPath: String?

            enum CodingKeys: String, CodingKey {
                case id = "provider_id"
                case logoPath = "logo_path"
            }
        }
        let parameters = ["watch_region": Self.normalizedRegion(region)]
        let page: TMDBPage<Provider> = try await request(path: "watch/providers/movie", apiKey: apiKey, parameters: parameters)
        let supported = Set(TMDBStreamingProvider.all.flatMap(\.providerIDs))
        return page.results.reduce(into: [:]) { logos, provider in
            guard supported.contains(provider.id),
                  let path = provider.logoPath, path.hasPrefix("/"), !path.hasPrefix("//"),
                  let url = Self.imageURL(path, size: "w185").flatMap(URL.init(string:)) else { return }
            logos[provider.id] = url
        }
    }

    private func request<T: Decodable>(
        path: String,
        apiKey: String,
        parameters: [String: String] = [:],
        freshValidation: Bool = false
    ) async throws -> T {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw TMDBClientError.invalidKey }
        guard var components = URLComponents(string: "\(Self.apiBase)/\(path)") else {
            throw TMDBClientError.invalidURL
        }
        var query = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        query.append(URLQueryItem(name: "api_key", value: trimmedKey))
        components.queryItems = query.sorted { $0.name < $1.name }
        guard let url = components.url else { throw TMDBClientError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if freshValidation {
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        }
        let outgoingRequest = request
        let result: (Data, URLResponse)
        do {
            result = try await HarborNetworkActivity.shared.perform {
                try await session.data(for: outgoingRequest, delegate: originGuard)
            }
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            // Transport errors can contain the authenticated URL in userInfo.
            throw TMDBClientError.connection(.network)
        }
        let (data, response) = result
        try HTTPResponse.validate(
            response,
            invalidResponse: TMDBClientError.invalidResponse,
            httpError: { status in
                guard freshValidation else { return TMDBClientError.http(status) }
                let code = (try? JSONDecoder().decode(TMDBErrorPayload.self, from: data))?.statusCode
                return TMDBClientError.connection(.http(status, vendorCode: code))
            }
        )
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw TMDBClientError.invalidResponse
        }
    }

    static func firstAvailable(_ values: String?...) -> String? {
        values.compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    static func imageURL(_ path: String?, size: String) -> String? {
        guard let path, !path.isEmpty else { return nil }
        return "\(imageBase)/\(size)\(path)"
    }

    static func year(_ value: String?) -> String? {
        guard let value, value.count >= 4 else { return nil }
        return String(value.prefix(4))
    }

    static func rating(_ value: Double?) -> String? {
        guard let value, value > 0 else { return nil }
        return String(format: "%.1f", value)
    }

    private static func runtime(_ minutes: Int?) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        let hours = minutes / 60
        let remainder = minutes % 60
        return hours > 0 ? HarborLocalization.text("%@h %@m", hours, remainder) : HarborLocalization.text("%@m", minutes)
    }

    private static func date(_ value: String?) -> Date? {
        HarborDate.parseCalendarDate(value)
    }

    private static func normalizedRegion(_ region: String) -> String {
        region.uppercased() == "UK" ? "GB" : region.uppercased()
    }
}
