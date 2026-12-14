import Combine
import Foundation
import OSLog

@MainActor
final class StreamEngine: ObservableObject {
    private struct FetchOutcome {
        let addonId: String
        let streams: [RawStream]?
        let errorCategory: HarborAnalyticsErrorCategory?
    }

    struct AddonProgress: Identifiable {
        let id: String
        let name: String
        var state: State

        enum State {
            case pending
            case done(Int)
            case failed
        }
    }

    @Published private(set) var streams: [ScoredStream] = []
    @Published private(set) var availableAddons: [Addon] = []
    @Published private(set) var progress: [AddonProgress] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private static let timing = Logger(subsystem: "site.harbor.ios", category: "stream-timing")
    private static let concurrentRequestLimit = 4

    private var nextId = 0
    private var loadToken = UUID()
    private var activeTrace: HarborPerformanceTrace?

    /// All addons that declare a `stream` resource usable for this target.
    func streamAddons(for target: StreamTarget) async -> [Addon] {
        let all = await CatalogStore.shared.gatherAddons(authKey: AuthStore.shared.authKey)
        return all.filter {
            $0.manifest.supports(resource: "stream", type: target.type, id: target.metaId)
        }
    }

    func load(target: StreamTarget) async {
        #if DEBUG
        if target.metaId == HarborFixture.id {
            let raw = RawStream(title: "Harbor 720p", description: "Local preview source",
                                url: "https://harbor.invalid/fixture.mp4", infoHash: nil,
                                fileIdx: nil, behaviorHints: nil, sources: nil, addonName: "Harbor")
            streams = StreamScorer.score(raw: raw, id: 0).map { [$0] } ?? []
            return
        }
        #endif
        activeTrace?.stop(outcome: "cancelled", metrics: [.success: 0])
        loadToken = UUID()
        let token = loadToken
        let operationToken = AnalyticsService.shared.beginOperation(.streams)
        defer { AnalyticsService.shared.endOperation(operationToken) }
        let startedAt = Date()
        let clock = ProcessInfo.processInfo.systemUptime
        let diagnosticToken = PlaybackDiagnostics.shared.beginDiscovery()
        Self.timing.info("Stream discovery started")
        let trace = AnalyticsService.shared.startTrace(
            .streamFetch,
            attributes: [.mediaType: HarborMediaType(target.type).rawValue]
        )
        activeTrace = trace
        isLoading = true
        streams = []
        progress = []
        errorMessage = nil
        nextId = 0

        let baseParameters = AnalyticsService.shared.mediaParameters(
            mediaType: target.type,
            mediaId: target.metaId,
            source: target.analyticsSource,
            playbackSessionId: target.playbackSessionId,
            seasonNumber: target.seasonNumber,
            episodeNumber: target.episodeNumber
        )
        AnalyticsService.shared.log(.streamFetchStarted, parameters: baseParameters)

        let stremioId = target.videoId ?? target.metaId
        let addons = await streamAddons(for: target)
        guard !Task.isCancelled, token == loadToken else {
            if token == loadToken { isLoading = false }
            trace.stop(outcome: "cancelled", metrics: [.success: 0])
            return
        }
        availableAddons = addons
        let syncMs = Int((ProcessInfo.processInfo.systemUptime - clock) * 1_000)
        Self.timing.info("Addon list ready in \(syncMs, privacy: .public) ms")

        if let syncError = CatalogStore.shared.errorMessage {
            errorMessage = HarborLocalization.text("Could not sync the addons in your Stremio account: %@", syncError)
        }

        progress = addons.map { addon in
            AddonProgress(id: addon.id, name: addon.manifest.name, state: .pending)
        }

        guard !addons.isEmpty else {
            isLoading = false
            var parameters = baseParameters
            parameters[.addonCount] = .int(0)
            parameters[.streamCount] = .int(0)
            parameters[.fetchDurationMs] = .int(AnalyticsService.milliseconds(since: startedAt))
            parameters[.errorType] = .string(HarborAnalyticsErrorCategory.noAddons.rawValue)
            AnalyticsService.shared.log(.streamFetchFailed, parameters: parameters)
            trace.stop(
                outcome: "failure",
                attributes: [.errorCategory: HarborAnalyticsErrorCategory.noAddons.rawValue],
                metrics: [.success: 0, .addonCount: 0, .streamCount: 0]
            )
            if activeTrace === trace { activeTrace = nil }
            return
        }

        var didLogSuccess = false
        var loggedFirstPlayable = false
        await withTaskGroup(of: FetchOutcome.self) { group in
            func enqueue(_ addon: Addon, in group: inout TaskGroup<FetchOutcome>) {
                group.addTask {
                    do {
                        let response: StreamResponse = try await AddonClient.shared.fetchJSON(
                            try AddonClient.streamURL(
                                base: AddonClient.baseURL(for: addon.transportUrl),
                                type: target.type,
                                id: stremioId
                            )
                        )
                        return FetchOutcome(
                            addonId: addon.id,
                            streams: response.streams,
                            errorCategory: nil
                        )
                    } catch {
                        return FetchOutcome(
                            addonId: addon.id,
                            streams: nil,
                            errorCategory: HarborAnalyticsErrorCategory.classify(error)
                        )
                    }
                }
            }

            var pending = addons.makeIterator()
            for _ in 0..<min(Self.concurrentRequestLimit, addons.count) {
                if let addon = pending.next() { enqueue(addon, in: &group) }
            }
            while let outcome = await group.next() {
                guard !Task.isCancelled, token == loadToken else {
                    group.cancelAll()
                    return
                }
                let ok = outcome.errorCategory == nil
                if let index = progress.firstIndex(where: { $0.id == outcome.addonId }) {
                    progress[index].state = ok ? .done(outcome.streams?.count ?? 0) : .failed
                }

                var batch: [ScoredStream] = []
                for var raw in (outcome.streams ?? []) {
                    raw.addonId = outcome.addonId
                    raw.addonName = progress.first { $0.id == outcome.addonId }?.name
                    nextId += 1
                    if let scored = StreamScorer.score(raw: raw, id: nextId) {
                        batch.append(scored)
                    }
                }
                if !batch.isEmpty { streams = StreamScorer.sort(streams + batch) }
                if !loggedFirstPlayable, batch.contains(where: \.playable) {
                    loggedFirstPlayable = true
                    let elapsed = Int((ProcessInfo.processInfo.systemUptime - clock) * 1_000)
                    PlaybackDiagnostics.shared.discoveryTime("First playable source (ms)", milliseconds: elapsed, token: diagnosticToken)
                    Self.timing.info("First playable source in \(elapsed, privacy: .public) ms")
                }
                if let addon = pending.next() { enqueue(addon, in: &group) }
            }
        }

        if token == loadToken {
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - clock) * 1_000)
            PlaybackDiagnostics.shared.discoveryTime("Addon discovery (ms)", milliseconds: elapsed, token: diagnosticToken)
            Self.timing.info("Stream discovery finished in \(elapsed, privacy: .public) ms")
            isLoading = false
            if Task.isCancelled {
                trace.stop(outcome: "cancelled", metrics: [.success: 0])
                if activeTrace === trace { activeTrace = nil }
                return
            }
            if streams.isEmpty,
               !progress.isEmpty,
               progress.allSatisfy({
                   if case .failed = $0.state { return true }
                   return false
               }) {
                errorMessage = HarborLocalization.text("Your Stremio stream addons synced, but none of them could be reached.")
            }

            if !streams.isEmpty {
                didLogSuccess = true
                var parameters = baseParameters
                parameters[.streamCount] = .int(streams.count)
                parameters[.addonCount] = .int(addons.count)
                parameters[.addonSuccessCount] = .int(successCount)
                parameters[.addonFailureCount] = .int(failureCount)
                parameters[.fetchDurationMs] = .int(AnalyticsService.milliseconds(since: startedAt))
                AnalyticsService.shared.log(.streamFetchSuccess, parameters: parameters)
            } else {
                let category: HarborAnalyticsErrorCategory = failureCount == addons.count
                    ? .allAddonsFailed
                    : .noStreams
                var parameters = baseParameters
                parameters[.streamCount] = .int(0)
                parameters[.addonCount] = .int(addons.count)
                parameters[.addonSuccessCount] = .int(successCount)
                parameters[.addonFailureCount] = .int(failureCount)
                parameters[.fetchDurationMs] = .int(AnalyticsService.milliseconds(since: startedAt))
                parameters[.errorType] = .string(category.rawValue)
                AnalyticsService.shared.log(.streamFetchFailed, parameters: parameters)
                if category == .allAddonsFailed {
                    AnalyticsService.shared.recordNonFatal(
                        .streamFetch,
                        category: category,
                        context: HarborErrorContext(
                            screen: .streams,
                            operation: .streams,
                            mediaType: HarborMediaType(target.type)
                        )
                    )
                }
            }
            trace.stop(
                outcome: didLogSuccess ? "success" : "failure",
                attributes: didLogSuccess ? [:] : [
                    .errorCategory: (failureCount == addons.count
                        ? HarborAnalyticsErrorCategory.allAddonsFailed
                        : HarborAnalyticsErrorCategory.noStreams).rawValue,
                ],
                metrics: [
                    .success: didLogSuccess ? 1 : 0,
                    .streamCount: Int64(streams.count),
                    .addonCount: Int64(addons.count),
                    .failureCount: Int64(failureCount),
                ]
            )
            if activeTrace === trace { activeTrace = nil }
        } else {
            trace.stop(outcome: "cancelled", metrics: [.success: 0])
        }
    }

    func cancel() {
        loadToken = UUID()
        activeTrace?.stop(outcome: "cancelled", metrics: [.success: 0])
        activeTrace = nil
        isLoading = false
    }

    private var successCount: Int {
        progress.filter {
            if case .done = $0.state { return true }
            return false
        }.count
    }

    private var failureCount: Int {
        progress.filter {
            if case .failed = $0.state { return true }
            return false
        }.count
    }
}
