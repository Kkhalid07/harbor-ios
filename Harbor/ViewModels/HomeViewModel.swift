import Combine
import Foundation

@MainActor
final class HomeViewModel: ObservableObject {
    @Published private(set) var rails: [Rail] = [] {
        didSet { contentRevision &+= 1 }
    }
    private(set) var contentRevision = 0
    @Published private(set) var isLoading = false

    private let animeOnly: Bool

    init(animeOnly: Bool = false) {
        self.animeOnly = animeOnly
        PerformanceDiagnostics.shared.noteHomeModelInitialization()
        #if DEBUG
        if HarborFixture.usesNavigationData {
            rails = HarborFixture.navigationRails(anime: animeOnly)
            loadedOnce = true
        } else if HarborFixture.usesGalleryData {
            rails = HarborFixture.galleryRails()
            loadedOnce = true
        }
        #endif
    }

    private var loadedOnce = false
    private var requestID = UUID()

    func loadIfNeeded() async {
        guard !loadedOnce, !isLoading else { return }
        await load()
    }

    func load(forceAddonRefresh: Bool = false) async {
        #if DEBUG
        if HarborFixture.usesNavigationData {
            rails = HarborFixture.navigationRails(anime: animeOnly)
            loadedOnce = true
        } else if HarborFixture.usesGalleryData || HarborFixture.usesNavigationData { return }
        #endif
        let requestID = UUID()
        self.requestID = requestID
        isLoading = true
        defer {
            if self.requestID == requestID {
                isLoading = false
                loadedOnce = !Task.isCancelled && !rails.isEmpty
            }
        }

        let addons = await CatalogStore.shared.gatherAddons(
            authKey: AuthStore.shared.authKey,
            force: forceAddonRefresh
        )
        let built = CatalogStore.shared.buildRails(from: addons, maxRails: 10, animeOnly: animeOnly)
        guard !built.isEmpty else { return }

        var pages = Array(repeating: [Meta](), count: built.count)
        var publishedInitialRail = false
        await withTaskGroup(of: (Int, [Meta]).self) { group in
            func enqueue(_ index: Int, _ rail: Rail, in group: inout TaskGroup<(Int, [Meta])>) {
                group.addTask {
                    let metas = try? await AddonClient.shared.catalogPage(
                        base: rail.base,
                        type: rail.type,
                        id: rail.catalogId,
                        extras: rail.extras ?? [:]
                    )
                    return (index, metas ?? [])
                }
            }
            var pending = built.enumerated().makeIterator()
            for _ in 0..<min(4, built.count) {
                if let (index, rail) = pending.next() { enqueue(index, rail, in: &group) }
            }
            while let (index, metas) = await group.next() {
                guard !Task.isCancelled, self.requestID == requestID else { group.cancelAll(); return }
                if let (next, rail) = pending.next() { enqueue(next, rail, in: &group) }
                guard index < pages.count else { continue }
                pages[index] = Array(metas.prefix(24))
                if rails.isEmpty, !publishedInitialRail,
                   (animeOnly ? built[index].identifiesAnime : built[index].base == AddonClient.cinemetaBase),
                   !pages[index].isEmpty {
                    var firstRail = built[index]
                    firstRail.metas = pages[index]
                    rails = [firstRail]
                    publishedInitialRail = true
                }
            }
        }

        let loaded = built.enumerated().compactMap { index, rail -> Rail? in
            guard !pages[index].isEmpty else { return nil }
            var populated = rail
            populated.metas = pages[index]
            return populated
        }
        guard !Task.isCancelled, self.requestID == requestID else { return }
        // Keep the last good catalog snapshot if a refresh temporarily fails.
        guard !loaded.isEmpty else { return }
        rails = loaded
    }
}
