import SwiftUI
import UIKit

struct HomeView: View {
    @ObservedObject var catalog: HomeViewModel
    let onSearch: () -> Void
    let onSettings: () -> Void
    let onLibrary: () -> Void
    @Environment(\.harborTabActive) private var active
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var library = LibraryStore.shared
    @ObservedObject private var tmdbSettings = TMDBSettingsStore.shared
    @ObservedObject private var tmdbCatalog = TMDBCatalogStore.shared
    @AppStorage("harbor.region") private var region = "US"
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var featuredIndex = 0
    @State private var path = NavigationPath()
    @State private var pendingHero: MetaNavigation?

    private var adaptiveLayout: HarborAdaptiveLayout {
        .resolve(
            userInterfaceIdiom: UIDevice.current.userInterfaceIdiom,
            horizontalSizeClass: horizontalSizeClass
        )
    }

    private var usesExpandedMetrics: Bool { adaptiveLayout == .pad }
    private var horizontalPadding: CGFloat { usesExpandedMetrics ? 28 : 16 }
    private var heroRatio: CGFloat { 1.46 }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    homeHeader

                    if !featuredNavigations.isEmpty {
                        featuredCarousel
                    }

                    if catalog.rails.isEmpty && catalog.isLoading && tmdbCatalog.homeTrending.isEmpty {
                        loadingState
                    } else if catalog.rails.isEmpty
                                && library.continueWatching.isEmpty
                                && tmdbCatalog.homeTrending.isEmpty {
                        ContentUnavailableCompat(
                            icon: "sparkles.tv",
                            title: HarborLocalization.text("No catalogs"),
                            message: tmdbSettings.hasAPIKey
                                ? HarborLocalization.text("Harbor could not load your catalogs. Pull to retry.")
                                : HarborLocalization.text("Connect TMDB or sign in to pull your installed addon catalogs.")
                        )
                        .frame(minHeight: 320)
                    } else {
                        if !library.continueWatching.isEmpty {
                            continueWatchingRow
                        }

                        if tmdbSettings.hasAPIKey {
                            TMDBStreamingProvidersRow()
                        } else {
                            TMDBKeyPrompt(compact: true)
                                .padding(.horizontal, horizontalPadding)
                        }

                        if !tmdbCatalog.homeTrending.isEmpty {
                            AdaptiveMediaRail(
                                title: HarborLocalization.text("Top 10 Trending This Week"),
                                subtitle: HarborLocalization.text("Powered by TMDB · Updated weekly"),
                                metas: tmdbCatalog.homeTrending,
                                source: .home,
                                ranked: true
                            )
                        } else if let firstRail = catalog.rails.first {
                            TopTenRailRow(rail: firstRail)
                        }

                        ForEach(Array(catalog.rails.dropFirst())) { rail in
                            RailRow(rail: rail)
                        }
                    }
                }
                .padding(.vertical, 14)
            }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                await catalog.load(forceAddonRefresh: true)
                await tmdbCatalog.loadHome(
                    apiKey: tmdbSettings.apiKey,
                    region: region,
                    force: true
                )
                if let authKey = AuthStore.shared.authKey {
                    await LibraryStore.shared.refresh(authKey: authKey, force: true)
                }
            }
            .task(id: [String(active), tmdbSettings.apiKey, region]) {
                guard active else { return }
                await tmdbCatalog.loadHome(apiKey: tmdbSettings.apiKey, region: region)
            }
            .task(id: active) {
                guard active else { return }
                await catalog.loadIfNeeded()
                if let authKey = AuthStore.shared.authKey {
                    await LibraryStore.shared.refresh(authKey: authKey)
                }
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
            .onChange(of: featuredNavigations.count) { count in
                if featuredIndex >= count {
                    featuredIndex = 0
                }
            }
            .onAppear {
                AnalyticsService.shared.setCurrentScreen(.home, screenClass: "HomeView")
            }
        }
    }

    private var homeHeader: some View {
        HStack {
            HarborWordmark()
                .accessibilityIdentifier("harbor.home.wordmark")
            Spacer()
            HarborIconButton(title: HarborLocalization.text("Search"), icon: "magnifyingglass", action: onSearch)
            HarborIconButton(title: HarborLocalization.text("Settings"), icon: "gearshape", action: onSettings)
        }
        .padding(.horizontal, horizontalPadding)
    }

    private var featuredNavigations: [MetaNavigation] {
        if !tmdbCatalog.homeTrending.isEmpty {
            return tmdbCatalog.homeTrending.prefix(usesExpandedMetrics ? 5 : 4).map {
                MetaNavigation(meta: $0, base: nil, source: .home)
            }
        }
        guard let rail = catalog.rails.first else { return [] }
        return rail.metas.prefix(4).map {
            MetaNavigation(meta: $0, base: rail.base, source: .home)
        }
    }

    private var featuredCarousel: some View {
        VStack(spacing: 9) {
            TabView(selection: $featuredIndex) {
                ForEach(Array(featuredNavigations.enumerated()), id: \.element.meta.id) { index, navigation in
                    featuredHero(navigation, loadsArtwork: abs(index - featuredIndex) <= 1)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .aspectRatio(heroRatio, contentMode: .fit)
            .padding(.horizontal, horizontalPadding)

            if featuredNavigations.count > 1 {
                HStack(spacing: 6) {
                    ForEach(featuredNavigations.indices, id: \.self) { index in
                        Capsule()
                            .fill(index == featuredIndex ? Color.white : Color.white.opacity(0.3))
                            .frame(width: index == featuredIndex ? 24 : 7, height: 4)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: featuredIndex)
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

                LinearGradient(
                    stops: [.init(color: .clear, location: 0.15), .init(color: .black.opacity(0.90), location: 1)],
                    startPoint: .top, endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 6) {
                    heroMetadata(meta)
                    Text(meta.name)
                        .font(.system(usesExpandedMetrics ? .largeTitle : .title2).bold())
                        .lineLimit(2)
                    if let description = meta.description, !description.isEmpty {
                        Text(description)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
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
                        } else if meta.type == "movie" {
                            NavigationLink(value: movieTarget(meta, base: navigation.base)) { playLabel }
                                .buttonStyle(HarborPrimaryButtonStyle())
                        } else {
                            NavigationLink(value: navigation) { playLabel }
                                .buttonStyle(HarborPrimaryButtonStyle())
                        }
                        NavigationLink(value: navigation) {
                            Image(systemName: "info")
                                .frame(width: Theme.touchTarget, height: Theme.touchTarget)
                                .harborControlSurface()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(HarborLocalization.text("More information"))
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
                .font(.subheadline)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, horizontalPadding)
    }

    private var continueWatchingRow: some View {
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
                    ForEach(library.continueWatching.prefix(20)) { item in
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
