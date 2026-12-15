import SwiftUI
import UIKit

struct DetailView: View {
    let nav: MetaNavigation

    @StateObject private var viewModel: DetailViewModel
    @State private var selectedSeason: Int?
    @State private var didLogOpen = false
    @State private var moviePlaybackSessionId = UUID()

    @Environment(\.harborTabActive) private var active
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(nav: MetaNavigation) {
        self.nav = nav
        _viewModel = StateObject(wrappedValue: DetailViewModel(navigation: nav))
    }

    private var displayMeta: Meta { viewModel.displayMeta }

    private var story: String? {
        viewModel.story
    }

    private var adaptiveLayout: HarborAdaptiveLayout {
        .resolve(
            userInterfaceIdiom: UIDevice.current.userInterfaceIdiom,
            horizontalSizeClass: horizontalSizeClass
        )
    }

    private var episodeTargetMeta: Meta {
        viewModel.episodeTargetMeta
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                DetailHeroView(
                    meta: displayMeta,
                    fallbackPoster: nav.meta.poster,
                    background: viewModel.fullMeta?.background ?? nav.meta.background,
                    story: story,
                    layout: adaptiveLayout
                )
                actionRow
                aboutSection
                if displayMeta.matchesAnimeMediaType("series") || !viewModel.videos.isEmpty && displayMeta.type.lowercased() == "anime" {
                    episodesSection
                }
                Color.clear.frame(height: 40)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("harbor.detail.content")
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationDestination(for: StreamTarget.self) { target in
            StreamsSheet(target: target, returnsToDetail: true)
        }
        .task(id: active) { if active { await viewModel.load() } }
        .onAppear {
            AnalyticsService.shared.setCurrentScreen(.detail, screenClass: "DetailView")
            if !didLogOpen {
                didLogOpen = true
                AnalyticsService.shared.log(
                    displayMeta.type == "series" ? .seriesOpened : .movieOpened,
                    parameters: AnalyticsService.shared.mediaParameters(
                        mediaType: displayMeta.type,
                        mediaId: displayMeta.id,
                        source: nav.source
                    )
                )
            }
        }
    }

    private func toggleBookmark() {
        Task {
            await viewModel.toggleBookmark()
        }
    }

    // MARK: - Sections

    private var actionRow: some View {
        HStack(spacing: 10) {
            if displayMeta.matchesAnimeMediaType("movie") {
                NavigationLink(value: StreamTarget(
                    metaId: displayMeta.id,
                    type: nav.meta.type.lowercased() == "anime" ? nav.meta.type : displayMeta.type,
                    title: displayMeta.name,
                    videoId: nil,
                    base: nav.base,
                    metaName: displayMeta.name,
                    poster: displayMeta.poster ?? nav.meta.poster,
                    background: displayMeta.background ?? nav.meta.background,
                    analyticsSource: nav.source,
                    playbackSessionId: moviePlaybackSessionId
                )) {
                    Label(HarborLocalization.text("Play"), systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(HarborPrimaryButtonStyle())
                .simultaneousGesture(TapGesture().onEnded {
                    AnalyticsService.shared.log(
                        .playClicked,
                        parameters: AnalyticsService.shared.mediaParameters(
                            mediaType: displayMeta.type,
                            mediaId: displayMeta.id,
                            source: nav.source,
                            playbackSessionId: moviePlaybackSessionId
                        )
                    )
                    let usedSessionId = moviePlaybackSessionId
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        if moviePlaybackSessionId == usedSessionId {
                            moviePlaybackSessionId = UUID()
                        }
                    }
                })
            }

            Button(action: toggleBookmark) {
                Label(
                    viewModel.isBookmarked ? HarborLocalization.text("Saved") : HarborLocalization.text("Watchlist"),
                    systemImage: viewModel.isBookmarked ? "checkmark" : "plus"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(HarborSecondaryButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, adaptiveLayout == .pad ? 6 : 14)
    }

    @ViewBuilder
    private var aboutSection: some View {
        if let description = story {
            VStack(alignment: .leading, spacing: 6) {
                HarborSectionHeader(title: HarborLocalization.text("About"), subtitle: HarborLocalization.text("Story and details"))
                Text(description)
                    .font(.callout)
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("harbor.detail.story")
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
        }
    }

    // MARK: - Episodes

    private var videos: [MetaVideo] {
        viewModel.videos
    }

    private var seasons: [Int] {
        viewModel.seasons
    }

    private var activeSeason: Int {
        selectedSeason ?? seasons.first ?? 1
    }

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HarborSectionHeader(title: HarborLocalization.text("Episodes"))
                if seasons.count > 1 {
                    Menu {
                        ForEach(seasons, id: \.self) { season in
                            Button { selectedSeason = season } label: {
                                Label(HarborLocalization.text("Season %@", season),
                                      systemImage: season == activeSeason ? "checkmark" : "rectangle.stack")
                            }
                        }
                    } label: {
                        Label(HarborLocalization.text("Season %@", activeSeason), systemImage: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: Theme.touchTarget)
                            .harborControlSurface()
                    }
                }
            }
            .padding(.horizontal, Theme.contentPadding)

            if viewModel.isLoading && videos.isEmpty {
                ProgressView()
                    .tint(Theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else if videos.isEmpty {
                Text(HarborLocalization.text("Episode information is not available for this series."))
                    .harborFont(.secondary)
                    .foregroundColor(Theme.textSecondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(videos.filter { ($0.season ?? 1) == activeSeason }) { video in
                        EpisodeRow(
                            video: video,
                            meta: episodeTargetMeta,
                            watched: isEpisodeWatched(video),
                            base: nav.base,
                            source: nav.source
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 18)
    }

    private func isEpisodeWatched(_ video: MetaVideo) -> Bool {
        viewModel.isEpisodeWatched(video)
    }
}
