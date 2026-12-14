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
    let onChangeSource: (() -> Void)?
    let onPlayNext: () -> Void
    let onPlayPrevious: () -> Void
    let onScrubbing: (Bool) -> Void

    @State private var scrubbedPosition: Double?
    @State private var showVolume = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(HarborLocalization.text("Close player and stop playback"))
                .accessibilityIdentifier("harbor.player.close")
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption.weight(.semibold)).lineLimit(1)
                    if let episode { Text(episode.label).font(.caption2).lineLimit(1) }
                }
                .foregroundStyle(.white.opacity(0.8))
                Spacer(minLength: 8)
                if !customization.shows(.subtitles) {
                    Button(action: onShowOptions) {
                        Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(HarborLocalization.text("Playback Options"))
                    .accessibilityIdentifier("harbor.player.options")
                }
                Spacer().frame(width: 44)
            }
            .foregroundStyle(customization.tint)
            .environment(\.layoutDirection, .leftToRight)

            Spacer(minLength: 0)

            VStack(spacing: 0) {
                timeline
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        group(.left).frame(maxWidth: .infinity, alignment: .leading)
                        group(.center)
                        group(.right).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    VStack(spacing: 0) {
                        group(.center)
                        HStack { group(.left); Spacer(minLength: 0); group(.right) }
                    }
                    VStack(spacing: 0) {
                        ForEach(PlayerCustomization.ToolGroup.allCases, id: \.self) { slot in
                            ScrollView(.horizontal, showsIndicators: false) { group(slot) }
                        }
                    }
                }
            }
            .padding(.bottom, 8)
            .background(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(reduceTransparency ? 0.72 : gradient)],
                               startPoint: .top, endPoint: .bottom)
                    .padding(.horizontal, -12)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(.horizontal, 12)
    }

    private var timeline: some View {
        let elapsed = scrubbedPosition.map { $0 * player.duration } ?? player.currentTime
        let trailing = customization.layout.showsRemaining ? "-" + Self.timeString(player.duration - elapsed) : Self.timeString(player.duration)
        return HStack(spacing: 12) {
            Text(Self.timeString(elapsed)).frame(minWidth: 42, alignment: .leading)
            PlayerTimeline(
                value: Binding(get: { scrubbedPosition ?? playbackPosition }, set: { value in
                    if scrubbedPosition != nil { scrubbedPosition = value }
                    else { player.seek(to: value * player.duration) }
                }),
                customization: customization,
                onEditingChanged: { editing in
                    if editing { scrubbedPosition = playbackPosition }
                    else if let position = scrubbedPosition {
                        scrubbedPosition = nil
                        player.seek(to: position * player.duration)
                    }
                    onScrubbing(editing)
                }
            )
            .disabled(player.duration <= 0)
            Text(trailing).frame(minWidth: 48, alignment: .trailing)
        }
        .font(.caption.monospacedDigit().weight(.semibold))
        .foregroundStyle(.white)
    }

    private var gradient: Double {
        customization.layout.gradient * (customization.style == .minimal ? 0.55 : 1)
    }

    private func group(_ group: PlayerCustomization.ToolGroup) -> some View {
        HStack(spacing: customization.layout.spacing) {
            ForEach(customization.toolOrder.filter { customization.group(for: $0) == group && customization.shows($0) }, id: \.self) { tool in
                control(tool)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func control(_ tool: PlayerCustomization.Tool) -> some View {
        switch tool {
        case .volume:
            if customization.showsVolumeSlider {
                Button { showVolume.toggle() } label: { glyph(tool) }
                    .playerTool(tool)
                    .popover(isPresented: $showVolume) {
                        PlayerVolumeView().frame(width: 210, height: 44).padding()
                            .accessibilityLabel(HarborLocalization.text("System volume"))
                    }
                    .onChange(of: showVolume, perform: onScrubbing)
            }
        case .previous:
            if previousVideo != nil { action(tool, perform: onPlayPrevious) }
        case .back:
            action(tool) { player.seek(by: -Double(customization.skipSeconds)) }
        case .play:
            Button { player.togglePlayPause(); feedback() } label: { glyph(tool) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("harbor.player.transport.Play or pause")
                .accessibilityLabel(HarborLocalization.text(player.isPlaying ? "Pause" : "Play"))
        case .forward:
            action(tool) { player.seek(by: Double(customization.skipSeconds)) }
        case .next:
            if nextVideo != nil { action(tool, perform: onPlayNext) }
        case .speed:
            Menu {
                ForEach(PlayerPreferences.rates, id: \.self) { speed in
                    Button { player.setRate(speed) } label: {
                        if speed == player.rate { Label(rateText(speed), systemImage: "checkmark") }
                        else { Text(rateText(speed)) }
                    }
                }
            } label: { glyph(tool) }
                .playerTool(tool)
                .accessibilityValue(rateText(player.rate))
        case .sources:
            if let onChangeSource { action(tool, perform: onChangeSource) }
        case .audio:
            let tracks = player.audioTracks.filter { $0.id >= 0 }
            if !tracks.isEmpty {
                Menu {
                    ForEach(tracks) { track in
                        Button { player.selectAudioTrack(track) } label: {
                            Label(track.name, systemImage: track.id == player.selectedAudioTrackId ? "checkmark" : "speaker.wave.2")
                        }
                    }
                } label: { glyph(tool) }
                    .playerTool(tool)
            }
        case .subtitles:
            Menu {
                Button(action: onShowOptions) { Label(HarborLocalization.text("Playback Options"), systemImage: "slider.horizontal.3") }
                Button { player.disableSubtitles() } label: { Label(HarborLocalization.text("Off"), systemImage: "captions.bubble") }
                ForEach(player.subtitleTracks.filter { $0.id >= 0 }) { track in
                    Button { player.selectEmbeddedSubtitle(track) } label: {
                        Label(track.name, systemImage: track.id == player.selectedSubtitleTrackId && player.selectedExternalSubtitleLabel == nil
                              ? "checkmark" : "captions.bubble")
                    }
                }
            } label: { glyph(tool) } primaryAction: { onShowOptions() }
                .playerTool(tool)
                .accessibilityIdentifier("harbor.player.options")
        }
    }

    private func action(_ tool: PlayerCustomization.Tool, perform: @escaping () -> Void) -> some View {
        Button { perform(); feedback() } label: { glyph(tool) }.playerTool(tool)
    }

    private func glyph(_ tool: PlayerCustomization.Tool) -> some View {
        PlayerToolGlyph(tool: tool, customization: customization, playing: player.isPlaying)
    }

    private func feedback() {
        if customization.haptics { UISelectionFeedbackGenerator().selectionChanged() }
    }

    private func rateText(_ speed: Float) -> String { String(format: "%.2fx", speed) }

    private var playbackPosition: Double {
        player.duration > 0 ? min(max(player.currentTime / player.duration, 0), 1) : 0
    }

    private static func timeString(_ interval: TimeInterval) -> String {
        let total = Int(PlayerPreferences.bounded(interval, to: 0...31_536_000, fallback: 0))
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}

struct PlayerToolGlyph: View {
    let tool: PlayerCustomization.Tool
    let customization: PlayerCustomization
    let playing: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let size: CGFloat = tool == .play ? customization.layout.playButton.points(52, 60, 68) : 44
        Image(systemName: symbol)
            .font(.system(size: customization.buttonSize.points(17, 22, 26) + (tool == .play ? 2 : 0), weight: .medium))
            .overlay {
                if (tool == .back || tool == .forward) && ![5, 10, 15, 30, 45, 60].contains(customization.skipSeconds) {
                    Text(customization.skipSeconds.formatted()).font(.system(size: 9, weight: .semibold))
                }
            }
            .foregroundStyle(customization.tint)
            .frame(width: size, height: size)
            .background {
                if tool == .play || customization.style == .modern {
                    Circle().fill(.white.opacity(customization.opacity * (customization.style == .minimal ? 0.10 : 0.25)))
                        .background {
                            if !reduceTransparency && tool == .play {
                                if customization.blur == .light { Circle().fill(.ultraThinMaterial) }
                                if customization.blur == .regular { Circle().fill(.regularMaterial) }
                            }
                        }
                        .overlay { Circle().strokeBorder(.white.opacity(0.12), lineWidth: 1) }
                }
            }
            .contentShape(Rectangle())
    }

    private var symbol: String {
        switch tool {
        case .volume: return "speaker.wave.2"
        case .previous: return "chevron.left.2"
        case .next: return "chevron.right.2"
        case .play: return playing ? "pause.fill" : "play.fill"
        case .back, .forward:
            let direction = tool == .back ? "gobackward" : "goforward"
            let seconds = customization.skipSeconds
            return [5, 10, 15, 30, 45, 60].contains(seconds) ? "\(direction).\(seconds)" : direction
        case .speed: return "speedometer"
        case .sources: return "arrow.left.arrow.right"
        case .audio: return "globe"
        case .subtitles: return "captions.bubble"
        }
    }
}

struct PlayerTimeline: View {
    @Binding var value: Double
    let customization: PlayerCustomization
    var onEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        let thumb = customization.layout.thumb.points(12, 16, 21)
        let track = customization.progressSize.points(3, 5, 7)
        let tint = customization.layout.progressColor.tint
        return Slider(value: $value, in: 0...1, onEditingChanged: onEditingChanged)
            .opacity(0.025)
            .frame(minHeight: 44)
            .background {
                GeometryReader { geometry in
                    let travel = max(0, geometry.size.width - thumb)
                    let position = travel * CGFloat(min(max(value, 0), 1))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.28)).frame(height: track).padding(.horizontal, thumb / 2)
                        Capsule().fill(tint).frame(width: position, height: track).offset(x: thumb / 2)
                        Circle().fill(tint).frame(width: thumb, height: thumb).offset(x: position)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .accessibilityLabel(HarborLocalization.text("Playback position"))
            .accessibilityIdentifier("harbor.player.position")
    }
}

extension PlayerCustomization.Size {
    func points(_ small: CGFloat, _ regular: CGFloat, _ large: CGFloat) -> CGFloat {
        switch self { case .small: return small; case .regular: return regular; case .large: return large }
    }
}

extension PlayerCustomization.ColorChoice {
    var tint: Color {
        switch self { case .white: return .white; case .cyan: return .cyan; case .amber: return .orange }
    }
}

extension PlayerCustomization {
    var tint: Color { color.tint }
}

private extension View {
    func playerTool(_ tool: PlayerCustomization.Tool) -> some View {
        buttonStyle(.plain).accessibilityLabel(HarborLocalization.text(tool.rawValue))
    }
}
