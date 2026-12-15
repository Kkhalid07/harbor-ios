import Foundation
import SwiftUI
import UIKit

struct HomeView: View {
    @Binding var path: NavigationPath
    @ObservedObject var catalog: HomeViewModel
    let onSearch: () -> Void
    let onLibrary: () -> Void
    var animeOnly = false
    @Environment(\.harborTabActive) private var active
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var library = LibraryStore.shared
    @ObservedObject private var tmdbSettings = TMDBSettingsStore.shared
    @ObservedObject private var tmdbCatalog = TMDBCatalogStore.shared
    @ObservedObject private var playback = HarborPlaybackActivity.shared
    @Environment(\.harborContentLanguage) private var contentLanguage
    @Environment(\.harborCatalogRegion) private var region
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var featuredIndex = 0
    @State private var pendingHero: MetaNavigation?
    @State private var similarTitles: [Meta] = []
    @State private var suggestionRefresh = UUID()
    @State private var lastSuggestionFetch: Date?

    private var adaptiveLayout: HarborAdaptiveLayout {
        .resolve(
            userInterfaceIdiom: UIDevice.current.userInterfaceIdiom,
            horizontalSizeClass: horizontalSizeClass
        )
    }

    private var usesExpandedMetrics: Bool { adaptiveLayout == .pad }
    private var horizontalPadding: CGFloat { usesExpandedMetrics ? 28 : 16 }
    private var heroRatio: CGFloat { 1.46 }
    private var allowsAnimation: Bool {
        !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled && !playback.isPlaying
    }

    @Environment(\.harborTabReselect) private var tabReselect

    @State private var content = HomeContent()
    @State private var suggestionsLanguage: String?
    @State private var contentRevision = 0

    private struct ProjectionKey: Equatable {
        let active: Bool
        let expanded: Bool
        let rails: Int
        let trending: Int
        let weekly: Int
        let library: Int
        let suggestions: Int
    }

    private struct HomeContent: Sendable {
        var rails: [Rail] = []
        var trending: [Meta] = []
        var weekly: [Meta] = []
        var continueWatching: [LibraryItem] = []
        var featured: [MetaNavigation] = []
        var seriesSuggestions: [Meta] = []
        var moviesSuggestions: [Meta] = []
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    Color.clear.frame(height: 0).id("harbor-tab-start")
                    if !content.featured.isEmpty {
                        featuredCarousel(content.featured)
                    }

                    if content.rails.isEmpty && content.trending.isEmpty
                        && (catalog.isLoading || (animeOnly && tmdbCatalog.isLoadingAnime)) {
                        loadingState
                    } else if content.rails.isEmpty
                                && content.continueWatching.isEmpty
                                && content.trending.isEmpty {
                        ContentUnavailableCompat(
                            icon: "sparkles.tv",
                            title: HarborLocalization.text("No catalogs"),
                            message: tmdbSettings.hasAPIKey
                                ? HarborLocalization.text("Harbor could not load your catalogs. Pull to retry.")
                                : HarborLocalization.text("Connect TMDB or sign in to pull your installed addon catalogs.")
                        )
                        .frame(minHeight: 320)
                        if animeOnly {
                            AnimeSourceActions()
                                .padding(.horizontal, horizontalPadding)
                        }
                    } else {
                        if !content.continueWatching.isEmpty {
                            continueWatchingRow(content.continueWatching)
                        }

                        if animeOnly {
                            if tmdbSettings.hasAPIKey {
                                TMDBStreamingProvidersRow(animeOnly: true)
                            } else {
                                TMDBKeyPrompt(compact: true)
                                    .padding(.horizontal, horizontalPadding)
                            }
                        } else if tmdbSettings.hasAPIKey {
                            TMDBStreamingProvidersRow()
                        } else {
                            TMDBKeyPrompt(compact: true)
                                .padding(.horizontal, horizontalPadding)
                        }

                        if !content.trending.isEmpty || !content.weekly.isEmpty {
                            AdaptiveMediaRail(
                                title: HarborLocalization.text(
                                    animeOnly ? (content.weekly.isEmpty ? "Popular anime" : "Top anime this week")
                                              : "Top 10 Trending This Week"
                                ),
                                metas: content.weekly.isEmpty ? Array(content.trending.prefix(10)) : content.weekly,
                                source: .home,
                                ranked: true
                            )
                        } else if let firstRail = content.rails.first {
                            TopTenRailRow(rail: firstRail)
                        }

                        if !content.seriesSuggestions.isEmpty {
                            AdaptiveMediaRail(title: HarborLocalization.text(animeOnly ? "Anime series you may like" : "Series you may like"),
                                              metas: content.seriesSuggestions, source: .home)
                        }
                        if !content.moviesSuggestions.isEmpty {
                            AdaptiveMediaRail(title: HarborLocalization.text(animeOnly ? "Anime movies you may like" : "Movies you may like"),
                                              metas: content.moviesSuggestions, source: .home)
                        }
                    }
                }
                .padding(.vertical, 14)
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier(animeOnly ? "harbor.home.anime" : "harbor.home.cinema")
            .safeAreaInset(edge: .top, spacing: 0) {
                homeHeader
                    .padding(.vertical, 6)
                    .background(Theme.background)
            }
            .background(Theme.background)
            .modifier(HarborTabScrollTop())
            .onChange(of: tabReselect) { _ in if !path.isEmpty { path = NavigationPath() } }
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                lastSuggestionFetch = nil
                suggestionRefresh = UUID()
                await catalog.load(forceAddonRefresh: true)
                await loadMetadata(
                    apiKey: tmdbSettings.apiKey,
                    region: region,
                    force: true
                )
                if let authKey = AuthStore.shared.authKey {
                    await LibraryStore.shared.refresh(authKey: authKey, force: true)
                }
            }
            .task(id: [String(active && !playback.isPlaying), tmdbSettings.apiKey, region, contentLanguage]) {
                guard active, !playback.isPlaying else { return }
                await loadMetadata(apiKey: tmdbSettings.apiKey, region: region)
            }
            .task(id: active && !playback.isPlaying) {
                guard active, !playback.isPlaying else { return }
                PerformanceDiagnostics.shared.markHomeVisible()
                PerformanceDiagnostics.shared.beginHomeLoad()
                await catalog.loadIfNeeded()
                if let authKey = AuthStore.shared.authKey {
                    await LibraryStore.shared.refresh(authKey: authKey)
                }
                if !Task.isCancelled {
                    PerformanceDiagnostics.shared.finishHomeLoad()
                }
            }
            .task(id: suggestionRequestKey) {
                if suggestionsLanguage != contentLanguage {
                    suggestionsLanguage = contentLanguage
                    lastSuggestionFetch = nil
                    similarTitles = []
                    contentRevision &+= 1
                }
                guard active, !playback.isPlaying, tmdbSettings.hasAPIKey else { return }
                await refreshSuggestions()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 3_600_000_000_000)
                    guard !Task.isCancelled else { return }
                    await refreshSuggestions()
                }
            }
            .task(id: ProjectionKey(
                active: active && !playback.isPlaying, expanded: usesExpandedMetrics,
                rails: catalog.contentRevision,
                trending: animeOnly ? tmdbCatalog.animeRevision : tmdbCatalog.trendingRevision,
                weekly: animeOnly ? tmdbCatalog.trendingRevision : 0,
                library: library.revision, suggestions: contentRevision
            )) {
                guard active, !playback.isPlaying else { return }
                await updateHomeContent()
            }
            .onChange(of: active) { if !$0 { pendingHero = nil } }
            .task(id: pendingHero) {
                guard let pendingHero, active else { return }
                let detailed = try? await TMDBClient.shared.detailMeta(apiKey: tmdbSettings.apiKey, meta: pendingHero.meta)
                guard !Task.isCancelled, self.pendingHero == pendingHero else { return }
                if let detailed, !detailed.id.hasPrefix("tmdb:") {
                    path.append(movieTarget(detailed, base: pendingHero.base))
                } else {
                    path.append(pendingHero)
                }
                self.pendingHero = nil
            }
            .navigationDestination(for: StreamTarget.self) { StreamsSheet(target: $0) }
            .navigationDestination(for: MetaNavigation.self) { nav in
                DetailView(nav: nav)
            }
            .onChange(of: content.featured.count) { count in
                if featuredIndex >= count {
                    featuredIndex = 0
                }
            }
            .onAppear {
                AnalyticsService.shared.setCurrentScreen(.home, screenClass: "HomeView")
            }
        }
    }

    private func updateHomeContent() async {
        let trending = animeOnly ? tmdbCatalog.animeTitles : tmdbCatalog.homeTrending
        let weekly = animeOnly ? tmdbCatalog.weeklyCandidates : []
        let rails = catalog.rails
        let items = library.items
        let watching = library.continueWatching
        let similar = similarTitles
        let anime = animeOnly
        let limit = usesExpandedMetrics ? 5 : 4
        let worker = Task.detached(priority: .userInitiated) {
            Self.makeHomeContent(rails: rails, trending: trending, weekly: weekly, items: items, watching: watching,
                                 similar: similar, animeOnly: anime, featuredLimit: limit)
        }
        let result = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled else { return }
        content = result
    }

    private nonisolated static func makeHomeContent(
        rails: [Rail], trending: [Meta], weekly: [Meta], items: [LibraryItem], watching: [LibraryItem],
        similar: [Meta], animeOnly: Bool, featuredLimit: Int
    ) -> HomeContent {
        let visibleRails = animeOnly ? rails.compactMap { source -> Rail? in
            var rail = source
            if !rail.identifiesAnime { rail.metas = rail.metas.filter(isAnime) }
            return rail.metas.isEmpty ? nil : rail
        } : rails
        let fallbacks = trending + visibleRails.flatMap(\.metas)
        let confirmed = animeOnly ? Set(fallbacks) : []
        let knownIDs = animeOnly ? Set(fallbacks.map(\.id)) : []
        let existing = Set(items.lazy.filter(isRecommendationSeed).map(\.id))
        let candidates = similar + fallbacks
        let featured = trending.isEmpty
            ? (visibleRails.first?.metas.prefix(4).map {
                MetaNavigation(meta: $0, base: visibleRails.first?.base, source: .home)
            } ?? [])
            : trending.prefix(featuredLimit).map { MetaNavigation(meta: $0, base: nil, source: .home) }

        func suggestions(type: String) -> [Meta] {
            var seen = Set<String>()
            var matches: [Meta] = []
            for meta in candidates {
                guard !Task.isCancelled else { break }
                guard (animeOnly ? meta.matchesAnimeMediaType(type) : meta.type == type),
                      !animeOnly || isAnime(meta) || confirmed.contains(meta),
                      !existing.contains(meta.id), seen.insert(meta.id).inserted else { continue }
                matches.append(meta)
                if matches.count == 12 { break }
            }
            return matches
        }

        return HomeContent(
            rails: visibleRails, trending: trending,
            weekly: Array(weekly.lazy.filter { confirmed.contains($0) || isAnime($0) }.prefix(10)),
            continueWatching: animeOnly ? watching.filter { $0.type == "anime" || knownIDs.contains($0.id) } : watching,
            featured: featured, seriesSuggestions: suggestions(type: "series"),
            moviesSuggestions: suggestions(type: "movie")
        )
    }

    private nonisolated static func isRecommendationSeed(_ item: LibraryItem) -> Bool {
        item.isBookmarked || item.isContinueWatching || item.isWatchedFlagged
    }

    private var suggestionRequestKey: String {
        // Library revision changes only when the local library actually mutates,
        // so the hourly recommendation loop is not restarted on every render.
        [contentLanguage, String(active), String(tmdbSettings.hasAPIKey), suggestionRefresh.uuidString, String(library.revision), String(playback.isPlaying)]
            .joined(separator: "|")
    }

    private func refreshSuggestions() async {
        let generation = AuthStore.shared.generation
        let cacheKey = HarborProfiles.scoped("harbor.similar.v2." + contentLanguage + "." + (AuthStore.shared.user?.id ?? "unverified"))
        if similarTitles.isEmpty, let data = UserDefaults.standard.data(forKey: cacheKey),
           let snapshot = try? JSONDecoder().decode([Meta].self, from: data) {
            similarTitles = snapshot
            contentRevision &+= 1
        }
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard !Task.isCancelled else { return }
        if let lastSuggestionFetch, Date().timeIntervalSince(lastSuggestionFetch) < 30 { return }
        lastSuggestionFetch = Date()
        let key = tmdbSettings.apiKey
        var results: [Meta] = []
        let items = library.items
        let worker = Task.detached(priority: .utility) {
            LibraryItem.newestFirst(items.filter(Self.isRecommendationSeed))
        }
        let orderedSeeds = await worker.value
        guard !Task.isCancelled else { return }
        for kind in ["series", "movie"] {
            let seeds = orderedSeeds.lazy.filter { $0.type == kind }
            for seed in seeds.prefix(2) {
                guard !Task.isCancelled, generation == AuthStore.shared.generation else { return }
                let matches = (try? await TMDBClient.shared.similarTitles(apiKey: key, meta: seed.asMeta())) ?? []
                results.append(contentsOf: matches.prefix(8))
            }
        }
        guard !Task.isCancelled, generation == AuthStore.shared.generation,
              key == tmdbSettings.apiKey, !results.isEmpty else { return }
        similarTitles = results
        contentRevision &+= 1
        if let data = try? JSONEncoder().encode(results) { UserDefaults.standard.set(data, forKey: cacheKey) }
    }

    private var homeHeader: some View {
        HStack {
            HarborWordmark()
                .accessibilityIdentifier("harbor.home.wordmark")
            Spacer()
            HarborIconButton(title: HarborLocalization.text("Search"), icon: "magnifyingglass", action: onSearch)
            HarborProfileButton()
        }
        .padding(.horizontal, horizontalPadding)
    }

    nonisolated static func isAnime(_ meta: Meta) -> Bool {
        AddonCatalogDef.isAnimeLabel(meta.type) || (meta.genres ?? []).contains(where: AddonCatalogDef.isAnimeLabel)
    }

    /// The home sections in render order. Both the cinema and anime profiles
    /// use this plan; `body` renders the sections in the same sequence.
    enum HomeSection: String, CaseIterable {
        case featured
        case continueWatching
        case streamingServices
        case trending
        case seriesSuggestions
        case moviesSuggestions
    }

    static func sectionPlan(animeOnly: Bool) -> [HomeSection] {
        HomeSection.allCases
    }

    private func loadMetadata(apiKey: String, region: String, force: Bool = false) async {
        if animeOnly {
            async let anime: Void = tmdbCatalog.loadAnime(apiKey: apiKey, region: region, force: force)
            async let weekly: Void = tmdbCatalog.loadHome(apiKey: apiKey, region: region, force: force)
            _ = await (anime, weekly)
        } else {
            await tmdbCatalog.loadHome(apiKey: apiKey, region: region, force: force)
        }
    }

    private func featuredCarousel(_ featured: [MetaNavigation]) -> some View {
        VStack(spacing: 9) {
            TabView(selection: $featuredIndex) {
                ForEach(Array(featured.enumerated()), id: \.element.meta.id) { index, navigation in
                    featuredHero(navigation, loadsArtwork: abs(index - featuredIndex) <= 1)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .aspectRatio(heroRatio, contentMode: .fit)
            .padding(.horizontal, horizontalPadding)

            if featured.count > 1 {
                HStack(spacing: 6) {
                    ForEach(featured.indices, id: \.self) { index in
                        Capsule()
                            .fill(index == featuredIndex ? Theme.textPrimary : Theme.textPrimary.opacity(0.3))
                            .frame(width: index == featuredIndex ? 24 : 7, height: 4)
                            .animation(allowsAnimation ? .easeInOut(duration: 0.2) : nil, value: featuredIndex)
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }

    private func featuredHero(_ navigation: MetaNavigation, loadsArtwork: Bool) -> some View {
        let meta = navigation.meta
        return GeometryReader { proxy in
            ZStack(alignment: .bottomLeading) {
                HarborArtwork(url: loadsArtwork ? URL(string: meta.background ?? meta.poster ?? "") : nil,
                              pointLimit: 740) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Theme.surfaceRaised
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .accessibilityHidden(true)

                Button { path.append(navigation) } label: {
                    Rectangle().fill(Color.clear).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(HarborLocalization.text("More information") + " · " + meta.name)

                LinearGradient(
                    stops: [.init(color: .clear, location: 0.15), .init(color: .black.opacity(0.90), location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 6) {
                    heroMetadata(meta)
                    Text(meta.name)
                        .harborFont(usesExpandedMetrics ? .page : .title)
                        .lineLimit(2)
                    if let description = meta.description, !description.isEmpty {
                        Text(description)
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.72))
                            .lineLimit(2)
                    }

                    HStack(spacing: 8) {
                        if meta.type == "movie", meta.id.hasPrefix("tmdb:") {
                            Button { pendingHero = navigation } label: {
                                if pendingHero == navigation {
                                    ProgressView().tint(.black)
                                } else {
                                    playLabel
                                }
                            }
                            .disabled(pendingHero != nil)
                            .buttonStyle(HarborPrimaryButtonStyle())
                        } else if meta.matchesAnimeMediaType("movie") {
                            NavigationLink(value: movieTarget(meta, base: navigation.base)) { playLabel }
                                .buttonStyle(HarborPrimaryButtonStyle())
                        } else {
                            NavigationLink(value: navigation) { playLabel }
                                .buttonStyle(HarborPrimaryButtonStyle())
                        }
                        Button { toggleHeroBookmark(meta) } label: {
                            Image(systemName: isBookmarked(meta) ? "checkmark" : "plus")
                                .frame(width: Theme.touchTarget, height: Theme.touchTarget)
                                .harborControlSurface()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(HarborLocalization.text(isBookmarked(meta) ? "Saved" : "Watchlist"))
                    }
                    .padding(.top, 2)
                }
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
                .padding(usesExpandedMetrics ? 24 : 14)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
        }
    }

    private func movieTarget(_ meta: Meta, base: String?) -> StreamTarget {
        StreamTarget(metaId: meta.id, type: meta.type, title: meta.name, videoId: nil,
                     base: base, metaName: meta.name, poster: meta.poster, background: meta.background,
                     analyticsSource: .home)
    }

    private var playLabel: some View {
        Label(HarborLocalization.text("Play"), systemImage: "play.fill")
    }

    private func heroMetadata(_ meta: Meta) -> some View {
        HStack(spacing: 7) {
            if let rating = meta.imdbRating, !rating.isEmpty {
                Text("IMDb \(rating)")
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Theme.surfaceRaised, in: Capsule())
            }
            if let year = meta.releaseInfo, !year.isEmpty { Text(year) }
            if let runtime = meta.runtime, !runtime.isEmpty { Text(runtime) }
            Text(meta.type == "series" ? HarborLocalization.text("Series") : HarborLocalization.text("Movie"))
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundColor(.white.opacity(0.8))
    }

    private func isBookmarked(_ meta: Meta) -> Bool {
        library.item(id: meta.id)?.isBookmarked ?? false
    }

    private func toggleHeroBookmark(_ meta: Meta) {
        guard let authKey = AuthStore.shared.authKey else { return }
        Task { await library.toggleBookmark(authKey: authKey, meta: meta) }
    }

    private var loadingState: some View {
        VStack(alignment: .leading, spacing: Theme.itemSpacing) {
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .fill(Theme.surfaceRaised)
                .frame(height: 180)
                .accessibilityHidden(true)
            HStack(spacing: Theme.itemSpacing) {
                ForEach(0..<3) { _ in
                    RoundedRectangle(cornerRadius: Theme.cardRadius)
                        .fill(Theme.surfaceRaised)
                        .frame(maxWidth: .infinity)
                        .frame(height: 96)
                }
            }
            .accessibilityHidden(true)
            Text(HarborLocalization.text("Curating Harbor"))
                .foregroundColor(Theme.textSecondary)
                .harborFont(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, horizontalPadding)
    }

    private func continueWatchingRow(_ items: [LibraryItem]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                HarborSectionHeader(title: HarborLocalization.text("Continue Watching"))
                Button(action: onLibrary) {
                    Label(HarborLocalization.text("Library"), systemImage: "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .frame(minHeight: Theme.touchTarget)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, horizontalPadding)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(items.prefix(20)) { item in
                        resumeLink(item)
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { path.append(MetaNavigation(meta: item.asMeta(), base: nil, source: .continueWatching)) } label: {
                                Label(HarborLocalization.text("More information"), systemImage: "info.circle")
                            }
                            Button(role: .destructive) {
                                guard let authKey = AuthStore.shared.authKey else { return }
                                Task { await library.removeContinueWatching(authKey: authKey, id: item.id) }
                            } label: {
                                Label(HarborLocalization.text("Hide from Continue Watching"), systemImage: "eye.slash")
                            }
                        }
                    }
                }
                .padding(.horizontal, horizontalPadding)
            }
        }
    }
    @ViewBuilder
    private func resumeLink(_ item: LibraryItem) -> some View {
        let width: CGFloat = usesExpandedMetrics ? 270 : 225
        if (item.type == "series" && item.episodeFromVideoId == nil) || item.id.hasPrefix("tmdb:") {
            NavigationLink(value: MetaNavigation(meta: item.asMeta(), base: nil, source: .continueWatching)) {
                ContinueWatchingCard(item: item, width: width)
            }
        } else {
            NavigationLink(value: StreamTarget(
                metaId: item.id, type: item.type, title: item.name,
                videoId: item.type == "series" ? item.state?.videoId : nil,
                base: nil, metaName: item.name, poster: item.poster, background: item.background,
                analyticsSource: .continueWatching
            )) {
                ContinueWatchingCard(item: item, width: width)
            }
        }
    }
}
