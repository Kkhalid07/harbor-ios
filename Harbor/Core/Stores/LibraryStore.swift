import Combine
import Foundation

@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var items: [LibraryItem] = [] {
        didSet { rebuildIndexes() }
    }
    @Published private(set) var isLoading = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var errorMessage: String?

    private var mutationTasks: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    private var metadataTask: Task<Void, Never>?
    private var itemsById: [String: LibraryItem] = [:]
    private var continueWatchingCache: [LibraryItem] = []
    private var watchlistCache: [LibraryItem] = []

    private init() {}

    func reset() {
        mutationTasks.values.forEach { $0.task.cancel() }
        metadataTask?.cancel()
        metadataTask = nil
        mutationTasks = [:]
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
        itemsById = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        continueWatchingCache = items
            .filter(\.isContinueWatching)
            .sorted { $0.sortTimestamp > $1.sortTimestamp }
        watchlistCache = items
            .filter(\.isInWatchlist)
            .sorted { $0.sortTimestamp > $1.sortTimestamp }
    }

    // MARK: - Sync

    func refresh(authKey: String, force: Bool = false) async {
        guard AuthStore.shared.authKey == authKey, !Task.isCancelled, !isLoading else { return }
        let generation = AuthStore.shared.generation
        if !force, let lastSync, Date().timeIntervalSince(lastSync) < 60 { return }
        isLoading = true
        errorMessage = nil
        defer {
            if AuthStore.shared.generation == generation { isLoading = false }
        }

        do {
            // This is Stremio's full-library pull contract. datastoreMeta
            // returns heterogeneous [id, millisecondTimestamp] tuples and is
            // intended for clients that maintain their own incremental cache.
            let response: LossyArray<LibraryItem> = try await AuthStore.shared.withProfileRequest {
                try await StremioAPI.shared.call(
                    "datastoreGet",
                    body: [
                        "authKey": authKey,
                        "collection": "libraryItem",
                        "ids": [],
                        "all": true,
                    ]
                )
            }
            guard !Task.isCancelled, AuthStore.shared.generation == generation else { return }
            items = response.elements
            lastSync = Date()
            scheduleMetadataEnrichment(authKey: authKey)
        } catch {
            // Keep stale data and allow the next refresh to retry immediately.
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
        var details: [(String, String, Meta)] = []
        await withTaskGroup(of: (String, String, Meta?).self) { group in
            for request in requests {
                group.addTask {
                    let meta = try? await AddonClient.shared.metaDetail(
                        base: nil,
                        type: request.type,
                        id: request.id
                    )
                    return (request.id, request.type, meta)
                }
            }
            for await (id, type, meta) in group {
                if let meta { details.append((id, type, meta)) }
            }
        }

        guard !Task.isCancelled, AuthStore.shared.authKey == authKey else { return }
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
        if changed { items = updated }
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

    /// Fetch-or-create the cloud item, apply mutation, persist via datastorePut,
    /// and update local cache optimistically.
    private func mutate(
        authKey: String,
        id: String,
        change: @escaping (inout LibraryItem) -> Void
    ) async {
        guard !Task.isCancelled, AuthStore.shared.authKey == authKey else { return }
        let generation = AuthStore.shared.generation
        let previous = mutationTasks[id]?.task
        let token = UUID()
        let task = Task { @MainActor in
            await previous?.value
            guard !Task.isCancelled, AuthStore.shared.generation == generation else { return }
            await performMutation(authKey: authKey, id: id, change: change)
        }
        mutationTasks[id] = (token, task)
        await task.value
        if mutationTasks[id]?.token == token {
            mutationTasks[id] = nil
        }
    }

    private func performMutation(
        authKey: String,
        id: String,
        change: @escaping (inout LibraryItem) -> Void
    ) async {
        guard !Task.isCancelled, AuthStore.shared.authKey == authKey else { return }
        let generation = AuthStore.shared.generation
        let now = HarborDate.timestamp()
        var target = item(id: id)

        if target == nil {
            // Pull from cloud before creating fresh (another device may have it).
            let remote: LossyArray<LibraryItem>? = try? await AuthStore.shared.withProfileRequest {
                try await StremioAPI.shared.call(
                    "datastoreGet",
                    body: ["authKey": authKey, "collection": "libraryItem", "ids": [id], "all": false]
                )
            }
            target = remote?.elements.first
        }

        guard !Task.isCancelled, AuthStore.shared.generation == generation else { return }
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

        do {
            // JSONSerialization cannot encode an arbitrary Codable struct
            // embedded in [String: Any], so bridge it through JSONEncoder.
            let object = try JSONObject.encode(item)
            try await AuthStore.shared.withProfileRequest {
                try await StremioAPI.shared.callIgnoringResult(
                    "datastorePut",
                    body: [
                        "authKey": authKey,
                        "collection": "libraryItem",
                        "changes": [object],
                    ]
                )
            }

            guard !Task.isCancelled, AuthStore.shared.generation == generation else { return }
            errorMessage = nil
            if let index = items.firstIndex(where: { $0.id == id }) {
                items[index] = item
            } else {
                items.append(item)
            }
        } catch {
            // Do not claim a local success when the cloud write failed.
            if !Task.isCancelled, AuthStore.shared.generation == generation {
                errorMessage = error.localizedDescription
            }
        }
    }
}
