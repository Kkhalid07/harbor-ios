import Foundation
import SwiftUI

private struct PlaybackSelection: Identifiable {
    let id = UUID()
    let request: StreamPlaybackRequest
    let releaseName: String?
    let requestedAt: Date
    let target: StreamTarget
}

struct StreamsSheet: View {
    let target: StreamTarget
    var returnsToDetail = false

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

            Group {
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
            await engine.load(target: target)
        }
        .onAppear {
            AnalyticsService.shared.setCurrentScreen(.streams, screenClass: "StreamsSheet")
        }
        .fullScreenCover(item: $playbackSelection, onDismiss: {
            if exitToDetail { exitToDetail = false; dismiss() }
        }) { selection in
            harborPlayerScreen(
                streamURL: selection.request.url,
                title: selection.target.title,
                target: selection.target,
                playbackRequestedAt: selection.requestedAt,
                userAgent: selection.request.userAgent, releaseName: selection.releaseName,
                onReloadSources: { reloadID = UUID() },
                onClosePlayback: { exitToDetail = returnsToDetail }
            )
        }
    }

    private var subtitle: String {
        let done = engine.progress.filter {
            if case .done = $0.state { return true }
            return false
        }.count
        return HarborLocalization.text("%@ · %@ sources · %@/%@ addons", target.title, displayedStreams.count, done, engine.progress.count)
    }

    private var displayedStreams: [ScoredStream] {
        guard let selectedAddonId else { return engine.streams }
        return engine.streams.filter { $0.raw.addonId == selectedAddonId }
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
        if selectedAddonId != nil, engine.streams.isEmpty == false, displayedStreams.isEmpty {
            return HarborLocalization.text("No streams from %@", selectedAddonName)
        }
        return emptyTitle
    }

    private var filteredEmptyMessage: String {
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
                        StreamRow(scored: scored, tierColor: tierColors[scored.tierLabel] ?? Color(white: 0.3))
                    }
                    .buttonStyle(.plain)
                    .disabled(!scored.playable)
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
