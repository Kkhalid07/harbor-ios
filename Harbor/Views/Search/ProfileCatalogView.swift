import Foundation
import SwiftUI
import UIKit

struct AnimeSourceActions: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                AddonsView()
            } label: {
                Label(HarborLocalization.text("Add or import anime addons"), systemImage: "puzzlepiece.extension")
            }
            NavigationLink {
                TMDBSetupView()
            } label: {
                Label(HarborLocalization.text("Metadata providers"), systemImage: "film")
            }
        }
        .buttonStyle(.bordered)
    }
}

struct AnimeCatalogTab: View {
    @Binding var path: NavigationPath
    @ObservedObject var catalog: HomeViewModel
    let mode: ProfileCatalogView.Mode
    @Environment(\.harborTabActive) private var active

    var body: some View {
        ProfileCatalogView(path: $path, kinds: [.anime], mode: mode, animeRails: catalog.rails, animeRailRevision: catalog.contentRevision)
            .task(id: active) {
                guard active, mode != .library else { return }
                await catalog.loadIfNeeded()
            }
    }
}

struct ProfileCatalogView: View {
    @Binding var path: NavigationPath
    enum Mode { case browse, search, library }

    let kinds: Set<HarborContentKind>
    let mode: Mode
    var animeRails: [Rail] = []
    var animeRailRevision = 0
    @Environment(\.harborTabActive) private var active
    @ObservedObject private var library = LibraryStore.shared
    @State private var query = ""
    @ObservedObject private var tmdb = TMDBCatalogStore.shared
    @ObservedObject private var tmdbSettings = TMDBSettingsStore.shared
    @Environment(\.harborContentLanguage) private var contentLanguage
    @Environment(\.harborCatalogRegion) private var region
    @State private var entries: [Entry] = []
    @State private var displayed: [Entry] = []
    @State private var entryRevision = 0
    @State private var loading = true

    private struct ProjectionKey: Equatable {
        let active: Bool
        let entries: Int
        let animeRails: Int
        let metadata: Int
        let library: Int
        let query: String
    }

    private struct Entry: Identifiable, Hashable, Sendable {
        let meta: Meta
        let base: String?
        var id: String { [meta.type, meta.id, base ?? ""].joined(separator: "|") }
    }

    @Environment(\.harborTabReselect) private var tabReselect

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Color.clear.frame(height: 0).id("harbor-tab-start")
                if mode != .library {
                    HarborSearchField(prompt: HarborLocalization.text("Search"), text: $query)
                        .listRowBackground(Color.clear)
                }
                if mode == .browse {
                    HarborProfileButton()
                }
                if loading && mode != .library {
                    ProgressView()
                }

                if displayed.isEmpty && !loading {
                    Text(HarborLocalization.text("No catalogs"))
                    if kinds == [.anime], mode != .library, query.isEmpty { AnimeSourceActions() }
                }
                ForEach(displayed) { entry in
                    NavigationLink(value: entry) {
                        HStack {
                            HarborArtwork(url: entry.meta.poster.flatMap(URL.init(string:)), pointLimit: 65) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() }
                                else { Image(systemName: "rectangle.stack") }
                            }
                            .frame(width: 40, height: 56)
                            .clipped()
                            Text(entry.meta.name)
                        }
                    }
                }
            }
            .modifier(HarborTabScrollTop())
            .onChange(of: tabReselect) { _ in if !path.isEmpty { path = NavigationPath() } }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(HarborLocalization.text(mode == .library ? "Library" : "Discover"))
            .scrollDismissesKeyboard(.interactively)
            .navigationDestination(for: Entry.self) { destination(for: $0) }
            .task(id: ProjectionKey(
                active: active, entries: entryRevision, animeRails: animeRailRevision,
                metadata: tmdb.animeRevision, library: mode == .library ? library.revision : 0, query: query
            )) {
                guard active else { return }
                await updateProjection()
            }
            .task(id: [String(active), tmdbSettings.apiKey, region, contentLanguage]) {
                if active, mode != .library, kinds.contains(.anime) {
                    await tmdb.loadAnime(apiKey: tmdbSettings.apiKey, region: region)
                }
            }
            .task(id: [String(active), query]) {
                guard active else { return }
                if mode == .browse { PerformanceDiagnostics.shared.markHomeVisible() }
                let started = ProcessInfo.processInfo.systemUptime
                await load()
                guard !Task.isCancelled, query.isEmpty else { return }
                let key = mode == .library ? "library" : mode == .search ? "discover" : "profile-home"
                PerformanceDiagnostics.shared.recordPageData(id: key, started: started)
            }
            .refreshable { await load() }
        }
    }

    @ViewBuilder
    private func destination(for entry: Entry) -> some View {
        let meta = entry.meta
        switch meta.type.lowercased() {
        case "tv", "channel":
            StreamsSheet(target: StreamTarget(metaId: meta.id, type: meta.type, title: meta.name,
                                            videoId: nil, base: entry.base, metaName: meta.name,
                                            poster: meta.poster, background: meta.background))
        case "manga", "book", "comic":
            ProfileReaderView(meta: meta, base: entry.base)
        default:
            DetailView(nav: MetaNavigation(meta: meta, base: entry.base))
        }
    }

    private func updateProjection() async {
        let isLibrary = mode == .library
        let items = isLibrary ? library.items : []
        let anime = kinds.contains(.anime)
        let kinds = self.kinds
        let rails = animeRails
        let source = entries
        let metadata = anime ? tmdb.animeTitles : []
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let worker = Task.detached(priority: .userInitiated) {
            let confirmed = rails.flatMap { rail in
                rail.metas.filter { rail.identifiesAnime || HomeView.isAnime($0) }.map { Entry(meta: $0, base: rail.base) }
            }
            if isLibrary {
                let known = Set(confirmed.map(\.meta) + metadata)
                return Array(items.lazy.filter { $0.isBookmarked || $0.isContinueWatching }
                    .map { $0.asMeta() }
                    .filter { meta in
                        Self.acceptsType(meta.type, kinds: kinds)
                            || (anime && (HomeView.isAnime(meta) || known.contains(meta)))
                    }
                    .map { Entry(meta: $0, base: nil) })
            }
            if !anime { return source }
            var existing = Set(source.map { $0.meta.type + "|" + $0.meta.id })
            let fallback = (confirmed + metadata.map { Entry(meta: $0, base: nil) }).filter {
                !Task.isCancelled && (term.isEmpty || $0.meta.name.localizedCaseInsensitiveContains(term))
                    && existing.insert($0.meta.type + "|" + $0.meta.id).inserted
            }
            return source + fallback
        }
        let snapshot = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled else { return }
        displayed = snapshot
    }

    private func admits(_ meta: Meta) -> Bool {
        if kinds.contains(.anime), tmdb.animeTitles.contains(meta) { return true }
        if Self.acceptsType(meta.type, kinds: kinds) { return true }
        if kinds.contains(.anime), animeRails.contains(where: { rail in
            rail.identifiesAnime && rail.metas.contains(meta)
        }) { return true }
        return kinds.contains(.anime) && meta.genres?.contains(where: { $0.lowercased() == "anime" }) == true
    }

    private nonisolated static func acceptsType(_ type: String, kinds: Set<HarborContentKind>) -> Bool {
        switch type.lowercased() {
        case "tv", "channel": return kinds.contains(.live)
        case "manga", "book", "comic": return kinds.contains(.reading)
        case "anime": return kinds.contains(.anime)
        case "movie", "series": return kinds.contains(.cinema)
        default: return false
        }
    }

    private func load() async {
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        let auth = AuthStore.shared
        let generation = auth.generation
        if mode == .library {
            if let key = auth.authKey { await library.refresh(authKey: key) }
            return
        }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !term.isEmpty { try? await Task.sleep(nanoseconds: 300_000_000) }
        guard !Task.isCancelled else { return }
        #if DEBUG
        if HarborFixture.usesNavigationData { return }
        #endif
        if kinds == [.anime], term.isEmpty { return }
        let addons = await CatalogStore.shared.gatherAddons(authKey: auth.authKey)
        var result: [Entry] = []
        var seen = Set<String>()
        for addon in addons {
            for catalog in addon.manifest.catalogs ?? [] {
                guard !Task.isCancelled, auth.generation == generation else { return }
                let animeCatalog = kinds.contains(.anime)
                    && (catalog.declaresAnime || catalog.animeGenreOption != nil
                        || ["movie", "series"].contains(catalog.type.lowercased()))
                guard Self.acceptsType(catalog.type, kinds: kinds) || animeCatalog else { continue }
                let extras = catalog.extra ?? []
                if !term.isEmpty && !extras.contains(where: { $0.name == "search" }) { continue }
                var options = term.isEmpty ? [:] : ["search": term]
                if kinds.contains(.anime), !kinds.contains(.cinema), let genre = catalog.animeGenreOption {
                    options["genre"] = genre
                }
                let declaredAnime = kinds.contains(.anime) && (catalog.declaresAnime || options["genre"] != nil)
                guard !extras.contains(where: { $0.isRequired == true && options[$0.name] == nil }) else { continue }
                let base = AddonClient.baseURL(for: addon.transportUrl)
                let values = (try? await AddonClient.shared.catalogPage(base: base, type: catalog.type,
                                                                      id: catalog.id, extras: options)) ?? []
                result += values.filter { (admits($0) || declaredAnime) && seen.insert($0.type + "|" + $0.id).inserted }
                    .map { Entry(meta: $0, base: base) }
                if result.count >= 120 { break }
            }
            if result.count >= 120 { break }
        }
        guard !Task.isCancelled, auth.generation == generation else { return }
        entries = Array(result.prefix(120))
        entryRevision &+= 1
    }
}

private struct ProfileReaderView: View {
    let meta: Meta
    let base: String?
    @StateObject private var engine = StreamEngine()
    @State private var chapter: MetaVideo?
    @State private var selectedDocument: URL?
    @State private var restored = false
    @ObservedObject private var library = LibraryStore.shared
    @State private var document: Document?
    @State private var unavailable = false
    @ScaledMetric(relativeTo: .body) private var textSize = 17.0
    @State private var horizontal = false
    @State private var rightToLeft = false
    @State private var zoom: CGFloat = 1
    @State private var textScale = 1.0

    private enum Document { case text(String), image(UIImage) }

    private var chapterKey: String {
        HarborProfiles.scoped("harbor.reader." + (AuthStore.shared.user?.id ?? "unverified") + "." + meta.type + "." + meta.id)
    }

    var body: some View {
        ScrollView(horizontal ? .horizontal : .vertical) {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(meta.videos ?? []) { video in
                    Button(video.displayTitle) {
                        selectedDocument = nil
                        chapter = video
                        document = nil
                        unavailable = false
                        UserDefaults.standard.set(video.id, forKey: chapterKey)
                    }
                }
                if engine.isLoading { ProgressView() }
                ForEach(engine.streams.filter(\.playable)) { entry in
                    if let request = try? StreamPlaybackRequest.resolve(entry.raw).get() {
                        Button(entry.raw.addonName ?? HarborLocalization.text("Addon")) {
                            selectedDocument = request.url
                        }
                    }
                }
                switch document {
                case .text(let text):
                    Text(text).font(.system(size: textSize * textScale))
                        .frame(idealWidth: horizontal ? 320 : nil)
                case .image(let image):
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(idealWidth: 340 * zoom)
                        .scaleEffect(zoom, anchor: .top)
                        .gesture(MagnificationGesture().onChanged { zoom = min(max($0, 1), 3) })
                case nil:
                    if unavailable { Text(HarborLocalization.text("Unsupported chapter format")) }
                }
            }
            .padding()
        }
        .background(Theme.background)
        .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
        .navigationTitle(meta.name)
        .toolbar {
            Menu {
                Toggle(HarborLocalization.text("Horizontal reading"), isOn: $horizontal)
                Toggle(HarborLocalization.text("Read right to left"), isOn: $rightToLeft)
                if case .text = document {
                    Button(HarborLocalization.text("Larger text")) { textScale = min(2, textScale + 0.15) }
                    Button(HarborLocalization.text("Smaller text")) { textScale = max(0.8, textScale - 0.15) }
                }
            } label: {
                Label(HarborLocalization.text("Reader options"), systemImage: "textformat.size")
            }
            Button {
                guard let key = AuthStore.shared.authKey else { return }
                Task { await library.toggleBookmark(authKey: key, meta: meta) }
            } label: {
                Image(systemName: library.item(id: meta.id)?.isBookmarked == true ? "bookmark.fill" : "bookmark")
            }
            .accessibilityLabel(HarborLocalization.text("Library"))
        }
        .onAppear {
            guard !restored else { return }
            restored = true
            let stored = UserDefaults.standard.string(forKey: chapterKey)
            chapter = meta.videos?.first { $0.id == stored }
        }
        .task(id: selectedDocument) {
            guard let selectedDocument else { return }
            await open(selectedDocument)
        }
        .task(id: chapter?.id) {
            await engine.load(target: StreamTarget(metaId: meta.id, type: meta.type, title: meta.name,
                                                  videoId: chapter?.id, base: base, metaName: meta.name,
                                                  poster: meta.poster, background: meta.background))
        }
    }

    private func open(_ url: URL) async {
        unavailable = false
        do {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            let (bytes, response) = try await session.bytes(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let type = response.mimeType, ["text/plain", "image/jpeg", "image/png"].contains(type)
            else { throw URLError(.cannotDecodeContentData) }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 8 * 1024 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
                data.append(byte)
            }
            guard !Task.isCancelled else { return }
            if type == "text/plain", let text = String(data: data, encoding: .utf8) { document = .text(text) }
            else if type != "text/plain", let image = UIImage(data: data) { document = .image(image) }
            else { throw URLError(.cannotDecodeContentData) }
        } catch {
            if !Task.isCancelled { unavailable = true }
        }
    }
}