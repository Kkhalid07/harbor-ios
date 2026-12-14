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
    @State private var rowVisible = false
    @State private var visibleProviders = Set<String>()

    private var animatedProvider: String? {
        guard rowVisible else { return nil }
        return providers.first { visibleProviders.contains($0.id) }?.id
    }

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
                                animatesLight: provider.id == animatedProvider
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("harbor.provider.\(provider.id)")
                        .modifier(ProviderCardVisibility { visible in
                            if visible { visibleProviders.insert(provider.id) }
                            else { visibleProviders.remove(provider.id) }
                        })
                    }
                }
                .padding(.horizontal, padding)
            }
        }
        .modifier(ProviderCardVisibility { rowVisible = $0 })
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

private struct ProviderCardVisibility: ViewModifier {
    let changed: (Bool) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollVisibilityChange(threshold: 0.6, changed)
        } else {
            content.onAppear { changed(true) }.onDisappear { changed(false) }
        }
    }
}

private struct TMDBProviderCard: View {
    let provider: TMDBStreamingProvider
    let logo: URL?
    let animatesLight: Bool
    @Environment(\.harborTabActive) private var active
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @AppStorage("harbor.appearance.reducedEffects") private var reducedEffects = false
    @AppStorage("harbor.appearance.animateProviderCards") private var animateCards = true
    @State private var illuminated = false

    private var accent: Color { Color(harborHex: provider.tintHex) }
    private var mayAnimate: Bool {
        animatesLight && active && !reduceMotion && !reduceTransparency && !lowPower
            && !reducedEffects && animateCards
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        HarborArtwork(url: logo, pointLimit: 76) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Text(provider.name)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
        }
        .foregroundStyle(.white)
        .frame(width: horizontalSizeClass == .regular ? 232 : 176,
               height: horizontalSizeClass == .regular ? 130 : 99)
        .background {
            if reduceTransparency {
                Theme.surface
            } else {
                ZStack {
                    Color(harborHex: "111114")
                    LinearGradient(colors: [.white.opacity(0.12), .clear, .black.opacity(0.7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    RadialGradient(colors: [accent.opacity(0.54), accent.opacity(0.13), .clear],
                                   center: .bottomTrailing, startRadius: 2, endRadius: 144)
                    LinearGradient(colors: [.clear, accent.opacity(0.20), .white.opacity(0.12), .clear],
                                   startPoint: .bottomLeading, endPoint: .topTrailing)
                        .scaleEffect(x: 0.7, y: 1)
                        .offset(x: illuminated ? 46 : -46)
                        .opacity(illuminated ? 0.9 : 0.35)
                }
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                LinearGradient(colors: [accent.opacity(0.74), .white.opacity(0.12), accent.opacity(0.63)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1
            )
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .accessibilityLabel(provider.name)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: mayAnimate) {
            guard mayAnimate else {
                illuminated = false
                return
            }
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 3.8)) { illuminated.toggle() }
                do { try await Task.sleep(nanoseconds: 3_800_000_000) }
                catch { return }
            }
        }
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
                        .accessibilityIdentifier("harbor.provider.\(provider.id)")
                        .modifier(ProviderCardVisibility { visible in
                            if visible { visibleProviders.insert(provider.id) }
                            else { visibleProviders.remove(provider.id) }
                        })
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
