import Foundation
import SwiftUI

struct HarborMediaBrowser: View {
    @Binding var path: NavigationPath
    @ObservedObject var catalog: HomeViewModel
    let kind: TMDBMediaKind
    var animeOnly = false
    @ObservedObject private var tmdb = TMDBCatalogStore.shared
    @ObservedObject private var settings = TMDBSettingsStore.shared
    @Environment(\.harborContentLanguage) private var contentLanguage
    @Environment(\.harborCatalogRegion) private var region
    @Environment(\.harborTabActive) private var active
    @State private var selectedRail: String?
    @State private var query = ""

    private func loadTrending() async {
        if animeOnly { await tmdb.loadAnime(apiKey: settings.apiKey, region: region) }
        else { await tmdb.loadHome(apiKey: settings.apiKey, region: region) }
    }

    private var title: String {
        if animeOnly { return HarborLocalization.text(kind == .movie ? "Anime movies" : "Anime series") }
        return HarborLocalization.text(kind == .movie ? "Movies" : "Series")
    }

    @State private var rails: [Rail] = []
    @State private var items: [MetaNavigation] = []

    private struct BrowserQuery: Equatable {
        let active: Bool
        let catalogRevision: Int
        let metadataRevision: Int
        let selectedRail: String?
        let query: String
    }

    private func updateResults() async {
        let catalog = catalog.rails
        let trending = animeOnly ? tmdb.animeTitles : tmdb.homeTrending
        let anime = animeOnly
        let type = kind.harborType
        let selection = selectedRail
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let worker = Task.detached(priority: .userInitiated) {
            let rails = catalog.filter { rail in
                                rail.metas.contains { meta in
                    anime ? (rail.identifiesAnime || HomeView.isAnime(meta)) && meta.matchesAnimeMediaType(type)
                          : meta.type == type
                }
            }
            var ids = Set<String>()
            var results: [MetaNavigation] = []
            func append(_ meta: Meta, from base: String?) {
                guard (anime ? meta.matchesAnimeMediaType(type) : meta.type == type), (needle.isEmpty || meta.name.localizedCaseInsensitiveContains(needle)),
                      ids.insert(meta.id).inserted else { return }
                results.append(MetaNavigation(meta: meta, base: base, source: .home))
            }
            if selection == nil {
                for meta in trending where !Task.isCancelled { append(meta, from: nil) }
            }
            for rail in rails where selection == nil || selection == rail.id {
                if Task.isCancelled { break }
                for meta in rail.metas where !anime || rail.identifiesAnime || HomeView.isAnime(meta) {
                    append(meta, from: rail.base)
                }
            }
            return (rails, results)
        }
        let result = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled else { return }
        rails = result.0
        items = result.1
    }

    @Environment(\.harborTabReselect) private var tabReselect

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                Color.clear.frame(height: 0).id("harbor-tab-start")
                    HarborPageHeader(title: title)
                    HarborSearchField(prompt: title, text: $query)
                    if !rails.isEmpty {
                        Menu {
                            Button { selectedRail = nil } label: {
                                Label(HarborLocalization.text("All"), systemImage: selectedRail == nil ? "checkmark" : "square.grid.2x2")
                            }
                            ForEach(rails) { rail in
                                Button { selectedRail = rail.id } label: {
                                    Label(HarborLocalization.text(rail.title), systemImage: selectedRail == rail.id ? "checkmark" : "film")
                                }
                            }
                        } label: {
                            Label(rails.first(where: { $0.id == selectedRail }).map { HarborLocalization.text($0.title) }
                                  ?? HarborLocalization.text("All"), systemImage: "line.3.horizontal.decrease")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .frame(minHeight: Theme.touchTarget)
                                .harborControlSurface()
                        }
                    }
                    if items.isEmpty {
                        if catalog.isLoading || (animeOnly ? tmdb.isLoadingAnime : tmdb.isLoadingHome) {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 180)
                        } else {
                            ContentUnavailableCompat(icon: "film", title: HarborLocalization.text("No results"), message: "")
                            if animeOnly && query.isEmpty { AnimeSourceActions() }
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 108, maximum: 164), spacing: 12)], spacing: 18) {
                            ForEach(items, id: \.meta.id) { navigation in
                                NavigationLink(value: navigation) {
                                    PosterCard(meta: navigation.meta, width: 106)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("harbor.browser.card.\(kind.harborType).\(navigation.meta.id)")
                            }
                        }
                    }
                }
                .padding(Theme.contentPadding)
            }
            .accessibilityIdentifier("harbor.browser.\(kind.harborType)")
            .scrollDismissesKeyboard(.interactively)
            .task(id: BrowserQuery(
                active: active, catalogRevision: catalog.contentRevision,
                metadataRevision: animeOnly ? tmdb.animeRevision : tmdb.trendingRevision,
                selectedRail: selectedRail, query: query
            )) {
                guard active else { return }
                await updateResults()
            }
            .modifier(HarborTabScrollTop())
            .onChange(of: tabReselect) { _ in if !path.isEmpty { path = NavigationPath() } }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MetaNavigation.self) { DetailView(nav: $0) }
            .task(id: [String(active), settings.apiKey, region, contentLanguage]) {
                guard active else { return }
                let started = ProcessInfo.processInfo.systemUptime
                async let browse: Void = catalog.loadIfNeeded()
                async let trending: Void = loadTrending()
                _ = await (browse, trending)
                if !Task.isCancelled {
                    PerformanceDiagnostics.shared.recordPageData(id: kind.harborType, started: started)
                }
            }
        }
    }
}
