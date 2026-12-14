import SwiftUI
import UIKit

private enum SettingsCategory: String, CaseIterable, Hashable, Identifiable {
    case account, addons, player, subtitles, appearance, metadata, debrid, storage, privacy, diagnostics, about

    var id: String { rawValue }

    var label: (String, String) {
        switch self {
        case .account: return ("Account and profiles", "person.crop.circle")
        case .addons: return ("Addons", "puzzlepiece.extension")
        case .player: return ("Playback Options", "play.rectangle")
        case .subtitles: return ("Subtitles", "captions.bubble")
        case .appearance: return ("Appearance", "paintbrush")
        case .metadata: return ("Metadata providers", "film.stack")
        case .debrid: return ("Streaming & Debrid", "wand.and.stars")
        case .storage: return ("Performance and storage", "internaldrive")
        case .privacy: return ("Privacy", "hand.raised")
        case .diagnostics: return ("Diagnostics", "waveform.path.ecg")
        case .about: return ("About", "info.circle")
        }
    }
}

struct SettingsView: View {
    var backControl: AnyView? = nil
    @ObservedObject private var profiles = HarborProfiles.shared
    @Environment(\.harborTabReselect) private var tabReselect
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        HarborPageHeader(title: HarborLocalization.text("Settings"))
                            .accessibilityIdentifier("harbor.settings.header")
                        Spacer(minLength: 8)
                        backControl
                    }
                    HStack(spacing: 12) {
                        ProfileAvatar(link: profiles.active.avatarLink, symbol: profiles.active.symbol)
                            .frame(width: 40, height: 40)
                        Text(profiles.active.displayTitle).font(.headline)
                    }
                    VStack(spacing: 0) {
                        ForEach(SettingsCategory.allCases) { category in
                            NavigationLink(value: category) {
                                HStack {
                                    Label(HarborLocalization.text(category.label.0), systemImage: category.label.1)
                                        .harborFont(.control)
                                    Spacer()
                                    Image(systemName: "chevron.forward").font(.caption)
                                }
                                .padding(.vertical, 13)
                                .padding(.horizontal, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(category == .metadata
                                ? "harbor.settings.metadataProviders" : "harbor.settings.section." + category.id)
                            if category != .about { Divider() }
                        }
                    }
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .id("harbor-tab-start")
            }
            .scrollIndicators(.hidden)
            .background(Color.black)
            .modifier(HarborTabScrollTop())
            .onChange(of: tabReselect) { _ in if !path.isEmpty { path = NavigationPath() } }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SettingsCategory.self) { category in
                destination(category)
                    .navigationTitle(HarborLocalization.text(category.label.0))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.visible, for: .navigationBar)
            }
            .onAppear {
                AnalyticsService.shared.setCurrentScreen(.settings, screenClass: "SettingsView")
            }
        }
    }

    @ViewBuilder
    private func destination(_ category: SettingsCategory) -> some View {
        switch category {
        case .account: AccountSettingsPage()
        case .addons: AddonsView()
        case .player: PlaybackPreferencesPage(subtitles: false)
        case .subtitles: PlaybackPreferencesPage(subtitles: true)
        case .appearance: AppearanceSettingsPage()
        case .metadata:
            if ProfileConfiguration.supports(profiles.active) {
                ProfileExperienceSettings(profile: profiles.active)
            } else {
                MetadataSettingsPage()
            }
        case .debrid: DebridSetupView()
        case .storage: SettingsStoragePage()
        case .privacy: PrivacySettingsPage()
        case .diagnostics:
            SettingsList {
                NavigationLink(HarborLocalization.text("Playback diagnostics")) { PlaybackDiagnosticsView() }
                    .accessibilityIdentifier("harbor.settings.playbackDiagnostics")
                NavigationLink(HarborLocalization.text("Performance diagnostics")) { PerformanceDiagnosticsView() }
                    .accessibilityIdentifier("harbor.settings.performanceDiagnostics")
            }
        case .about:
            SettingsList {
                HarborWordmark()
                LabeledRow(label: HarborLocalization.text("Version"), value: HarborBuildInfo.version)
                LabeledRow(label: HarborLocalization.text("Build"), value: HarborBuildInfo.build)
                LabeledRow(label: "Git", value: HarborBuildInfo.gitCommit)
                LabeledRow(label: HarborLocalization.text("Player"), value: "VLC")
                Link("Harbor iOS", destination: URL(string: "https://github.com/Kkhalid07/harbor-ios")!)
                Link(HarborLocalization.text("Harbor uses the TMDB API and is not endorsed or certified by TMDB."),
                     destination: URL(string: "https://www.themoviedb.org")!)
            }
        }
    }
}

private struct SettingsList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        List {
            content.listRowBackground(Theme.surface)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .background(Color.black)
    }
}

private struct AccountSettingsPage: View {
    @ObservedObject private var auth = AuthStore.shared
    @State private var confirmSignOut = false

    var body: some View {
        SettingsList {
            if let user = auth.user {
                LabeledRow(label: "Stremio", value: user.displayName)
                Text(user.email).font(.caption)
                Button(HarborLocalization.text("Sign Out"), role: .destructive) { confirmSignOut = true }
            } else {
                Text(HarborLocalization.text("Not signed in"))
            }
            HarborProfileButton()
        }
        .confirmationDialog(HarborLocalization.text("Sign out of Stremio?"), isPresented: $confirmSignOut) {
            Button(HarborLocalization.text("Sign Out"), role: .destructive) { auth.signOut() }
        }
    }
}

private struct PlaybackPreferencesPage: View {
    let subtitles: Bool
    @State private var prefs = PlayerPreferences.load()

    var body: some View {
        SettingsList {
            if subtitles {
                Toggle(HarborLocalization.text("Prefer Arabic subtitles"), isOn: Binding(
                    get: { prefs.preferredSubtitleLanguage == "ar" },
                    set: { prefs.preferredSubtitleLanguage = $0 ? "ar" : "" }
                ))
                Picker(HarborLocalization.text("Subtitle color"), selection: $prefs.subtitleColor) {
                    ForEach(SubtitleTextColor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                labeledSlider("Subtitle size", value: $prefs.subtitleScale, range: 50...200)
                labeledSlider("Subtitle position", value: $prefs.subtitlePosition, range: 0...300)
                labeledSlider("Subtitle delay", value: $prefs.subtitleDelay, range: -10...10)
                Text(HarborLocalization.text("Subtitle preview"))
                    .foregroundColor(prefs.subtitleColor == .yellow ? .yellow : .white)
                    .font(.system(size: CGFloat(18 * prefs.subtitleScale / 100)))
                Button(HarborLocalization.text("Reset subtitle settings")) {
                    let defaults = PlayerPreferences.defaults
                    prefs.subtitleScale = defaults.subtitleScale
                    prefs.subtitlePosition = defaults.subtitlePosition
                    prefs.subtitleDelay = defaults.subtitleDelay
                    prefs.subtitleColor = defaults.subtitleColor
                    prefs.preferredSubtitleLanguage = defaults.preferredSubtitleLanguage
                }
            } else {
                Picker(HarborLocalization.text("Playback speed"), selection: $prefs.rate) {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) {
                        Text(String(format: "%g×", $0)).tag($0)
                    }
                }
                Picker(HarborLocalization.text("Aspect ratio"), selection: $prefs.aspectRatio) {
                    ForEach(VideoAspectRatio.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
        }
        .onChange(of: prefs) { $0.save() }
    }

    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            LabeledRow(label: HarborLocalization.text(title), value: String(format: "%g", value.wrappedValue))
            Slider(value: value, in: range, step: 0.5)
                .accessibilityLabel(HarborLocalization.text(title))
        }
    }
}

private struct AppearanceSettingsPage: View {
    @AppStorage(HarborLaunchSound.preferenceKey) private var launchSound = HarborLaunchSound.defaultEnabled
    @AppStorage("harbor.appearance.reducedEffects") private var reducedEffects = false
    @AppStorage("harbor.appearance.animateProviderCards") private var animateCards = true
    @AppStorage(HarborTypography.preferenceKey) private var fontName = ""
    @Environment(\.harborFontName) private var activeFontName
    @State private var fontPicker = false
    @State private var launchPreviewMessage: String?

    var body: some View {
        SettingsList {
            HarborLanguagePicker()
            LabeledRow(label: HarborLocalization.text("App font"),
                       value: activeFontName ?? HarborLocalization.text("System font"))
            Button(HarborLocalization.text("Choose installed font")) { fontPicker = true }
                .accessibilityIdentifier("harbor.settings.chooseFont")
            if !fontName.isEmpty {
                Button(HarborLocalization.text("Use system font")) { fontName = "" }
            }
            Toggle(HarborLocalization.text("Reduce visual effects"), isOn: $reducedEffects)
            Toggle(HarborLocalization.text("Animate streaming cards"), isOn: $animateCards)
                .disabled(reducedEffects)
            Toggle(HarborLocalization.text("Startup sound"), isOn: $launchSound)
                .accessibilityIdentifier("harbor.settings.launchSound")
            Button(HarborLocalization.text("Preview opening sound")) {
                Task {
                    switch await HarborLaunchSound.playIfAppropriate() {
                    case .started: launchPreviewMessage = nil
                    case .otherAudio: launchPreviewMessage = "Other audio is playing."
                    case .unavailable: launchPreviewMessage = "The opening sound could not be played."
                    }
                }
            }
            if let launchPreviewMessage { Text(HarborLocalization.text(launchPreviewMessage)) }
        }
        .sheet(isPresented: $fontPicker) {
            HarborInstalledFontPicker { name in
                if let name { fontName = name }
                fontPicker = false
            }
        }
    }
}

private struct MetadataSettingsPage: View {
    @ObservedObject private var tmdb = TMDBSettingsStore.shared
    @Environment(\.harborCatalogRegion) private var region

    private var regionBinding: Binding<String> {
        let profiles = HarborProfiles.shared
        let profileID = profiles.activeID
        return Binding(
            get: { region },
            set: { profiles.setCatalogRegion($0, for: profileID) }
        )
    }

    private let regions = ["US", "UK", "CA", "AU", "DE", "FR", "ES", "IT", "NL", "BR", "MX", "AR", "JP", "KR", "SE", "PL"]

    var body: some View {
        SettingsList {
            NavigationLink {
                TMDBSetupView()
            } label: {
                LabeledRow(label: "TMDB", value: tmdb.connectionState.title)
            }
            Picker(HarborLocalization.text("Catalog Region"), selection: regionBinding) {
                ForEach(regions, id: \.self) { Text($0).tag($0) }
            }
            .accessibilityIdentifier("harbor.settings.catalogRegion")
            .accessibilityValue(region)
        }
    }
}

private struct PrivacySettingsPage: View {
    @AppStorage(AnalyticsService.collectionPreferenceKey) private var analyticsEnabled = true

    var body: some View {
        SettingsList {
            Toggle(HarborLocalization.text("Share anonymous analytics"), isOn: $analyticsEnabled)
            Text(HarborLocalization.text("Shares privacy-safe usage, crash, and performance diagnostics. Harbor never sends credentials, private URLs, stream links, or raw searches."))
        }
        .onChange(of: analyticsEnabled) { AnalyticsService.shared.setCollectionEnabledByUser($0) }
    }
}

private struct SettingsStoragePage: View {
    @State private var images: HarborImageCacheState?
    @State private var subtitles: Int?
    @State private var clearing = false

    var body: some View {
        SettingsList {
            if let images {
                LabeledRow(label: HarborLocalization.text("Image memory cache"),
                           value: ByteCountFormatter.string(fromByteCount: Int64(images.bytes), countStyle: .memory))
            }
            if let subtitles {
                LabeledRow(label: HarborLocalization.text("Subtitle cache"),
                           value: ByteCountFormatter.string(fromByteCount: Int64(subtitles), countStyle: .file))
            }
            Button(HarborLocalization.text("Clear temporary caches")) {
                clearing = true
                Task {
                    await ArtworkLoader.shared.purgeMemory()
                    await SubtitleFileCache.shared.clearUnused()
                    await refresh()
                    clearing = false
                }
            }
            .disabled(clearing)
        }
        .task { await refresh() }
    }

    private func refresh() async {
        images = await PerformanceDiagnostics.shared.imageCacheState()
        subtitles = await SubtitleFileCache.shared.storedBytes()
    }
}

private struct PlaybackDiagnosticsView: View {
    @ObservedObject private var diagnostics = PlaybackDiagnostics.shared

    var body: some View {
        List {
            Text(diagnostics.report)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
            Button(HarborLocalization.text("Copy diagnostics report")) {
                UIPasteboard.general.string = diagnostics.report
            }
        }
        .navigationTitle(HarborLocalization.text("Playback diagnostics"))
    }
}
