import SwiftUI

struct TMDBStreamingProvidersRow: View {
    var animeOnly = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.harborTabActive) private var active
    @ObservedObject private var settings = TMDBSettingsStore.shared
    @ObservedObject private var playback = HarborPlaybackActivity.shared
    @Environment(\.scenePhase) private var scenePhase
    private var mayLoadArtwork: Bool { active && scenePhase == .active && !playback.isPlaying }
    @AppStorage(HarborProfiles.scoped("harbor.region")) private var region = "US"
    @State private var logos: [Int: URL] = [:]
    @State private var resolvedRegion: String?

    private var padding: CGFloat { horizontalSizeClass == .regular ? 28 : 16 }

    private var providers: [TMDBStreamingProvider] {
        animeOnly ? TMDBStreamingProvider.anime : TMDBStreamingProvider.all
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HarborSectionHeader(title: HarborLocalization.text(animeOnly ? "Anime streaming services" : "Your Streaming"))
                .padding(.horizontal, padding)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 11) {
                    ForEach(providers) { provider in
                        NavigationLink {
                            TMDBServiceView(provider: provider, animeOnly: animeOnly)
                        } label: {
                            TMDBProviderCard(
                                provider: provider,
                                logo: provider.providerIDs.compactMap { logos[$0] }.first,
                                apiKey: settings.apiKey, region: region, animeOnly: animeOnly,
                                animatesBackdrop: provider.id == providers.first?.id
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, padding)
            }
        }
        .environment(\.harborTabActive, mayLoadArtwork)
        .task(id: [String(mayLoadArtwork), settings.apiKey, region]) {
            guard mayLoadArtwork, settings.hasAPIKey, resolvedRegion != region else { return }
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
    let apiKey: String
    let region: String
    var animeOnly = false
    /// Only the leading card runs the slow backdrop drift; several concurrent
    /// continuous animations used to compete for main-thread and GPU time.
    var animatesBackdrop = false
    @Environment(\.harborTabActive) private var active
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var playback = HarborPlaybackActivity.shared
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @AppStorage("harbor.appearance.reducedEffects") private var reducedEffects = false
    @AppStorage("harbor.appearance.animateProviderCards") private var animateCards = true
    @State private var backdrop: URL?
    @State private var zoom = false
    @State private var visible = false
    @State private var loadedRegion: String?

    private var accent: Color { Color(harborHex: provider.tintHex) }

    private var mayAnimate: Bool {
        animatesBackdrop && visible && active && scenePhase == .active
            && !reduceMotion && !lowPower && !playback.isPlaying && !reducedEffects && animateCards
    }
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
            GeometryReader { geometry in
                ZStack {
                    Theme.surface
                    HarborArtwork(url: backdrop, pointLimit: 260) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .scaleEffect(zoom ? 1.09 : 1)
                    LinearGradient(
                        colors: [.black.opacity(0.7), .black.opacity(0.28), .black.opacity(0.85)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [accent.opacity(0.55), accent.opacity(0.12), .clear],
                        center: zoom ? .bottomTrailing : .topLeading,
                        startRadius: 0, endRadius: geometry.size.width * 0.85
                    )
                }
                .clipped()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onAppear { visible = true }
        .onDisappear { visible = false; zoom = false }
        .task(id: [region, String(active), String(apiKey.isEmpty), String(animeOnly)]) {
            guard active, !apiKey.isEmpty, loadedRegion != region else { return }
            do {
                let image = try await TMDBClient.shared.serviceBackdrop(
                    apiKey: apiKey, provider: provider, region: region, animeOnly: animeOnly
                )
                guard !Task.isCancelled else { return }
                withAnimation(mayAnimate ? .easeOut(duration: 0.35) : nil) { backdrop = image }
                loadedRegion = region
            } catch {
                // A failed request can retry on the next activation.
            }
        }
        .task(id: mayAnimate && backdrop != nil) {
            zoom = false
            guard mayAnimate else { return }
            withAnimation(.easeInOut(duration: 9)) { zoom = true }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18).strokeBorder(
                LinearGradient(colors: [accent.opacity(0.9), .white.opacity(0.13), accent.opacity(0.72)],
                               startPoint: zoom ? .bottomTrailing : .topLeading,
                               endPoint: zoom ? .topLeading : .bottomTrailing),
                lineWidth: 1
            )
            .allowsHitTesting(false)
        }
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
