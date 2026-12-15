import Foundation
import SwiftUI
import UIKit

private enum SettingsCategory: String, CaseIterable, Hashable, Identifiable {
    case account, playback, languages, sources, appearance, notifications, system, help, updates

    var id: String { rawValue }

    var label: (title: String, icon: String) {
        switch self {
        case .account: return ("Account and setup", "person.crop.circle")
        case .playback: return ("Playback Options", "play.rectangle")
        case .languages: return ("Languages", "globe")
        case .sources: return ("Sources and library", "books.vertical")
        case .appearance: return ("Appearance", "paintbrush")
        case .notifications: return ("Notifications", "bell")
        case .system: return ("System", "gearshape")
        case .help: return ("Help and about", "info.circle")
        case .updates: return ("Updates and backup", "arrow.clockwise")
        }
    }
}

private enum SettingsPage: String, Hashable {
    case stremio, player, playerCustomization, subtitles, addons, metadata, content, debrid, p2p, library, storage, privacy, diagnostics, about

    var label: (title: String, icon: String) {
        switch self {
        case .stremio: return ("Stremio account", "person.crop.circle")
        case .player: return ("Playback Options", "play.rectangle")
        case .playerCustomization: return ("Player Customization", "slider.horizontal.3")
        case .subtitles: return ("Subtitles", "captions.bubble")
        case .addons: return ("Addons", "puzzlepiece.extension")
        case .metadata: return ("Metadata providers", "film.stack")
        case .content: return ("Content preferences", "slider.horizontal.3")
        case .p2p: return ("P2P Engine", "network")
        case .debrid: return ("Streaming & Debrid", "wand.and.stars")
        case .library: return ("Library", "books.vertical")
        case .storage: return ("Performance and storage", "internaldrive")
        case .privacy: return ("Privacy", "hand.raised")
        case .diagnostics: return ("Diagnostics", "waveform.path.ecg")
        case .about: return ("About", "info.circle")
        }
    }

    var accessibilityID: String {
        self == .metadata ? "harbor.settings.metadataProviders" : "harbor.settings.section." + rawValue
    }
}

private enum SettingsRoute: Hashable {
    case category(SettingsCategory)
    case page(SettingsPage)
}

struct SettingsView: View {
    @ObservedObject private var profiles = HarborProfiles.shared
    @Environment(\.locale) private var locale
    @State private var path: [SettingsRoute]
    let hidesBack: Bool
    let onClose: () -> Void
    let onProfileCreated: (UUID) -> Void

    init(hidesBack: Bool, onClose: @escaping () -> Void, onProfileCreated: @escaping (UUID) -> Void) {
        self.hidesBack = hidesBack
        self.onClose = onClose
        self.onProfileCreated = onProfileCreated
        _path = State(initialValue: [])
    }

    private func localized(_ key: String) -> String {
        HarborLocalization.translation(key, language: HarborLanguage(rawValue: locale.identifier) ?? .english)
    }

    private var canConfigureMetadata: Bool {
        !profiles.active.enabledKinds.isDisjoint(with: [.cinema, .anime])
    }

    private var canPlayVideo: Bool {
        !profiles.active.enabledKinds.isDisjoint(with: [.cinema, .anime, .live])
    }

    var body: some View {
        NavigationStack(path: $path) {
            indexPage
                .navigationDestination(for: SettingsRoute.self) { route in
                    destination(route)
                }
        }
    }

    @ViewBuilder
    private func destination(_ route: SettingsRoute) -> some View {
        switch route {
        case .category(let category):
            categoryPage(category)
                .navigationTitle(localized(category.label.title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
        case .page(let page):
            leafPage(page)
                .navigationTitle(localized(page.label.title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
        }
    }

    private var indexPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    HarborPageHeader(title: localized("Settings"))
                        .accessibilityIdentifier("harbor.settings.header")
                    Spacer(minLength: 8)
                    Button(action: onClose) {
                        Image(systemName: "chevron.backward")
                            .frame(width: 48, height: 48)
                            .background { HarborFloatingSurface(radius: 24) }
                    }
                    .harborMotionAnchor(.settingsBack)
                    .opacity(hidesBack ? 0 : 1)
                    .accessibilityLabel(localized("Back"))
                    .accessibilityIdentifier("harbor.settings.close")
                }
                VStack(spacing: 0) {
                    ForEach(SettingsCategory.allCases.filter { $0 != .playback || canPlayVideo }) { category in
                        NavigationLink(value: SettingsRoute.category(category)) {
                            SettingsRow(title: category.label.title, icon: category.label.icon)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("harbor.settings.category." + category.id)
                        if category != .updates { Divider().padding(.leading, 54) }
                    }
                }
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .id("harbor-tab-start")
        }
        .scrollIndicators(.hidden)
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            AnalyticsService.shared.setCurrentScreen(.settings, screenClass: "SettingsView")
        }
    }

    @ViewBuilder
    private func categoryPage(_ category: SettingsCategory) -> some View {
        switch category {
        case .account:
            AccountSetupPage(onProfileCreated: onProfileCreated)
        case .playback:
            SettingsList {
                pageLink(.player)
                pageLink(.playerCustomization)
                pageLink(.debrid)
                pageLink(.p2p)
            }
        case .languages:
            SettingsList {
                HarborLanguagePicker().accessibilityIdentifier("harbor.settings.interfaceLanguage")
                if canPlayVideo { pageLink(.subtitles) }
            }
        case .sources:
            SettingsList {
                pageLink(.addons)
                if canConfigureMetadata { pageLink(.metadata) }
                if ProfileConfiguration.supports(profiles.active) { pageLink(.content) }
                pageLink(.library)
            }
        case .appearance:
            AppearanceSettingsPage()
        case .notifications:
            SettingsList {
                Text(HarborLocalization.text("Harbor does not send notifications yet."))
                    .foregroundStyle(.secondary)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: url) {
                        Label(HarborLocalization.text("Open iOS settings"), systemImage: "gearshape")
                    }
                }
            }
        case .system:
            SettingsList {
                pageLink(.storage)
                pageLink(.privacy)
                pageLink(.diagnostics)
            }
        case .help:
            SettingsList {
                pageLink(.about)
                Link(destination: URL(string: "https://github.com/Kkhalid07/harbor-ios/issues")!) {
                    Label(HarborLocalization.text("Report an issue"), systemImage: "questionmark.circle")
                }
            }
        case .updates:
            SettingsList {
                Link(destination: URL(string: "https://github.com/Kkhalid07/harbor-ios/releases")!) {
                    Label(HarborLocalization.text("Version history"), systemImage: "arrow.clockwise")
                }
                Text(HarborLocalization.text("Harbor syncs eligible library items through Stremio. Local profile data and preferences are stored on this device."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func pageLink(_ page: SettingsPage) -> some View {
        NavigationLink(value: SettingsRoute.page(page)) {
            SettingsRow(title: page.label.title, icon: page.label.icon, showsChevron: false)
        }
        .accessibilityIdentifier(page.accessibilityID)
    }

    @ViewBuilder
    private func leafPage(_ page: SettingsPage) -> some View {
        switch page {
        case .stremio: AccountSettingsPage()
        case .player: PlaybackPreferencesPage(subtitles: false, profileID: profiles.activeID).id(profiles.activeID)
        case .playerCustomization: PlayerCustomizationView(profileID: profiles.activeID).id(profiles.activeID)
        case .subtitles: PlaybackPreferencesPage(subtitles: true, profileID: profiles.activeID).id(profiles.activeID)
        case .addons: AddonsView()
        case .metadata:
            if ProfileConfiguration.supports(profiles.active) {
                ProfileExperienceSettings(profile: profiles.active, section: .providers)
                    .id(profiles.activeID)
            } else {
                MetadataSettingsPage()
            }
        case .content:
            ProfileExperienceSettings(profile: profiles.active, section: .content)
                .id(profiles.activeID)
        case .debrid: DebridSetupView()
        case .p2p: P2PSettingsView(profile: profiles.activeID).id(profiles.activeID)
        case .library: LibrarySettingsPage()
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

private struct SettingsRowChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .accessibilityHidden(true)
    }
}

private struct SettingsRow: View {
    @Environment(\.locale) private var locale
    let title: String
    let icon: String
    var showsChevron = true

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .frame(width: 28)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityHidden(true)
            Text(HarborLocalization.translation(title, language: HarborLanguage(rawValue: locale.identifier) ?? .english))
                .harborFont(.control)
            Spacer(minLength: 8)
            if showsChevron { SettingsRowChevron() }
        }
        .frame(minHeight: 48)
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
    }
}

private struct AccountSetupPage: View {
    @ObservedObject private var profiles = HarborProfiles.shared
    let onProfileCreated: (UUID) -> Void
    @State private var presentation: Presentation?
    @State private var createdProfile: UUID?

    private enum Presentation: String, Identifiable {
        case edit, manage
        var id: Self { self }
    }

    var body: some View {
        SettingsList {
            Button { if presentation == nil { presentation = .edit } } label: {
                SettingsRow(title: "Your profile", icon: "person.crop.circle", showsChevron: false)
            }
            .accessibilityIdentifier("harbor.settings.yourProfile")
            Button { if presentation == nil { presentation = .manage } } label: {
                SettingsRow(title: "Profiles", icon: "person.2", showsChevron: false)
            }
            .accessibilityIdentifier("harbor.settings.manageProfiles")
            NavigationLink(value: SettingsRoute.page(.stremio)) {
                SettingsRow(title: "Stremio account", icon: "person.badge.key", showsChevron: false)
            }
            .accessibilityIdentifier(SettingsPage.stremio.accessibilityID)
        }
        .sheet(item: $presentation, onDismiss: {
            guard let id = createdProfile else { return }
            createdProfile = nil
            onProfileCreated(id)
        }) { item in
            switch item {
            case .edit: HarborProfileEditor(profile: profiles.active) { _ in }
            case .manage:
                HarborProfilesSheet(managesProfiles: true, onSheetSelection: { createdProfile = $0 })
            }
        }
    }
}

private struct LibrarySettingsPage: View {
    @ObservedObject private var auth = AuthStore.shared
    @ObservedObject private var library = LibraryStore.shared
    @State private var syncTask: Task<Void, Never>?

    var body: some View {
        SettingsList {
            Button(HarborLocalization.text("Refresh library")) {
                guard let key = auth.authKey, syncTask == nil else { return }
                syncTask = Task {
                    await library.refresh(authKey: key, force: true)
                    if !Task.isCancelled { syncTask = nil }
                }
            }
            .disabled(auth.authKey == nil || syncTask != nil)
            if let message = library.errorMessage { Text(message).foregroundStyle(.secondary) }
        }
        .onDisappear {
            syncTask?.cancel()
            syncTask = nil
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
        .background(Theme.background)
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
        }
        .confirmationDialog(HarborLocalization.text("Sign out of Stremio?"), isPresented: $confirmSignOut) {
            Button(HarborLocalization.text("Sign Out"), role: .destructive) { auth.signOut() }
        }
    }
}

private struct PlaybackPreferencesPage: View {
    let subtitles: Bool
    let profileID: UUID
    @State private var prefs: PlayerPreferences

    init(subtitles: Bool, profileID: UUID) {
        self.subtitles = subtitles
        self.profileID = profileID
        _prefs = State(initialValue: PlayerPreferences.load(profileID: profileID))
    }

    var body: some View {
        SettingsList {
            if subtitles {
                Picker(HarborLocalization.text("Preferred subtitle language"), selection: $prefs.preferredSubtitleLanguage) {
                    Text(HarborLocalization.text("Default track selection")).tag("")
                    Text(SubtitleLanguages.displayName(for: "ar")).tag("ar")
                    Text(SubtitleLanguages.displayName(for: "en")).tag("en")
                }
                Picker(HarborLocalization.text("Subtitle color"), selection: $prefs.subtitleColor) {
                    ForEach(SubtitleTextColor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                labeledSlider("Subtitle size", value: $prefs.subtitleScale, range: 50...200)
                labeledSlider("Subtitle position", value: $prefs.subtitlePosition, range: 0...300)
                labeledSlider("Subtitle delay", value: $prefs.subtitleDelay, range: -SubtitleCue.maximumOffset...SubtitleCue.maximumOffset)
                SubtitleStyleControls(style: $prefs.subtitleStyle)
                SubtitleStylePreview(scale: prefs.subtitleScale, position: prefs.subtitlePosition,
                                     textColor: prefs.subtitleColor, style: prefs.subtitleStyle)
                Button(HarborLocalization.text("Reset subtitle settings")) {
                    let defaults = PlayerPreferences.defaults
                    prefs.subtitleScale = defaults.subtitleScale
                    prefs.subtitlePosition = defaults.subtitlePosition
                    prefs.subtitleDelay = defaults.subtitleDelay
                    prefs.subtitleColor = defaults.subtitleColor
                    prefs.subtitleStyle = defaults.subtitleStyle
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
        .onChange(of: prefs) { $0.save(profileID: profileID) }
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
    @AppStorage(HarborColorMode.key) private var colorMode: HarborColorMode = .dark
    @Environment(\.colorScheme) private var currentScheme
    @AppStorage("harbor.appearance.reducedEffects") private var reducedEffects = false
    @AppStorage("harbor.appearance.animateProviderCards") private var animateCards = true
    @AppStorage(HarborAppearance.key) private var appearanceData = Data()

    private var appearance: HarborAppearance { HarborAppearance(data: appearanceData) }

    private func setting<T>(_ key: WritableKeyPath<HarborAppearance, T>) -> Binding<T> {
        Binding(get: { appearance[keyPath: key] }, set: {
            var value = appearance
            value[keyPath: key] = $0
            appearanceData = value.data
        })
    }

    var body: some View {
        SettingsList {
            colorModeControls
            Toggle(HarborLocalization.text("Reduce visual effects"), isOn: $reducedEffects)
            Toggle(HarborLocalization.text("Animate streaming cards"), isOn: $animateCards)
                .disabled(reducedEffects)
            Toggle(HarborLocalization.text("Interface animations"), isOn: setting(\.animates))
            Toggle(HarborLocalization.text("Interface haptics"), isOn: setting(\.haptics))
            appearanceSlider("Animation speed", value: setting(\.speed), range: 0.65...1.5)
            appearanceSlider("Spring bounce", value: setting(\.bounce), range: 0...0.25)
            appearanceSlider("Tab bar opacity", value: setting(\.barOpacity), range: 0.45...0.97)
            appearanceSlider("Tab bar height", value: setting(\.barHeight), range: 52...72)
            appearanceSlider("Tab icon size", value: setting(\.iconSize), range: 17...25)
            tintPicker("Active tab color", selection: setting(\.activeTint))
            tintPicker("Inactive tab color", selection: setting(\.inactiveTint))
            Toggle(HarborLocalization.text("Show tab labels"), isOn: setting(\.showsLabels))
            HStack(spacing: 0) {
                ForEach(HarborTab.allCases) { tab in
                    VStack(spacing: 4) {
                        Image(systemName: tab == .home ? tab.icons.selected : tab.icons.normal)
                            .font(.system(size: appearance.iconSize))
                        if appearance.showsLabels { Text(tab.title).harborFont(.tab).lineLimit(1) }
                    }
                    .foregroundStyle(tab == .home ? appearance.activeTint.color : appearance.inactiveTint.color)
                    .frame(maxWidth: .infinity, minHeight: appearance.barHeight)
                }
            }
            .background { HarborFloatingSurface(radius: 27).environment(\.harborAppearance, appearance) }
            .accessibilityHidden(true)
            Button(HarborLocalization.text("Reset interface appearance")) {
                appearanceData = HarborAppearance().data
                colorMode = .dark
            }
        }
    }

    @ViewBuilder
    private var colorModeControls: some View {
        Picker(HarborLocalization.text("Appearance"), selection: $colorMode) {
            ForEach(HarborColorMode.allCases, id: \.self) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .accessibilityIdentifier("harbor.settings.colorMode")
        Button {
            colorMode = currentScheme == .dark ? .light : .dark
        } label: {
            let dark = currentScheme == .dark
            Label(HarborLocalization.text(dark ? "Switch to light mode" : "Switch to dark mode"),
                  systemImage: dark ? "sun.max" : "moon")
        }
        .accessibilityIdentifier("harbor.settings.toggleColorMode")
    }

    private func appearanceSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            Text(HarborLocalization.text(title))
            Slider(value: value, in: range).accessibilityLabel(HarborLocalization.text(title))
        }
    }

    private func tintPicker(_ title: String, selection: Binding<HarborAppearance.Tint>) -> some View {
        Picker(HarborLocalization.text(title), selection: selection) {
            ForEach(HarborAppearance.Tint.allCases, id: \.self) {
                Text(HarborLocalization.text($0.rawValue)).tag($0)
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
