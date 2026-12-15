import Foundation
import MediaPlayer
import SwiftUI
import UIKit

@MainActor
struct PlayerOptionsSheet<Engine: PlaybackEngine>: View {
    @ObservedObject var player: Engine
    let showsVolumeSlider: Bool
    let openSubtitles: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var brightness = Double(UIScreen.main.brightness)

    var body: some View {
        NavigationStack {
            Form {
                playbackSection.listRowBackground(Theme.surface)
                audioSection.listRowBackground(Theme.surface)
                P2PPlaybackInfo().listRowBackground(Theme.surface)
                Button(HarborLocalization.text("Subtitles")) {
                    openSubtitles()
                    dismiss()
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(HarborLocalization.text("Playback Options"))
            .navigationBarTitleDisplayMode(.inline)
            .harborNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(HarborLocalization.text("Done")) { dismiss() }
                        .accessibilityIdentifier("harbor.player.options.close")
                }
            }
        }
    }

    private var playbackSection: some View {
        Section(HarborLocalization.text("Playback speed")) {
            Picker(HarborLocalization.text("Speed"), selection: Binding(
                get: { player.rate },
                set: { player.setRate($0) }
            )) {
                ForEach(PlayerPreferences.rates, id: \.self) { speed in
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

    private func optionLabel(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            if selected { Image(systemName: "checkmark") }
        }
    }
}

struct PlayerVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView { MPVolumeView() }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}
