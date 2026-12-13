import SwiftUI

struct TMDBStreamingProvidersRow: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.harborTabActive) private var active
    @ObservedObject private var settings = TMDBSettingsStore.shared
    @AppStorage(HarborProfiles.scoped("harbor.region")) private var region = "US"
    @State private var logos: [Int: URL] = [:]
    @State private var resolvedRegion: String?

    private var padding: CGFloat { horizontalSizeClass == .regular ? 28 : 16 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HarborSectionHeader(title: HarborLocalization.text("Your Streaming"))
                .padding(.horizontal, padding)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 11) {
                    ForEach(TMDBStreamingProvider.all) { provider in
                        NavigationLink {
                            TMDBServiceView(provider: provider)
                        } label: {
                            TMDBProviderCard(
                                provider: provider,
                                logo: provider.providerIDs.compactMap { logos[$0] }.first
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, padding)
            }
        }
        .task(id: [String(active), settings.apiKey, region]) {
            guard active, settings.hasAPIKey, resolvedRegion != region else { return }
            let expectedRegion = region
            do {
                let loaded = try await TMDBClient.shared.watchProviderLogos(apiKey: settings.apiKey, region: expectedRegion)
                guard !Task.isCancelled, region == expectedRegion else { return }
                logos = loaded
                resolvedRegion = expectedRegion
            } catch {
                // A missing or unavailable logo leaves the provider name visible.
            }
        }
    }
}

private struct TMDBProviderCard: View {
    let provider: TMDBStreamingProvider
    let logo: URL?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        HarborArtwork(url: logo, pointLimit: 70) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
            } else {
                Text(provider.name)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
        }
        .foregroundStyle(.white)
        .frame(width: horizontalSizeClass == .regular ? 230 : 176,
               height: horizontalSizeClass == .regular ? 129 : 99)
        .background {
            LinearGradient(
                colors: [Color(harborHex: provider.tintHex).opacity(0.30), Theme.surface],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .contentShape(Rectangle())
        .accessibilityLabel(provider.name)
    }
}

struct TMDBGenreRow: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HarborSectionHeader(
                title: HarborLocalization.text("Browse by Genre")
            )
            .padding(.horizontal, horizontalSizeClass == .regular ? 28 : 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(TMDBGenreDefinition.all) { genre in
                        NavigationLink {
                            TMDBCollectionView(definition: genre.collection)
                        } label: {
                            genreTile(genre)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, horizontalSizeClass == .regular ? 28 : 16)
            }
        }
    }

    private func genreTile(_ genre: TMDBGenreDefinition) -> some View {
        let width: CGFloat = horizontalSizeClass == .regular ? 220 : 168
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [Color(harborHex: genre.tintHex), Color(harborHex: genre.tintHex).opacity(0.38), Theme.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: genre.symbol)
                .font(.system(size: 62, weight: .bold))
                .foregroundColor(.white.opacity(0.12))
                .offset(x: width * 0.52, y: -20)
            HStack(alignment: .bottom) {
                Text(HarborLocalization.text(genre.name))
                    .font(.system(size: horizontalSizeClass == .regular ? 24 : 20, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.caption.bold())
                    .foregroundColor(.white.opacity(0.75))
            }
            .padding(15)
        }
        .frame(width: width, height: width * 0.68)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.border, lineWidth: 1))
    }
}
