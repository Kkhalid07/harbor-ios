import Combine
import Foundation

@MainActor
final class AddonManager: ObservableObject {
    static let shared = AddonManager()

    /// The local profile collection (no synthesized Cinemeta).
    @Published private(set) var cloudAddons: [Addon] = []
    @Published private(set) var isLoading = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var errorMessage: String?

    private init() {}

    private struct LocalCollection: Codable {
        var addons: [Addon]
        var disabled: Set<String> = []
    }

    @Published private(set) var disabledIDs: Set<String> = []

    private func key(for profile: UUID) -> String? {
        guard let account = AuthStore.shared.user?.id else { return nil }
        return HarborProfiles.scoped("harbor.local-addons.v1." + account, for: profile)
    }

    private func collection(for profile: UUID) -> LocalCollection? {
        guard let key = key(for: profile), let data = Keychain.data(for: key) else { return nil }
        return try? JSONDecoder().decode(LocalCollection.self, from: data)
    }

    private func save(_ collection: LocalCollection, for profile: UUID, invalidate: Bool = true) throws {
        guard let key = key(for: profile), let data = try? JSONEncoder().encode(collection),
              Keychain.set(data, for: key) else { throw CocoaError(.fileWriteUnknown) }
        if profile == HarborProfiles.shared.activeID {
            cloudAddons = collection.addons
            disabledIDs = collection.disabled
            if invalidate { CatalogStore.shared.invalidate() }
        }
    }

    var enabledAddons: [Addon] { cloudAddons.filter { !disabledIDs.contains($0.id) } }

    func addons(in profile: UUID) -> [Addon] { collection(for: profile)?.addons ?? [] }

    func copyAddons(from source: UUID, to destination: UUID, ids: Set<String>) throws {
        let selected = addons(in: source).filter { ids.contains($0.id) }
        var destinationCollection = collection(for: destination) ?? LocalCollection(addons: [])
        let existing = Set(destinationCollection.addons.map(\.id))
        destinationCollection.addons += selected.filter { !existing.contains($0.id) }
        try save(destinationCollection, for: destination)
    }

    func importMainAddons(into profile: UUID, authKey: String) async throws {
        let generation = AuthStore.shared.generation
        let incoming = try await AuthStore.shared.withProfileRequest {
            try await AddonClient.shared.addonCollection(authKey: authKey)
        }
        guard !Task.isCancelled, AuthStore.shared.generation == generation,
              AuthStore.shared.authKey == authKey else { throw CancellationError() }
        var destination = collection(for: profile) ?? LocalCollection(addons: [])
        let existing = Set(destination.addons.map(\.id))
        destination.addons += incoming.filter { !existing.contains($0.id) }
        try save(destination, for: profile)
    }

    func setEnabled(_ enabled: Bool, for addon: Addon) {
        var disabled = disabledIDs
        if enabled { disabled.remove(addon.id) } else { disabled.insert(addon.id) }
        do { try save(LocalCollection(addons: cloudAddons, disabled: disabled), for: HarborProfiles.shared.activeID) }
        catch { errorMessage = error.localizedDescription }
    }

    func setOrder(_ addons: [Addon]) {
        do { try save(LocalCollection(addons: addons, disabled: disabledIDs), for: HarborProfiles.shared.activeID) }
        catch { errorMessage = error.localizedDescription }
    }

    var syncedStreamAddons: [Addon] {
        enabledAddons.filter { $0.manifest.advertises(resource: "stream") }
    }

    var syncedSubtitleAddons: [Addon] {
        enabledAddons.filter { $0.manifest.advertises(resource: "subtitles") }
    }

    func hasEmbeddedDebridConfiguration(_ addon: Addon) -> Bool {
        let transport = (addon.transportUrl.removingPercentEncoding ?? addon.transportUrl).lowercased()
        return DebridProvider.allCases.contains { transport.contains("\($0.queryName)=") }
    }

    func reset() {
        cloudAddons = []
        disabledIDs = []
        isLoading = false
        statusMessage = nil
        errorMessage = nil
    }

    func reload(authKey: String) async {
        guard !Task.isCancelled, AuthStore.shared.authKey == authKey, !isLoading else { return }
        let profile = HarborProfiles.shared.activeID
        if let saved = collection(for: profile) {
            cloudAddons = saved.addons
            disabledIDs = saved.disabled
            return
        }
        let sourceKey = profile == HarborProfile.primaryID ? authKey : AuthStore.shared.legacySession(for: profile)
        guard let sourceKey else { return }
        let generation = AuthStore.shared.generation
        isLoading = true
        defer { if AuthStore.shared.generation == generation { isLoading = false } }
        do {
            let loaded = try await AuthStore.shared.withProfileRequest {
                try await AddonClient.shared.addonCollection(authKey: sourceKey)
            }
            guard !Task.isCancelled, AuthStore.shared.generation == generation,
                  collection(for: profile) == nil else { return }
            try save(LocalCollection(addons: loaded), for: profile, invalidate: false)
        } catch {
            if !Task.isCancelled, AuthStore.shared.generation == generation { errorMessage = error.localizedDescription }
        }
    }

    func remove(authKey: String, addon: Addon) async {
        guard !Task.isCancelled, AuthStore.shared.authKey == authKey else { return }
        do {
            try save(LocalCollection(addons: cloudAddons.filter { $0.id != addon.id },
                                     disabled: disabledIDs.subtracting([addon.id])), for: HarborProfiles.shared.activeID)
            statusMessage = HarborLocalization.text("Removed %@", addon.displayName)
        } catch { errorMessage = error.localizedDescription }
    }

    func installFromURL(authKey: String, rawURL: String) async -> Bool {
        guard !Task.isCancelled, AuthStore.shared.authKey == authKey else { return false }
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: trimmed),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              parsed.host != nil
        else {
            errorMessage = HarborLocalization.text("Enter a full manifest URL (https://…)")
            return false
        }
        guard let transportURL = try? AddonClient.manifestURL(for: trimmed).absoluteString else {
            errorMessage = HarborLocalization.text("The addon URL is invalid. Use a full HTTP or HTTPS manifest URL.")
            return false
        }
        return await install(
            authKey: authKey,
            transportURL: transportURL,
            replacing: {
                AddonClient.baseURL(for: $0.transportUrl) == AddonClient.baseURL(for: transportURL)
            },
            successMessage: { HarborLocalization.text("Installed %@", $0.name) },
            errorPrefix: HarborLocalization.text("Could not install addon")
        )
    }

    func installTorrentio(authKey: String) async -> Bool {
        guard !Task.isCancelled, AuthStore.shared.authKey == authKey else { return false }
        let configParts = DebridProvider.allCases.compactMap { provider -> String? in
            guard let key = DebridProvider.loadKey(provider), !key.isEmpty else { return nil }
            return "\(provider.queryName)=\(key.trimmingCharacters(in: .whitespaces))"
        }
        let base = "https://torrentio.strem.fun"
        let transportUrl = configParts.isEmpty ? base + "/manifest.json" : base + "/" + configParts.joined(separator: "|") + "/manifest.json"

        return await install(
            authKey: authKey,
            transportURL: transportUrl,
            replacing: { $0.transportUrl.lowercased().contains("torrentio.strem.fun") },
            successMessage: { _ in
                configParts.isEmpty
                    ? HarborLocalization.text("Installed Torrentio (no debrid keys)")
                    : HarborLocalization.text("Installed Torrentio with %@ debrid key(s)", configParts.count)
            },
            errorPrefix: HarborLocalization.text("Torrentio install failed")
        )
    }

    func isRemovable(_ addon: Addon) -> Bool {
        cloudAddons.contains { $0.id == addon.id }
    }

    private func install(
        authKey: String,
        transportURL: String,
        replacing shouldReplace: (Addon) -> Bool,
        successMessage: (AddonManifest) -> String,
        errorPrefix: String
    ) async -> Bool {
        let generation = AuthStore.shared.generation
        isLoading = true
        errorMessage = nil
        statusMessage = nil
        defer {
            if AuthStore.shared.generation == generation {
                isLoading = false
            }
        }

        do {
            let manifest = try await AuthStore.shared.withProfileRequest {
                try await AddonClient.shared.manifest(transportUrl: transportURL)
            }
            guard !Task.isCancelled, AuthStore.shared.generation == generation else { return false }
            var updated = cloudAddons.filter { !shouldReplace($0) }
            updated.append(Addon(
                transportUrl: transportURL,
                manifest: manifest,
                flags: AddonFlags(official: false, protected: false)
            ))
            try save(LocalCollection(addons: updated, disabled: disabledIDs), for: HarborProfiles.shared.activeID)
            statusMessage = successMessage(manifest)
            CatalogStore.shared.invalidate()
            return true
        } catch {
            guard !Task.isCancelled, AuthStore.shared.generation == generation else { return false }
            errorMessage = "\(errorPrefix): \(error.localizedDescription)"
            return false
        }
    }
}
