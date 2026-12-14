import Combine
import Foundation

@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var items: [LibraryItem] = [] {
        didSet { rebuildIndexes() }
    }
    @Published private(set) var revision = 0
    @Published private(set) var isLoading = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var errorMessage: String?

    private var loadedKey: String?
    private var metadataTask: Task<Void, Never>?
    private var itemsById: [String: LibraryItem] = [:]
    private var continueWatchingCache: [LibraryItem] = []
    private var watchlistCache: [LibraryItem] = []

    private init() {}

    func reset() {
        loadedKey = nil
        metadataTask?.cancel()
        metadataTask = nil
        items = []
        isLoading = false
        lastSync = nil
        errorMessage = nil
    }

    // MARK: - Queries

    var continueWatching: [LibraryItem] {
        continueWatchingCache
    }

    var watchlist: [LibraryItem] {
        watchlistCache
    }

    func item(id: String) -> LibraryItem? {
        itemsById[id]
    }

    private func rebuildIndexes() {
        revision &+= 1
        itemsById = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let visible = LibraryItem.newestFirst(items.filter { $0.isContinueWatching || $0.isInWatchlist })
        continueWatchingCache = visible.filter(\.isContinueWatching)
        watchlistCache = visible.filter(\.isInWatchlist)
    }

    // MARK: - Sync

    private var localLibraryKey: String {
        let account = AuthStore.shared.user?.id ?? "unverified"
        return HarborProfiles.scoped("harbor.local-library.v1." + account)
    }

    private func openLocalLibrary() -> String {
        let key = localLibraryKey
        if loadedKey != key {
            loadedKey = key
            items = UserDefaults.standard.data(forKey: key).flatMap {
                try? JSONDecoder().decode([LibraryItem].self, from: $0)
            } ?? []
        }
        return key
    }

    private func persist(_ entries: [LibraryItem], key: String) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: key)
        items = entries
    }

    func refresh(authKey: String, force: Bool = false) async {
        guard !Task.isCancelled, AuthStore.shared.authKey == authKey, AuthStore.shared.user != nil else { return }
        let key = localLibraryKey
        let openingGeneration = AuthStore.shared.generation
        if loadedKey != key {
            let worker = Task.detached(priority: .userInitiated) {
                UserDefaults.standard.data(forKey: key).flatMap {
                    try? JSONDecoder().decode([LibraryItem].self, from: $0)
                } ?? []
            }
            let snapshot = await worker.value
            guard !Task.isCancelled, AuthStore.shared.generation == openingGeneration else { return }
            // A mutation or another refresh may already have opened and updated this library.
            if loadedKey != key {
                loadedKey = key
                items = snapshot
            }
        }
        let profile = HarborProfiles.shared.activeID
        let importKey = key + ".imported"
        if UserDefaults.standard.bool(forKey: importKey) || isLoading {
            return
        }
        guard let sourceKey = profile == HarborProfile.primaryID ? authKey : AuthStore.shared.legacySession(for: profile) else { return }
        let generation = AuthStore.shared.generation
        isLoading = true
        defer { if AuthStore.shared.generation == generation { isLoading = false } }
        do {
            let response: LossyArray<LibraryItem> = try await AuthStore.shared.withProfileRequest {
                try await StremioAPI.shared.call("datastoreGet", body: [
                    "authKey": sourceKey, "collection": "libraryItem", "ids": [], "all": true
                ])
            }
            guard !Task.isCancelled, AuthStore.shared.generation == generation, loadedKey == key else { return }
            let localIDs = Set(items.map(\.id))
            persist(items + response.elements.filter { !localIDs.contains($0.id) }, key: key)
            UserDefaults.standard.set(true, forKey: importKey)
            errorMessage = nil
            lastSync = Date()
            scheduleMetadataEnrichment(authKey: authKey)
        } catch {
            if !Task.isCancelled, AuthStore.shared.generation == generation {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func scheduleMetadataEnrichment(authKey: String) {
        metadataTask?.cancel()

        var seen = Set<String>()
        let prioritized = continueWatching + watchlist + items
        let candidates = prioritized.filter { item in
            guard seen.insert("\(item.id)|\(item.type)").inserted,
                  item.id.hasPrefix("tt") else { return false }
            return item.artworkURLs.count < 2 || item.name.isEmpty
        }
        .prefix(60)

        guard !candidates.isEmpty else { return }
        let requests = candidates.map { (id: $0.id, type: $0.type == "series" ? "series" : "movie") }
        metadataTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.enrichMetadata(authKey: authKey, requests: requests)
        }
    }

    private func enrichMetadata(
        authKey: String,
        requests: [(id: String, type: String)]
    ) async {
        let generation = AuthStore.shared.generation
        var details: [(String, String, Meta)] = []
        await withTaskGroup(of: (String, String, Meta?).self) { group in
            func enqueue(_ request: (id: String, type: String), in group: inout TaskGroup<(String, String, Meta?)>) {
                group.addTask {
                    let meta = try? await AddonClient.shared.metaDetail(
                        base: nil,
                        type: request.type,
                        id: request.id
                    )
                    return (request.id, request.type, meta)
                }
            }
            var pending = requests.makeIterator()
            for _ in 0..<min(4, requests.count) {
                if let request = pending.next() { enqueue(request, in: &group) }
            }
            while let (id, type, meta) = await group.next() {
                guard !Task.isCancelled else { group.cancelAll(); return }
                if let meta { details.append((id, type, meta)) }
                if let request = pending.next() { enqueue(request, in: &group) }
            }
        }

        guard !Task.isCancelled, AuthStore.shared.authKey == authKey,
              AuthStore.shared.generation == generation else { return }
        var updated = items
        var changed = false
        for (id, type, meta) in details {
            guard let index = updated.firstIndex(where: {
                $0.id == id && ($0.type == "series" ? "series" : "movie") == type
            }) else { continue }
            if updated[index].name.isEmpty, !meta.name.isEmpty {
                updated[index].name = meta.name
                changed = true
            }
            if updated[index].poster?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false, let poster = meta.poster {
                updated[index].poster = poster
                changed = true
            }
            if updated[index].background?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false, let background = meta.background {
                updated[index].background = background
                changed = true
            }
        }
        if changed, let loadedKey { persist(updated, key: loadedKey) }
    }

    // MARK: - Mutations

    func saveProgress(
        authKey: String,
        target: StreamTarget,
        offset: Double,
        duration: Double
    ) async {
        await mutate(authKey: authKey, id: target.metaId) { item in
            item.updatePlaybackProgress(from: target, offset: offset, duration: duration)
        }
    }

    /// Flags an episode/movie as fully watched.
    func markWatched(authKey: String, target: StreamTarget) async {
        await mutate(authKey: authKey, id: target.metaId) { item in
            item.markPlaybackWatched(from: target)
        }
    }

    func toggleBookmark(authKey: String, meta: Meta) async {
        let existing = item(id: meta.id)
        let shouldRemove = existing?.isBookmarked ?? false
        await mutate(authKey: authKey, id: meta.id) { item in
            item.setBookmarkRemoved(shouldRemove, metadata: meta)
        }
    }

    func removeContinueWatching(authKey: String, id: String) async {
        await mutate(authKey: authKey, id: id) { item in
            item.removeFromContinueWatching()
        }
    }

    private func mutate(authKey: String, id: String, change: (inout LibraryItem) -> Void) async {
        guard !Task.isCancelled, AuthStore.shared.authKey == authKey, AuthStore.shared.user != nil else { return }
        let key = openLocalLibrary()
        let now = HarborDate.timestamp()
        let target = item(id: id)
        var item = target ?? LibraryItem(
            id: id,
            type: "movie",
            name: "",
            poster: nil,
            background: nil,
            posterShape: "poster",
            removed: false,
            temp: true,
            ctime: now,
            mtime: now,
            state: nil,
            behaviorHints: LibraryBehaviorHints()
        )

        change(&item)
        item.mtime = now
        if item.ctime == nil { item.ctime = now }
        if item.behaviorHints == nil { item.behaviorHints = LibraryBehaviorHints() }
        if item.posterShape == nil { item.posterShape = "poster" }

        var updated = items
        if let index = updated.firstIndex(where: { $0.id == id }) {
            updated[index] = item
        } else {
            updated.append(item)
        }
        persist(updated, key: key)
    }
}
