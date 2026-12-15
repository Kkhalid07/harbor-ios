import Foundation
import SwiftUI

struct LibraryView: View {
    @Binding var path: NavigationPath
    @ObservedObject private var library = LibraryStore.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.harborTabActive) private var active
    @State private var segment = 0

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: horizontalSizeClass == .regular ? 148 : 104), spacing: 14)]
    }

    @Environment(\.harborTabReselect) private var tabReselect

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                Color.clear.frame(height: 0).id("harbor-tab-start")
                    HarborPageHeader(
                        title: HarborLocalization.text("My Library")
                    )
                    .accessibilityIdentifier("harbor.library.header")

                    Picker(HarborLocalization.text("Library"), selection: $segment) {
                        Text(HarborLocalization.text("Watchlist")).tag(0)
                        Text(HarborLocalization.text("Continue Watching")).tag(1)
                    }
                    .pickerStyle(.segmented)

                    if let error = library.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .harborFont(.footnote)
                            .foregroundColor(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12))
                    }

                    HarborSectionHeader(
                        title: segment == 0 ? HarborLocalization.text("Saved for Later") : HarborLocalization.text("Continue Watching"),
                        subtitle: segment == 0
                            ? HarborLocalization.text("%@ titles", library.watchlist.count)
                            : HarborLocalization.text("%@ in progress", library.continueWatching.count)
                    )

                    switch segment {
                    case 0:
                        grid(
                            library.watchlist,
                            emptyIcon: "bookmark.slash",
                            emptyText: HarborLocalization.text("Your watchlist is empty")
                        )
                    default:
                        cwList
                    }
                }
                .padding(.horizontal, horizontalSizeClass == .regular ? 28 : 16)
                .padding(.vertical, 16)
            }
            .modifier(HarborTabScrollTop())
            .onChange(of: tabReselect) { _ in if !path.isEmpty { path = NavigationPath() } }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await sync(force: true) }
            .task(id: active) { if active { await sync() } }
            .navigationDestination(for: MetaNavigation.self) { nav in
                DetailView(nav: nav)
            }
            .onAppear {
                AnalyticsService.shared.setCurrentScreen(.library, screenClass: "LibraryView")
            }
        }
    }

    private func sync(force: Bool = false) async {
        guard let authKey = AuthStore.shared.authKey else { return }
        await library.refresh(authKey: authKey, force: force)
    }

    @ViewBuilder
    private func grid(_ items: [LibraryItem], emptyIcon: String, emptyText: String) -> some View {
        if items.isEmpty {
            ContentUnavailableCompat(icon: emptyIcon, title: emptyText, message: "")
                .padding(.top, 40)
        } else {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(items) { item in
                    NavigationLink(value: MetaNavigation(
                        meta: item.asMeta(),
                        base: nil,
                        source: .watchlist
                    )) {
                        PosterCard(
                            meta: item.asMeta(),
                            width: horizontalSizeClass == .regular ? 148 : 104
                        )
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            removeBookmark(item)
                        } label: {
                            Label(HarborLocalization.text("Remove from watchlist"), systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private var cwList: some View {
        Group {
            if library.continueWatching.isEmpty {
                ContentUnavailableCompat(
                    icon: "play.rectangle.on.rectangle",
                    title: HarborLocalization.text("Nothing in progress"),
                    message: HarborLocalization.text("Titles you start watching appear here.")
                )
                .padding(.top, 40)
            } else {
                LazyVStack(spacing: 14) {
                    ForEach(library.continueWatching) { item in
                        NavigationLink(value: MetaNavigation(
                            meta: item.asMeta(),
                            base: nil,
                            source: .continueWatching
                        )) {
                            libraryContinueCard(item)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                hideFromCW(item)
                            } label: {
                                Label(HarborLocalization.text("Hide from Continue Watching"), systemImage: "eye.slash")
                            }
                        }
                    }
                }
            }
        }
    }

    private func libraryContinueCard(_ item: LibraryItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            HarborArtwork(url: URL(string: (item.background ?? item.poster) ?? ""), pointLimit: 320) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    LinearGradient(
                        colors: [Theme.surfaceRaised, Theme.accentSoft],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 178)
            .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.9)],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(.system(size: 18, weight: .bold, design: .serif))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(continueWatchingSubtitle(item))
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        Capsule().fill(.white)
                            .frame(width: geometry.size.width * item.progressRatio)
                    }
                }
                .frame(height: 3)
                .padding(.top, 4)
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 178)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(Theme.border, lineWidth: 1))
    }

    private func continueWatchingSubtitle(_ item: LibraryItem) -> String {
        if let episode = item.episodeFromVideoId {
            return HarborLocalization.text("Season %@ · Episode %@", episode.season, episode.episode)
        }
        return item.type == "series" ? HarborLocalization.text("Continue series") : HarborLocalization.text("Continue movie")
    }

    private func removeBookmark(_ item: LibraryItem) {
        guard let authKey = AuthStore.shared.authKey else { return }
        Task {
            await library.toggleBookmark(authKey: authKey, meta: item.asMeta())
        }
    }

    private func hideFromCW(_ item: LibraryItem) {
        guard let authKey = AuthStore.shared.authKey else { return }
        Task {
            await library.removeContinueWatching(authKey: authKey, id: item.id)
        }
    }
}
