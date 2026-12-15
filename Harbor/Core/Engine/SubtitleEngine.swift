import Combine
import Foundation

@MainActor
final class SubtitleEngine: ObservableObject {
    @Published private(set) var subtitles: [AddonSubtitle] = []
    @Published private(set) var addonNames: [String] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private var loadToken = UUID()
    private(set) var loadedTarget: StreamTarget?

    func load(target: StreamTarget) async {
        #if DEBUG
        if target.metaId == HarborFixture.id {
            loadedTarget = target
            subtitles = (try? HarborFixture.subtitleFiles()) ?? []
            addonNames = ["Harbor"]
            return
        }
        #endif
        let started = ProcessInfo.processInfo.systemUptime
        let token = UUID()
        loadToken = token
        if loadedTarget != target {
            loadedTarget = nil
            subtitles = []
        }
        addonNames = []
        errorMessage = nil
        isLoading = true

        defer {
            if loadToken == token {
                isLoading = false
                if !Task.isCancelled { PerformanceDiagnostics.shared.recordInteraction("Subtitle discovery", since: started) }
            }
        }
        let addons = await subtitleAddons(for: target)
        guard !Task.isCancelled, loadToken == token else { return }
        addonNames = addons.map(\.displayName)
        guard !addons.isEmpty else {
            loadedTarget = target
            subtitles = []
            return
        }

        let videoId = target.videoId ?? target.metaId
        var gathered: [AddonSubtitle] = []
        var reachableAddons = 0

        await withTaskGroup(of: (Addon, [RawSubtitle]?).self) { group in
            for addon in addons {
                group.addTask {
                    do {
                        let response: SubtitleResponse = try await AddonClient.shared.fetchJSON(
                            try AddonClient.subtitlesURL(
                                base: addon.transportUrl,
                                type: target.type,
                                id: videoId
                            )
                        )
                        return (addon, response.subtitles)
                    } catch {
                        return (addon, nil)
                    }
                }
            }

            for await (addon, response) in group {
                guard !Task.isCancelled, loadToken == token else {
                    group.cancelAll()
                    return
                }
                guard let response else { continue }
                reachableAddons += 1
                for (index, raw) in response.enumerated() where URL(string: raw.url) != nil {
                    let rawId = raw.id ?? String(index)
                    gathered.append(AddonSubtitle(
                        id: "\(addon.id)|\(rawId)|\(index)",
                        raw: raw,
                        addonId: addon.id,
                        addonName: addon.displayName
                    ))
                }
            }
        }

        guard !Task.isCancelled, loadToken == token else { return }
        loadedTarget = target
        var seen = Set<String>()
        let results = gathered.filter { item in
            seen.insert("\(item.languageCode)|\(item.raw.url)").inserted
        }.sorted {
            ($0.languageCode, $0.addonName, $0.displayName)
                < ($1.languageCode, $1.addonName, $1.displayName)
        }
        if reachableAddons > 0 || subtitles.isEmpty {
            subtitles = results
        }
        if reachableAddons == 0 {
            errorMessage = HarborLocalization.text("Your subtitle addons are installed, but none could be reached.")
        }
    }

    func options(for languageCode: String) -> [AddonSubtitle] {
        let code = SubtitleLanguages.canonicalCode(languageCode)
        return subtitles.filter { $0.languageCode == code }
    }

    func cachedFile(for subtitle: AddonSubtitle, use: SubtitleUse? = nil) async throws -> URL {
        #if DEBUG
        if subtitle.addonId == HarborFixture.id, let local = URL(string: subtitle.raw.url), local.isFileURL {
            return local
        }
        #endif
        guard let remoteURL = URL(string: subtitle.raw.url),
              let scheme = remoteURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else { throw AddonClientError.invalidURL }
        return try await SubtitleFileCache.shared.file(for: remoteURL, use: use)
    }

    private func subtitleAddons(for target: StreamTarget) async -> [Addon] {
        let all = await CatalogStore.shared.gatherAddons(authKey: AuthStore.shared.authKey)
        return all.filter {
            $0.manifest.supports(resource: "subtitles", type: target.type, id: target.metaId)
        }
    }
}
