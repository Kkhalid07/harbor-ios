import MediaPlayer
import SwiftUI
import UIKit

@MainActor
struct PlayerOptionsSheet<Engine: PlaybackEngine>: View {
    @ObservedObject var player: Engine
    @ObservedObject var subtitleEngine: SubtitleEngine
    let subtitleUse: SubtitleUse
    let profileID: UUID
    let showsVolumeSlider: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var subtitleScale: Double
    @State private var subtitleVerticalPosition: Double
    @State private var subtitleColor: SubtitleTextColor
    @State private var subtitleStyle: SubtitleStyle
    @State private var isSelectingSubtitle = false
    @State private var brightness = Double(UIScreen.main.brightness)
    @State private var savedForNextVideo = false
    @State private var subtitleQuery = ""
    @State private var downloadTask: Task<Void, Never>?
    @State private var preferredLanguage: String
    @State private var selectionError: String?
    @State private var embeddedLanguageCodeByTrackID: [Int32: String]

    private let speeds: [Float] = [
        0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0, 3.5, 4.0,
    ]

    init(player: Engine, subtitleEngine: SubtitleEngine, subtitleUse: SubtitleUse,
         profileID: UUID, showsVolumeSlider: Bool) {
        self.player = player
        self.subtitleEngine = subtitleEngine
        self.subtitleUse = subtitleUse
        self.profileID = profileID
        self.showsVolumeSlider = showsVolumeSlider
        let stored = PlayerPreferences.load(profileID: profileID)
        _subtitleStyle = State(initialValue: stored.subtitleStyle)
        _preferredLanguage = State(initialValue: stored.preferredSubtitleLanguage)
        _subtitleScale = State(initialValue: player.subtitleScale)
        _subtitleColor = State(initialValue: player.subtitleColor)
        _subtitleVerticalPosition = State(initialValue: player.subtitleVerticalPosition)
        _embeddedLanguageCodeByTrackID = State(
            initialValue: Self.resolveEmbeddedLanguageCodes(player.subtitleTracks)
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                playbackSection
                    .listRowBackground(Theme.surface)
                audioSection
                    .listRowBackground(Theme.surface)
                subtitleSection
                    .listRowBackground(Theme.surface)
                subtitleTimingSection
                    .listRowBackground(Theme.surface)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .tint(Theme.accent)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .harborNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(HarborLocalization.text("Playback Options"))
                        .font(.headline)
                        .foregroundColor(Theme.textPrimary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(HarborLocalization.text("Done")) { dismiss() }
                        .accessibilityIdentifier("harbor.player.options.close")
                }
            }
            .onDisappear { downloadTask?.cancel() }
            .onChange(of: player.subtitleTracks) { tracks in
                embeddedLanguageCodeByTrackID = Self.resolveEmbeddedLanguageCodes(tracks)
            }
        }
    }

    private var playbackSection: some View {
        Section(HarborLocalization.text("Playback speed")) {
            Picker(HarborLocalization.text("Speed"), selection: Binding(
                get: { player.rate },
                set: { player.setRate($0) }
            )) {
                ForEach(speeds, id: \.self) { speed in
                    Text(String(format: "%.2fx", speed)).tag(speed)
                }
            }
            .pickerStyle(.menu)
            Picker(HarborLocalization.text("Video aspect ratio"), selection: Binding(
                get: { player.aspectRatio },
                set: { player.setAspectRatio($0) }
            )) {
                ForEach(VideoAspectRatio.allCases, id: \.self) { ratio in
                    Text(ratio.title).tag(ratio)
                }
            }
            VStack(alignment: .leading) {
                Text(HarborLocalization.text("Screen brightness"))
                Slider(value: $brightness, in: 0...1)
                    .accessibilityLabel(HarborLocalization.text("Screen brightness"))
                    .onChange(of: brightness) { UIScreen.main.brightness = CGFloat($0) }
            }
            if showsVolumeSlider {
                VStack(alignment: .leading) {
                    Text(HarborLocalization.text("System volume"))
                    PlayerVolumeView().frame(height: Theme.touchTarget)
                }
            }
            if player.chapterIndex >= 0 {
                Menu(HarborLocalization.text("Chapter %@", Int(player.chapterIndex) + 1)) {
                    Button(HarborLocalization.text("Previous chapter")) { player.moveChapter(forward: false) }
                        .disabled(player.chapterIndex == 0)
                    Button(HarborLocalization.text("Next chapter")) { player.moveChapter(forward: true) }
                }
            }
        }
    }

    @ViewBuilder
    private var audioSection: some View {
        Section {
            if player.audioTracks.isEmpty {
                Text(HarborLocalization.text("No selectable embedded audio tracks detected yet."))
                    .foregroundColor(.secondary)
            } else {
                ForEach(player.audioTracks) { track in
                    Button {
                        player.selectAudioTrack(track)
                    } label: {
                        optionLabel(track.name, selected: player.selectedAudioTrackId == track.id)
                    }
                }
            }
        } header: {
            Text(HarborLocalization.text("Audio track"))
                .accessibilityIdentifier("harbor.player.audio.heading")
        }
    }

    @ViewBuilder
    private var subtitleSection: some View {
        Section {
            Picker(HarborLocalization.text("Preferred subtitle language"), selection: $preferredLanguage) {
                Text(HarborLocalization.text("Default track selection")).tag("")
                Text(SubtitleLanguages.displayName(for: "ar")).tag("ar")
                Text(SubtitleLanguages.displayName(for: "en")).tag("en")
            }
            .onChange(of: preferredLanguage) { language in
                var preferences = PlayerPreferences.load(profileID: profileID)
                preferences.preferredSubtitleLanguage = language
                preferences.save(profileID: profileID)
                if !language.isEmpty, languageCodes.contains(language) {
                    selectPreferredSource(for: language)
                }
            }
            if languageCodes.count > 5 {
                TextField(HarborLocalization.text("Filter subtitle languages"), text: $subtitleQuery)
            }
            Button {
                cancelSubtitleDownload()
                player.disableSubtitles()
                selectionError = nil
            } label: {
                optionLabel(HarborLocalization.text("Off"), selected: player.selectedSubtitleTrackId == -1
                    && player.selectedExternalSubtitleLabel == nil)
            }

            if subtitleEngine.isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(HarborLocalization.text("Loading installed subtitle addons"))
                        .foregroundColor(.secondary)
                }
            }

            ForEach(filteredLanguageCodes, id: \.self) { code in
                Menu {
                    Button(HarborLocalization.text("Automatic · embedded first")) {
                        selectPreferredSource(for: code)
                    }

                    ForEach(embeddedTracks(for: code)) { track in
                        Button(HarborLocalization.text("Embedded · %@", track.name)) {
                            cancelSubtitleDownload()
                            player.selectEmbeddedSubtitle(track)
                            selectionError = nil
                        }
                    }

                    ForEach(subtitleEngine.options(for: code)) { subtitle in
                        Button("\(subtitle.addonName) · \(subtitle.displayName)") {
                            selectExternal(subtitle)
                        }
                    }
                } label: {
                    HStack {
                        Text(SubtitleLanguages.displayName(for: code))
                        Spacer()
                        if embeddedTracks(for: code).contains(where: { $0.id == player.selectedSubtitleTrackId }),
                           player.selectedExternalSubtitleLabel == nil {
                            Image(systemName: "checkmark").foregroundColor(Theme.accent)
                        }
                        Text(sourceSummary(for: code))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            if let selected = player.selectedExternalSubtitleLabel {
                Label(selected, systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            if isSelectingSubtitle {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(HarborLocalization.text("Preparing subtitle"))
                }
            }

            if let error = selectionError ?? player.subtitleError ?? subtitleEngine.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundColor(.orange)
            } else if !subtitleEngine.isLoading, subtitleEngine.addonNames.isEmpty,
                      externalLanguageCodes.isEmpty {
                Text(HarborLocalization.text("No installed subtitle addons support this title."))
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        } header: {
            Text(HarborLocalization.text("Subtitle language"))
                .accessibilityIdentifier("harbor.player.subtitles.heading")
        }
    }

    private var subtitleTimingSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(HarborLocalization.text("Delay"))
                    Spacer()
                    Text(HarborLocalization.text("%@ s", String(format: "%+.2f", player.subtitleDelay)))
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }
                Slider(value: Binding(
                    get: { player.subtitleDelay },
                    set: { player.setSubtitleDelay($0) }
                ), in: -10...10, step: 0.25)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(HarborLocalization.text("Size"))
                    Spacer()
                    Text("\(Int(subtitleScale))%")
                        .foregroundColor(.secondary)
                }
                Slider(value: $subtitleScale, in: 50...200, step: 5)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(HarborLocalization.text("Vertical position"))
                    Spacer()
                    Text(HarborLocalization.text("%@ px higher", Int(subtitleVerticalPosition)))
                        .foregroundColor(.secondary)
                }
                Slider(value: $subtitleVerticalPosition, in: 0...300, step: 10)
            }

            Picker(HarborLocalization.text("Subtitle text color"), selection: $subtitleColor) {
                ForEach(SubtitleTextColor.allCases, id: \.self) { color in
                    Text(color.title).tag(color)
                }
            }

            SubtitleStyleControls(style: $subtitleStyle)
            SubtitleStylePreview(scale: subtitleScale, position: subtitleVerticalPosition,
                                 textColor: subtitleColor, style: subtitleStyle)

            Button(HarborLocalization.text("Apply subtitle appearance")) {
                savedForNextVideo = false
                player.applySubtitleAppearance(
                    scale: subtitleScale,
                    verticalPosition: subtitleVerticalPosition,
                    textColor: subtitleColor, style: subtitleStyle
                )
            }

            Button(HarborLocalization.text("Save appearance for next video")) {
                player.saveSubtitleAppearance(scale: subtitleScale, verticalPosition: subtitleVerticalPosition, textColor: subtitleColor, style: subtitleStyle)
                savedForNextVideo = true
            }
            if savedForNextVideo {
                Text(HarborLocalization.text("Appearance saved for next video"))
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
            }

            Button(HarborLocalization.text("Reset subtitle appearance")) {
                subtitleScale = PlayerPreferences.defaults.subtitleScale
                subtitleVerticalPosition = PlayerPreferences.defaults.subtitlePosition
                player.setSubtitleDelay(PlayerPreferences.defaults.subtitleDelay)
                subtitleColor = PlayerPreferences.defaults.subtitleColor
                subtitleStyle = .defaults
                savedForNextVideo = false
            }
            Text(HarborLocalization.text("Applying text appearance reloads the stream at the current time. Delay changes apply immediately."))
                .font(.caption)
                .foregroundColor(.secondary)
        } header: {
            Text(HarborLocalization.text("Subtitle appearance"))
                .accessibilityIdentifier("harbor.player.appearance.heading")
        }
    }

    private var externalLanguageCodes: Set<String> {
        Set(subtitleEngine.subtitles.map(\.languageCode))
    }

    private var languageCodes: [String] {
        Set(embeddedLanguageCodeByTrackID.values).union(externalLanguageCodes).sorted {
            SubtitleLanguages.displayName(for: $0)
                .localizedCaseInsensitiveCompare(SubtitleLanguages.displayName(for: $1)) == .orderedAscending
        }
    }

    private var filteredLanguageCodes: [String] {
        let query = subtitleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? languageCodes : languageCodes.filter {
            SubtitleLanguages.displayName(for: $0).localizedCaseInsensitiveContains(query)
                || $0.localizedCaseInsensitiveContains(query)
        }
    }

    private func embeddedTracks(for code: String) -> [PlayerMediaTrack] {
        player.subtitleTracks.filter {
            $0.id >= 0 && embeddedLanguageCodeByTrackID[$0.id] == code
        }
    }

    private static func resolveEmbeddedLanguageCodes(
        _ tracks: [PlayerMediaTrack]
    ) -> [Int32: String] {
        Dictionary(uniqueKeysWithValues: tracks.compactMap { track in
            guard track.id >= 0,
                  let code = SubtitleLanguages.code(forTrackName: track.name) else { return nil }
            return (track.id, code)
        })
    }

    private func sourceSummary(for code: String) -> String {
        let embeddedCount = embeddedTracks(for: code).count
        let addonResults = subtitleEngine.options(for: code)
        let addonCount = Set(addonResults.map(\.addonId)).count
        var parts: [String] = []
        if embeddedCount > 0 { parts.append(HarborLocalization.text("Embedded subtitles")) }
        if addonCount > 0 { parts.append(HarborLocalization.text(addonCount == 1 ? "%@ addon" : "%@ addons", addonCount)) }
        return parts.joined(separator: " + ")
    }

    private func selectPreferredSource(for code: String) {
        if let embedded = embeddedTracks(for: code).first {
            cancelSubtitleDownload()
            player.selectEmbeddedSubtitle(embedded)
            selectionError = nil
        } else if let external = subtitleEngine.options(for: code).first {
            selectExternal(external)
        } else {
            selectionError = HarborLocalization.text("No subtitle is available for this language.")
        }
    }

    private func cancelSubtitleDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        isSelectingSubtitle = false
    }

    private func selectExternal(_ subtitle: AddonSubtitle) {
        cancelSubtitleDownload()
        player.beginManualSubtitleSelection()
        isSelectingSubtitle = true
        selectionError = nil
        downloadTask = Task {
            defer {
                if !Task.isCancelled { isSelectingSubtitle = false }
            }
            do {
                let localURL = try await subtitleEngine.cachedFile(for: subtitle, use: subtitleUse)
                guard !Task.isCancelled else { return }
                player.selectExternalSubtitle(
                    url: localURL,
                    label: "\(SubtitleLanguages.displayName(for: subtitle.languageCode)) · \(subtitle.addonName)"
                )
            } catch {
                guard !Task.isCancelled else { return }
                selectionError = HarborLocalization.text("Could not download this subtitle: %@", error.localizedDescription)
            }
        }
    }

    private func optionLabel(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            if selected {
                Image(systemName: "checkmark")
            }
        }
    }
}

private struct PlayerVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView { MPVolumeView() }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}
