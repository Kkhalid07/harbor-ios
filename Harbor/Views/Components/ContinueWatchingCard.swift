import SwiftUI

struct ContinueWatchingCard: View {
    let item: LibraryItem
    var width: CGFloat = 208

    private var height: CGFloat { width * 9 / 16 }
    private var ratio: Double { item.progressRatio }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                HarborArtwork(url: item.artworkURLs.first, fallbackURLs: Array(item.artworkURLs.dropFirst()), pointLimit: 320) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        fallbackArtwork
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.8)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let episode = item.episodeFromVideoId {
                            Text(HarborLocalization.text("S%@ · E%@", episode.season, episode.episode))
                                .font(.caption.weight(.semibold))
                        }
                        if let state = item.state, let duration = state.duration, duration > 0 {
                            Text(HarborLocalization.text("%@ min left", max(0, Int(ceil((duration - (state.timeOffset ?? 0)) / 60_000)))))
                                .font(.caption2)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "play.fill")
                        .font(.caption.bold())
                        .frame(width: 34, height: 34)
                        .background(.black.opacity(0.64), in: Circle())
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.white)
                .padding(10)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .stroke(Theme.border, lineWidth: 1)
            )

            ProgressView(value: min(max(ratio, 0), 1))
                .tint(Theme.textPrimary)
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityHidden(true)
            Text(item.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
        }
        .frame(width: width)
    }

    private var fallbackArtwork: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.surfaceRaised, Theme.accent.opacity(0.25)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "film.stack")
                .font(.system(size: 30, weight: .light))
                .foregroundColor(Theme.textSecondary)
        }
    }
}
