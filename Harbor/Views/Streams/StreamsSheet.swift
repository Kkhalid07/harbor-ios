import Foundation
import SwiftUI
import UniformTypeIdentifiers

private struct PlaybackSelection: Identifiable {
    let id = UUID()
    let request: StreamPlaybackRequest
    let releaseName: String?
    let requestedAt: Date
    let target: StreamTarget
}

struct StreamsSheet: View {
    private let initial: StreamTarget
    let returnsToDetail: Bool
    @State private var episode: StreamTarget?
    @State private var following: StreamTarget?
    private var target: StreamTarget { episode ?? initial }
    @State private var filter = StreamRoute.all
    @State private var attempt: UUID?
    @State private var torrentTask: Task<Void, Never>?
    @State private var lastTorrent: TorrentSource?
    @State private var fileHint: String?
    @State private var failure: P2PFailure?
    @State private var importing = false
    @State private var enteringMagnet = false
    @State private var magnet = ""
    @State private var mayAutoSelect = true
    @State private var preferences = P2PPreferences()

    init(target: StreamTarget, returnsToDetail: Bool = false) {
        initial = target
        self.returnsToDetail = returnsToDetail
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.harborTabActive) private var active
    @State private var exitToDetail = false
    @StateObject private var engine = StreamEngine()
    @State private var playbackSelection: PlaybackSelection?
    @State private var reloadID = UUID()
    @State private var playbackAttemptCount = 0
    @State private var selectedAddonId: String?

    private let tierColors: [String: Color] = [
        "4K": .purple,
        "1080p": Theme.accent,
        "720p": .teal,
        "SD": Color(white: 0.45),
        "?": Color(white: 0.3),
    ]

    var body: some View {
        VStack(spacing: 0) {
            streamHeader
                .accessibilityIdentifier("harbor.streams.header")

            if attempt != nil || failure != nil {
                P2PPreparationView(error: failure, retry: retryTorrent, cancel: cancelTorrent)
            } else {
                sourceControls
                if engine.isLoading && engine.streams.isEmpty {
                    loadingState
                } else if displayedStreams.isEmpty {
                    emptyState
                } else {
                    streamList
                }
            }
        }
        .background(Theme.background)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .harborNavigationChrome()
        .task(id: active ? reloadID : nil) {
            guard active else { return }
            preferences = P2PPreferences.load(HarborProfiles.shared.activeID)
            await engine.load(target: target)
            guard !Task.isCancelled, mayAutoSelect, preferences.enabled, preferences.automatic,
                  attempt == nil, playbackSelection == nil, !importing, !enteringMagnet,
                  let source = displayedStreams.first(where: { $0.route == .p2p }),
                  preferences.prefer || !displayedStreams.contains(where: \.playable) else { return }
            select(source)
        }
        .onAppear {
            AnalyticsService.shared.setCurrentScreen(.streams, screenClass: "StreamsSheet")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "torrent") ?? .data]) { result in
            if case .success(let url) = result { startTorrent(TorrentSource(magnet: url, fileIndex: nil), filename: nil) }
        }
        .alert(HarborLocalization.text("Magnet or info hash"), isPresented: $enteringMagnet) {
            TextField("magnet:", text: $magnet).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(HarborLocalization.text("Cancel"), role: .cancel) { magnet = "" }
            Button(HarborLocalization.text("Open")) { openMagnet() }
        }
        .onDisappear {
            if playbackSelection == nil && attempt != nil { cancelTorrent() }
        }
        .onChange(of: active) { active in
            if !active && attempt != nil { cancelTorrent() }
        }
        .fullScreenCover(item: $playbackSelection, onDismiss: finishedPlayback) { selection in
            playbackView(selection)
        }
    }

    private func finishedPlayback() {
        if let id = attempt {
            P2PEngine.shared.stop(id)
            failure = P2PEngine.shared.lastFailure
            attempt = nil
        }
        if let following {
            episode = following
            self.following = nil
            failure = nil
            filter = .all
            selectedAddonId = nil
            mayAutoSelect = true
            reloadID = UUID()
        } else if exitToDetail { exitToDetail = false; dismiss() }
    }

    private func playbackView(_ selection: PlaybackSelection) -> some View {
        harborPlayerScreen(
            streamURL: selection.request.url,
            title: selection.target.title,
            target: selection.target,
            playbackRequestedAt: selection.requestedAt,
            userAgent: selection.request.userAgent, releaseName: selection.releaseName,
            onReloadSources: { reloadID = UUID() },
            onClosePlayback: { exitToDetail = returnsToDetail }
        )
        .environment(\.harborEpisodeSources, { following = $0 })
    }

    private var subtitle: String {
        let done = engine.progress.filter {
            if case .done = $0.state { return true }
            return false
        }.count
        return HarborLocalization.text("%@ · %@ sources · %@/%@ addons", target.title, displayedStreams.count, done, engine.progress.count)
    }

    private var displayedStreams: [ScoredStream] {
        let matches = engine.streams.filter {
            filter.accepts($0.route) && (selectedAddonId == nil || $0.raw.addonId == selectedAddonId)
        }
        if preferences.enabled && preferences.prefer && filter == .all {
            return matches.filter { $0.route == .p2p } + matches.filter { $0.route != .p2p }
        }
        return matches
    }

    private var sourceControls: some View {
        HStack {
            Picker(HarborLocalization.text("All sources"), selection: $filter) {
                ForEach([StreamRoute.all, .direct, .debrid, .p2p], id: \.self) { route in
                    Text(HarborLocalization.text(route.rawValue)).tag(route)
                }
            }
            .pickerStyle(.segmented)
            if preferences.enabled {
                Menu {
                    Button(HarborLocalization.text("Open torrent file")) { mayAutoSelect = false; importing = true }
                    Button(HarborLocalization.text("Magnet or info hash")) { mayAutoSelect = false; enteringMagnet = true }
                } label: {
                    Image(systemName: "plus.circle").frame(width: 44, height: 44)
                }
                .accessibilityLabel(HarborLocalization.text("Open torrent file"))
            }
        }
        .padding(.horizontal, 14)
    }

    private func openMagnet() {
        let text = magnet.trimmingCharacters(in: .whitespacesAndNewlines)
        magnet = ""
        let uri = text.lowercased().hasPrefix("magnet:")
        let raw = RawStream(title: nil, description: nil, url: uri ? text : nil, infoHash: uri ? nil : text,
                            fileIdx: nil, behaviorHints: nil, sources: nil, addonName: nil)
        guard let source = TorrentSource.resolve(raw) else { lastTorrent = nil; failure = .invalid; return }
        startTorrent(source, filename: nil)
    }

    private func retryTorrent() {
        if let lastTorrent { startTorrent(lastTorrent, filename: fileHint) }
        else { cancelTorrent(); enteringMagnet = true }
    }

    private func cancelTorrent() {
        torrentTask?.cancel()
        torrentTask = nil
        if let attempt { P2PEngine.shared.stop(attempt) }
        attempt = nil
        failure = nil
        lastTorrent = nil
        fileHint = nil
        mayAutoSelect = false
    }

    private func startTorrent(_ torrent: TorrentSource, filename: String?) {
        guard preferences.enabled, attempt == nil, playbackSelection == nil else { return }
        let selected = playbackTargetForNextAttempt()
        let id = selected.playbackSessionId
        attempt = id
        mayAutoSelect = false
        lastTorrent = torrent
        fileHint = filename
        failure = nil
        let date = Date()
        torrentTask = Task { @MainActor in
            do {
                try Task.checkCancellation()
                let (url, name) = try await P2PEngine.shared.prepare(torrent, target: selected, filename: filename)
                guard !Task.isCancelled, attempt == id, P2PEngine.shared.owner == id else {
                    P2PEngine.shared.stop(id)
                    return
                }
                playbackSelection = PlaybackSelection(request: StreamPlaybackRequest(url: url, userAgent: nil),
                    releaseName: name, requestedAt: date, target: selected)
            } catch {
                guard !Task.isCancelled, attempt == id else { return }
                attempt = nil
                failure = error as? P2PFailure ?? .engine
            }
        }
    }

    private var selectedAddonName: String {
        guard let selectedAddonId else { return HarborLocalization.text("All addons") }
        return engine.availableAddons.first { $0.id == selectedAddonId }?.displayName ?? HarborLocalization.text("Addon")
    }

    private var addonFilter: some View {
        Menu {
            Button {
                selectedAddonId = nil
            } label: {
                if selectedAddonId == nil {
                    Label(HarborLocalization.text("All addons"), systemImage: "checkmark")
                } else {
                    Text(HarborLocalization.text("All addons"))
                }
            }

            ForEach(engine.availableAddons) { addon in
                Button {
                    selectedAddonId = addon.id
                } label: {
                    if selectedAddonId == addon.id {
                        Label(addon.displayName, systemImage: "checkmark")
                    } else {
                        Text(addon.displayName)
                    }
                }
            }
        } label: {
            Label(selectedAddonName, systemImage: "line.3.horizontal.decrease.circle")
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.semibold))
                .foregroundColor(Theme.textPrimary)
                .padding(.horizontal, 12)
                .frame(minHeight: Theme.touchTarget)
                .harborControlSurface()
        }
        .disabled(engine.availableAddons.count < 2)
    }

    private var streamHeader: some View {
        ZStack(alignment: .bottomLeading) {
            HarborArtwork(url: URL(string: target.background ?? target.poster ?? ""), pointLimit: 640) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    LinearGradient(
                        colors: [Theme.surfaceRaised, Theme.background],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 180)
            .clipped()

            LinearGradient(
                colors: [.black.opacity(0.2), Theme.background],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 8) {
                Text(HarborLocalization.text("CHOOSE A SOURCE"))
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(2.1)
                    .foregroundColor(Theme.accent)
                Text(target.title)
                    .font(.title2.bold())
                    .tracking(-0.6)
                    .lineLimit(2)
                HStack {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    addonFilter
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .frame(height: 180)
    }

    private var loadingState: some View {
        VStack(spacing: 16) {
            ProgressView().tint(Theme.accent)
            Text(HarborLocalization.text("Querying %@ addons", engine.progress.count))
                .font(.subheadline)
                .foregroundColor(Theme.textSecondary)
            Text(subtitle)
                .font(.caption)
                .foregroundColor(Theme.textSecondary.opacity(0.7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: engine.errorMessage == nil ? "water.waves.slash" : "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundColor(Theme.textSecondary)
            Text(filteredEmptyTitle)
                .font(.system(size: 22, weight: .bold, design: .serif))
            Text(filteredEmptyMessage)
                .font(.subheadline)
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyTitle: String {
        if engine.errorMessage != nil { return HarborLocalization.text("Could not load streams") }
        if engine.progress.isEmpty { return HarborLocalization.text("No stream addons available") }
        return HarborLocalization.text("No streams found")
    }

    private var emptyMessage: String {
        if let error = engine.errorMessage { return error }
        if engine.progress.isEmpty {
            return HarborLocalization.text("Harbor automatically uses streaming addons installed in your Stremio account. Install or configure one in Stremio on any device, then try again.")
        }
        return HarborLocalization.text("Your %@ synced streaming addon(s) returned no sources for this title.", engine.progress.count)
    }

    private var filteredEmptyTitle: String {
        if filter != .all { return HarborLocalization.text("No matching sources") }
        if selectedAddonId != nil, engine.streams.isEmpty == false, displayedStreams.isEmpty {
            return HarborLocalization.text("No streams from %@", selectedAddonName)
        }
        return emptyTitle
    }

    private var filteredEmptyMessage: String {
        if filter != .all { return HarborLocalization.text("Choose All addons or another installed streaming addon.") }
        if selectedAddonId != nil, engine.streams.isEmpty == false, displayedStreams.isEmpty {
            return HarborLocalization.text("Choose All addons or another installed streaming addon.")
        }
        return emptyMessage
    }

    private var streamList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(displayedStreams) { scored in
                    Button {
                        select(scored)
                    } label: {
                        StreamRow(scored: scored, p2pEnabled: preferences.enabled, tierColor: tierColors[scored.tierLabel] ?? Color(white: 0.3))
                    }
                    .buttonStyle(.plain)
                    .disabled(!scored.playable && !(scored.route == .p2p && preferences.enabled))
                }

                if engine.isLoading {
                    HStack(spacing: 8) {
                        ProgressView().tint(Theme.accent)
                        Text(HarborLocalization.text("More results incoming"))
                            .font(.caption)
                            .foregroundColor(Theme.textSecondary)
                    }
                    .padding(.top, 6)
                }
            }
            .padding(14)
        }
    }

    private func select(_ stream: ScoredStream) {
        mayAutoSelect = false
        if let torrent = TorrentSource.resolve(stream.raw) {
            startTorrent(torrent, filename: stream.raw.behaviorHints?.filename)
            return
        }
        guard playbackSelection == nil,
              case .success(let request) = StreamPlaybackRequest.resolve(stream.raw) else { return }
        let url = request.url
        let requestedAt = Date()
        let attemptTarget = playbackTargetForNextAttempt()
        let position = engine.streams.firstIndex(where: { $0.id == stream.id }).map { $0 + 1 }
        let parameters = StreamAnalytics.selectionParameters(
            stream: stream,
            position: position,
            target: attemptTarget,
            availableAddons: engine.availableAddons,
            url: url
        )
        AnalyticsService.shared.log(.streamSelected, parameters: parameters)
        AnalyticsService.shared.log(.playbackStartRequested, parameters: parameters)
        playbackSelection = PlaybackSelection(
            request: request,
            releaseName: stream.raw.behaviorHints?.filename,
            requestedAt: requestedAt,
            target: attemptTarget
        )
    }

    private func playbackTargetForNextAttempt() -> StreamTarget {
        let sessionId = playbackAttemptCount == 0 ? target.playbackSessionId : UUID()
        playbackAttemptCount += 1
        return StreamTarget(
            metaId: target.metaId,
            type: target.type,
            title: target.title,
            videoId: target.videoId,
            base: target.base,
            metaName: target.metaName,
            poster: target.poster,
            background: target.background,
            analyticsSource: target.analyticsSource,
            playbackSessionId: sessionId,
            analyticsSeasonNumber: target.seasonNumber,
            analyticsEpisodeNumber: target.episodeNumber
        )
    }

}

private struct P2PPreparationView: View {
    let error: P2PFailure?
    let retry: () -> Void
    let cancel: () -> Void
    @ObservedObject private var engine = P2PEngine.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let error {
                    Text(HarborLocalization.text(error.rawValue))
                    Button(HarborLocalization.text("Retry"), action: retry)
                        .buttonStyle(HarborPrimaryButtonStyle())
                } else {
                    if engine.files.isEmpty { ProgressView() }
                    P2PStatsView()
                }
                Button(HarborLocalization.text(error == nil ? "Cancel" : "Change source"), action: cancel)
                    .buttonStyle(HarborSecondaryButtonStyle())
                if error == nil {
                    LazyVStack {
                        ForEach(engine.files) { video in
                            Button { engine.select(video) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(video.name).lineLimit(3)
                                    Text(ByteCountFormatter.string(fromByteCount: video.size, countStyle: .file))
                                        .font(.caption).foregroundStyle(.secondary)
                                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                }
            }.padding()
        }
    }
}
