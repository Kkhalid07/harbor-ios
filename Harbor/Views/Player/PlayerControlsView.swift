import SwiftUI
import UIKit

@MainActor
struct PlayerControlsView<Engine: PlaybackEngine>: View {
    @ObservedObject var player: Engine

    let customization: PlayerCustomization
    let title: String
    let episode: EpisodeCoordinates?
    let nextVideo: MetaVideo?
    let previousVideo: MetaVideo?
    let onClose: () -> Void
    let onShowOptions: () -> Void
    let onPlayNext: () -> Void
    let onPlayPrevious: () -> Void
    let onScrubbing: (Bool) -> Void

    @State private var scrubbedPosition: Double?

    var body: some View {
        VStack {
            topBar
            Spacer()
            centerControls
                .environment(\.layoutDirection, .leftToRight)
            Spacer()
            seekBar
                .environment(\.layoutDirection, .leftToRight)
        }
        .padding(.horizontal, 16)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(.black.opacity(0.45), in: Circle())
            }
            .accessibilityLabel(HarborLocalization.text("Close player and stop playback"))
            .accessibilityIdentifier("harbor.player.close")

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .harborFont(.headline)
                    .foregroundColor(.white)
                    .lineLimit(1)
                if player.videoSize.width > 0 && player.videoSize.height > 0 {
                    Text("\(Int(player.videoSize.width)) × \(Int(player.videoSize.height))")
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.white.opacity(0.8))
                }
                if let episode {
                    Text(episode.label)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.7))
                }
            }

            Spacer()

            Menu {
                ForEach(PlayerPreferences.rates, id: \.self) { speed in
                    Button(String(format: "%.2fx", speed)) {
                        player.setRate(speed)
                    }
                }
            } label: {
                Text(String(format: "%.2fx", player.rate))
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(8)
                    .background(.black.opacity(0.45), in: Capsule())
            }

            Menu {
                Button(action: onShowOptions) {
                    Label(HarborLocalization.text("Playback Options"), systemImage: "slider.horizontal.3")
                }
                if !player.audioTracks.isEmpty {
                    Menu {
                        ForEach(player.audioTracks) { track in
                            Button { player.selectAudioTrack(track) } label: {
                                Label(track.name, systemImage: track.id == player.selectedAudioTrackId ? "checkmark" : "speaker.wave.2")
                            }
                        }
                    } label: {
                        Label(HarborLocalization.text("Audio track"), systemImage: "speaker.wave.2")
                    }
                }
                Menu {
                    Button { player.disableSubtitles() } label: {
                        Label(HarborLocalization.text("Off"), systemImage: "captions.bubble")
                    }
                    ForEach(player.subtitleTracks.filter { $0.id >= 0 }) { track in
                        Button { player.selectEmbeddedSubtitle(track) } label: {
                            Label(track.name, systemImage: track.id == player.selectedSubtitleTrackId && player.selectedExternalSubtitleLabel == nil ? "checkmark" : "captions.bubble")
                        }
                    }
                } label: {
                    Label(HarborLocalization.text("Subtitle language"), systemImage: "captions.bubble")
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(.black.opacity(0.6), in: Circle())
            } primaryAction: {
                onShowOptions()
            }
            .accessibilityLabel(HarborLocalization.text("Playback Options"))
            .accessibilityIdentifier("harbor.player.options")
        }
        .padding(.top, 8)
    }

    private var centerControls: some View {
        PlayerTransportBar(customization: customization, isPlaying: player.isPlaying) { control in
            switch control {
            case .back: player.seek(by: -Double(customization.skipSeconds))
            case .forward: player.seek(by: Double(customization.skipSeconds))
            case .play: player.togglePlayPause()
            }
            if customization.haptics { UISelectionFeedbackGenerator().selectionChanged() }
        }
    }

    private var seekBar: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { scrubbedPosition ?? playbackPosition },
                    set: { value in
                        if scrubbedPosition != nil { scrubbedPosition = value }
                        else { player.seek(to: value * player.duration) }
                    }
                ),
                in: 0...1,
                onEditingChanged: { editing in
                    if editing {
                        scrubbedPosition = playbackPosition
                    } else if let value = scrubbedPosition {
                        scrubbedPosition = nil
                        player.seek(to: value * player.duration)
                    }
                    onScrubbing(editing)
                }
            )
            .playerProgressStyle(customization)
            .accessibilityLabel(HarborLocalization.text("Playback position"))
            .accessibilityIdentifier("harbor.player.position")

            HStack {
                Text(Self.timeString(scrubbedPosition.map { $0 * player.duration } ?? player.currentTime))
                Spacer()
                if let nextVideo {
                    Button(HarborLocalization.text("Next: %@", nextVideo.displayTitle), action: onPlayNext)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.accent)
                        .lineLimit(1)
                    Spacer()
                }
                Text("-\(Self.timeString(max(player.duration - player.currentTime, 0)))")
            }
            .font(.caption.monospacedDigit())
            .foregroundColor(.white.opacity(0.85))

            if previousVideo != nil {
                Button(HarborLocalization.text("Previous episode"), action: onPlayPrevious)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(customization.tint)
            }
        }
        .padding(.bottom, 14)
    }

    private var playbackPosition: Double {
        player.duration > 0 ? min(max(player.currentTime / player.duration, 0), 1) : 0
    }

    private static func timeString(_ interval: TimeInterval) -> String {
        let total = Int(PlayerPreferences.bounded(interval, to: 0...31_536_000, fallback: 0))
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}
