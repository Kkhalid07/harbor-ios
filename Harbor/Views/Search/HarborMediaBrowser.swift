import SwiftUI

struct HarborMediaBrowser: View {
    @ObservedObject var catalog: HomeViewModel
    let kind: TMDBMediaKind
    var animeOnly = false
    @ObservedObject private var tmdb = TMDBCatalogStore.shared
    @ObservedObject private var settings = TMDBSettingsStore.shared
    @AppStorage(HarborProfiles.scoped("harbor.region")) private var region = "US"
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

    private var rails: [Rail] {
        catalog.rails.filter { rail in
            rail.metas.contains { $0.type == kind.harborType && (!animeOnly || rail.identifiesAnime || HomeView.isAnime($0)) }
        }
    }

    private var items: [MetaNavigation] {
        var ids = Set<String>()
        let trending = selectedRail == nil
            ? (animeOnly ? tmdb.animeTitles : tmdb.homeTrending).map { MetaNavigation(meta: $0, base: nil, source: .home) }
            : []
        let local = rails.filter { selectedRail == nil || selectedRail == $0.id }.flatMap { rail in
            rail.metas.filter { !animeOnly || rail.identifiesAnime || HomeView.isAnime($0) }
                .map { MetaNavigation(meta: $0, base: rail.base, source: .home) }
        }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trending + local).filter {
            $0.meta.type == kind.harborType &&
                (needle.isEmpty || $0.meta.name.localizedCaseInsensitiveContains(needle)) &&
                ids.insert($0.meta.id).inserted
        }
    }

    @Environment(\.harborTabReselect) private var tabReselect
    @State private var path = NavigationPath()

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
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 108, maximum: 164), spacing: 12)], spacing: 18) {
                            ForEach(items, id: \.meta.id) { navigation in
                                NavigationLink(value: navigation) {
                                    PosterCard(meta: navigation.meta, width: 106)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(Theme.contentPadding)
            }
            .scrollDismissesKeyboard(.interactively)
            .modifier(HarborTabScrollTop())
            .onChange(of: tabReselect) { _ in if !path.isEmpty { path = NavigationPath() } }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MetaNavigation.self) { DetailView(nav: $0) }
            .task(id: [String(active), settings.apiKey, region]) {
                guard active else { return }
                async let browse: Void = catalog.loadIfNeeded()
                async let trending: Void = loadTrending()
                _ = await (browse, trending)
            }
        }
    }
}
