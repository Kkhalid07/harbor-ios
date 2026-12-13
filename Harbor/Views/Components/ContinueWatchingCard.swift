import SwiftUI

struct ContinueWatchingCard: View {
    let item: LibraryItem
    var width: CGFloat = 208

    private var height: CGFloat { width * 9 / 16 }
    private var ratio: Double { item.progressRatio }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                HarborArtwork(url: URL(string: (item.background ?? item.poster) ?? ""), pointLimit: 320) { phase in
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

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    if let se = item.episodeFromVideoId {
                        Text(HarborLocalization.text("S%@ · E%@", se.season, se.episode))
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.8))
                    } else if let type = item.type as String?, type == "series" {
                        Text(HarborLocalization.text("Series"))
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.8))
                    }
                }
                .padding(6)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.25))
                        Capsule().fill(Theme.accent)
                            .frame(width: geo.size.width * ratio)
                    }
                }
                .frame(width: width - 12, height: 3)
                .padding(.bottom, 4)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .stroke(Theme.border, lineWidth: 1)
            )

            Text(resumeLabel)
                .font(.system(size: 10))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(width: width)
    }

    private var resumeLabel: String {
        guard let state = item.state else { return "" }
        let offset = state.timeOffset ?? 0
        guard offset > 0 else { return HarborLocalization.text("Start over") }
        let minutes = Int(offset / 60_000)
        let hours = minutes / 60
        let mins = minutes % 60
        return hours > 0 ? HarborLocalization.text("%@h %@m watched", hours, mins) : HarborLocalization.text("%@m watched", mins)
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
                .foregroundColor(.white.opacity(0.35))
        }
    }
}
