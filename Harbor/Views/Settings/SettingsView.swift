import SwiftUI
import UIKit

struct SettingsView: View {
    var backControl: AnyView? = nil
    @ObservedObject private var auth = AuthStore.shared
    @ObservedObject private var tmdbSettings = TMDBSettingsStore.shared
    @AppStorage(HarborProfiles.scoped("harbor.region")) private var region = "US"
    @AppStorage(AnalyticsService.collectionPreferenceKey) private var analyticsEnabled = true
    @State private var launchPreviewMessage: String?
    @AppStorage(HarborLaunchSound.preferenceKey) private var launchSound = HarborLaunchSound.defaultEnabled
    @State private var confirmSignOut = false
    @Environment(\.harborTabReselect) private var tabReselect
    @State private var path = NavigationPath()

    private let regions = ["US", "UK", "CA", "AU", "DE", "FR", "ES", "IT", "NL", "BR", "MX", "IN", "JP", "KR", "SE", "PL"]

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Color.clear.frame(height: 0).id("harbor-tab-start")
                HStack {
                    // Keep the header identifier on the header itself. Applying
                    // it to the enclosing HStack propagated it to every child
                    // accessibility element and overwrote the return control's
                    // own identifier, which made the control untestable (and
                    // ambiguous for VoiceOver).
                    HarborPageHeader(title: HarborLocalization.text("Settings"))
                        .accessibilityIdentifier("harbor.settings.header")
                    Spacer(minLength: 8)
                    backControl
                }
                .listRowInsets(EdgeInsets(top: 18, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                Section {
                    HarborLanguagePicker()
                } header: {
                    Label(HarborLocalization.text("Language"), systemImage: "globe")
                }
                .listRowBackground(Theme.surface)

                Section(HarborLocalization.text("Account")) {
                    if let user = auth.user {
                        HStack(spacing: 12) {
                            HarborArtwork(url: URL(string: user.avatar ?? ""), pointLimit: 64) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    Image(systemName: "person.crop.circle.fill")
                                        .foregroundColor(Theme.accent)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(user.displayName)
                                    .font(.body.weight(.semibold))
                                Text(user.email)
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                            }
                        }
                        .padding(.vertical, 4)

                        Button(role: .destructive) {
                            confirmSignOut = true
                        } label: {
                            Label(HarborLocalization.text("Sign Out"), systemImage: "rectangle.portrait.and.arrow.forward")
                        }
                    } else {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.badge.xmark")
                                .font(.system(size: 36))
                                .foregroundColor(Theme.textSecondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(HarborLocalization.text("Not signed in"))
                                    .font(.body.weight(.semibold))
                                Text(HarborLocalization.text("Sign in to sync your library and addons."))
                                    .font(.caption)
                                    .foregroundColor(Theme.textSecondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listRowBackground(Theme.surface)

                if auth.isSignedIn {
                    Section(HarborLocalization.text("Services")) {
                        NavigationLink {
                            AddonsView()
                        } label: {
                            Label(HarborLocalization.text("Addons"), systemImage: "puzzlepiece.extension")
                        }
                        NavigationLink {
                            DebridSetupView()
                        } label: {
                            Label(HarborLocalization.text("Streaming & Debrid"), systemImage: "wand.and.stars")
                        }
                    }
                    .listRowBackground(Theme.surface)
                }

                Section(HarborLocalization.text("Metadata providers")) {
                    NavigationLink {
                        TMDBSetupView()
                    } label: {
                        HStack {
                            Label("TMDB", systemImage: "key.fill")
                            Spacer()
                            Text(tmdbSettings.hasAPIKey ? HarborLocalization.text("Connected") : HarborLocalization.text("Not connected"))
                                .font(.caption)
                                .foregroundColor(Theme.textSecondary)
                        }
                    }
                    .accessibilityIdentifier("harbor.settings.metadataProviders")

                    Picker(selection: $region) {
                        ForEach(regions, id: \.self) { code in
                            Text(code).tag(code)
                        }
                    } label: {
                        Label(HarborLocalization.text("Catalog Region"), systemImage: "globe")
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    Toggle(HarborLocalization.text("Share anonymous analytics"), isOn: $analyticsEnabled)
                } header: {
                    Text(HarborLocalization.text("Privacy"))
                } footer: {
                    Text(HarborLocalization.text("Shares privacy-safe usage, crash, and performance diagnostics. Harbor never sends credentials, private URLs, stream links, or raw searches."))
                }
                .listRowBackground(Theme.surface)

                Section(HarborLocalization.text("Playback Options")) {
                    NavigationLink(HarborLocalization.text("Playback diagnostics")) {
                        PlaybackDiagnosticsView()
                    }
                    .accessibilityIdentifier("harbor.settings.playbackDiagnostics")
                    NavigationLink(HarborLocalization.text("Performance diagnostics")) {
                        PerformanceDiagnosticsView()
                    }
                    .accessibilityIdentifier("harbor.settings.performanceDiagnostics")
                    Toggle(isOn: $launchSound) {
                        Label(HarborLocalization.text("Startup sound"), systemImage: "speaker.wave.2")
                    }
                    .accessibilityIdentifier("harbor.settings.launchSound")
                    Button {
                        switch HarborLaunchSound.playIfAppropriate() {
                        case .started: launchPreviewMessage = nil
                        case .otherAudio: launchPreviewMessage = "Other audio is playing."
                        case .unavailable: launchPreviewMessage = "The opening sound could not be played."
                        }
                    } label: {
                        Label(HarborLocalization.text("Preview opening sound"), systemImage: "speaker.wave.2")
                    }
                    if let launchPreviewMessage {
                        Text(HarborLocalization.text(launchPreviewMessage))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(Theme.surface)

                Section(HarborLocalization.text("About")) {
                    if let tmdbURL = URL(string: "https://www.themoviedb.org") {
                        Link(HarborLocalization.text("Harbor uses the TMDB API and is not endorsed or certified by TMDB."), destination: tmdbURL)
                            .font(.footnote)
                    }
                    LabeledRow(label: HarborLocalization.text("Version"), value: appVersion)
                    LabeledRow(label: HarborLocalization.text("Build"), value: appBuild)
                    LabeledRow(label: HarborLocalization.text("Player"), value: "VLC")
                }
                .listRowBackground(Theme.surface)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .modifier(HarborTabScrollTop())
            .onChange(of: tabReselect) { _ in if !path.isEmpty { path = NavigationPath() } }
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog(
                HarborLocalization.text("Sign out of Stremio?"),
                isPresented: $confirmSignOut,
                titleVisibility: .visible
            ) {
                Button(HarborLocalization.text("Sign Out"), role: .destructive) {
                    auth.signOut()
                }
                Button(HarborLocalization.text("Cancel"), role: .cancel) {
                }
            } message: {
                Text(HarborLocalization.text("Your library stays synced to your Stremio account."))
            }
            .onAppear {
                AnalyticsService.shared.setCurrentScreen(.settings, screenClass: "SettingsView")
            }
            .onChange(of: analyticsEnabled) { enabled in
                AnalyticsService.shared.setCollectionEnabledByUser(enabled)
            }
        }
    }

    private var appVersion: String {
        HarborBuildInfo.version
    }

    private var appBuild: String {
        HarborBuildInfo.build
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
