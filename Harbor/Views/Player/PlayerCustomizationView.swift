import Foundation
import SwiftUI

struct PlayerCustomizationView: View {
    let profileID: UUID
    @State private var appearance: PlayerCustomization
    @State private var playback: PlayerPreferences
    @State private var previewPlaying = false
    @State private var previewProgress = 0.3

    init(profileID: UUID) {
        self.profileID = profileID
        _appearance = State(initialValue: PlayerCustomization.load(for: profileID))
        _playback = State(initialValue: PlayerPreferences.load(profileID: profileID))
    }

    var body: some View {
        Form {
            Section(HarborLocalization.text("Player preview")) {
                VStack(spacing: 12) {
                    PlayerTimeline(value: $previewProgress, customization: appearance)
                    previewGroup(.center)
                    HStack {
                        previewGroup(.left)
                        Spacer(minLength: 0)
                        previewGroup(.right)
                    }
                }
                .padding(10)
                .background(.black, in: RoundedRectangle(cornerRadius: 16))
                .environment(\.layoutDirection, .leftToRight)
            }
            Section(HarborLocalization.text("Appearance")) {
                picker("Player style", selection: $appearance.style)
                    .accessibilityIdentifier("harbor.player.customization.style")
                picker("Control color", selection: $appearance.color)
                picker("Progress indicator color", selection: $appearance.layout.progressColor)
                picker("Button size", selection: $appearance.buttonSize)
                picker("Play button size", selection: $appearance.layout.playButton)
                picker("Progress bar size", selection: $appearance.progressSize)
                picker("Progress thumb size", selection: $appearance.layout.thumb)
                slider("Control spacing", value: $appearance.layout.spacing, range: 0...14)
                slider("Control gradient", value: $appearance.layout.gradient, range: 0...0.65)
                Toggle(HarborLocalization.text("Show remaining time"), isOn: $appearance.layout.showsRemaining)
                Toggle(HarborLocalization.text("Pause while choosing subtitles"), isOn: Binding(
                    get: { appearance.layout.pauseForSubtitles ?? false },
                    set: { appearance.layout.pauseForSubtitles = $0 }
                ))
                picker("Control blur", selection: $appearance.blur)
                VStack(alignment: .leading) {
                    Text(HarborLocalization.text("Control opacity"))
                    Slider(value: $appearance.opacity, in: 0...0.85, step: 0.05)
                        .accessibilityLabel(HarborLocalization.text("Control opacity"))
                }
            }
            Section(HarborLocalization.text("Playback buttons")) {
                ForEach(appearance.toolOrder, id: \.self) { tool in
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(HarborLocalization.text(tool.rawValue), isOn: Binding(
                            get: { appearance.shows(tool) },
                            set: { appearance.setShown($0, tool: tool) }
                        ))
                        .disabled(tool == .play)
                        if appearance.shows(tool) {
                            picker("Control group", selection: Binding(
                                get: { appearance.group(for: tool) },
                                set: { appearance.layout.placements[tool] = $0 }
                            ))
                        }
                    }
                }
                .onMove { indices, offset in
                    var order = appearance.toolOrder
                    order.move(fromOffsets: indices, toOffset: offset)
                    appearance.layout.order = order
                }
            }
            Section(HarborLocalization.text("Playback gestures")) {
                Stepper(HarborLocalization.text("Skip %@ seconds", appearance.skipSeconds),
                        value: $appearance.skipSeconds, in: 5...60, step: 5)
                Stepper(appearance.hideAfter == 0
                        ? HarborLocalization.text("Keep controls visible")
                        : HarborLocalization.text("Hide controls after %@ seconds", appearance.hideAfter),
                        value: $appearance.hideAfter, in: 0...12)
                Toggle(HarborLocalization.text("Double tap"), isOn: $appearance.doubleTap)
                if appearance.doubleTap { picker("Double-tap action", selection: $appearance.layout.doubleTapAction) }
                Toggle(HarborLocalization.text("Brightness gesture"), isOn: $appearance.brightnessGesture)
                Toggle(HarborLocalization.text("Show system volume slider"), isOn: $appearance.showsVolumeSlider)
                Toggle(HarborLocalization.text("Player haptics"), isOn: $appearance.haptics)
                Toggle(HarborLocalization.text("Player animations"), isOn: $appearance.animations)
                if appearance.animations {
                    picker("Control animation", selection: $appearance.layout.visibilityMotion)
                    slider("Animation speed", value: $appearance.layout.motionSpeed, range: 0.65...1.5)
                }
            }
            Section(HarborLocalization.text("Playback Options")) {
                Picker(HarborLocalization.text("Playback speed"), selection: $playback.rate) {
                    ForEach(PlayerPreferences.rates, id: \.self) { speed in
                        Text(String(format: "%.2fx", speed)).tag(speed)
                    }
                }
                Picker(HarborLocalization.text("Video aspect ratio"), selection: $playback.aspectRatio) {
                    ForEach(VideoAspectRatio.allCases, id: \.self) { ratio in
                        Text(ratio.title).tag(ratio)
                    }
                }
                Picker(HarborLocalization.text("Player orientation"), selection: $appearance.orientation) {
                    Text(HarborLocalization.text("Landscape playback")).tag(PlayerCustomization.Orientation.landscape)
                    Text(HarborLocalization.text("Portrait playback")).tag(PlayerCustomization.Orientation.portrait)
                }
            }
            Button(HarborLocalization.text("Reset player customization"), role: .destructive) {
                appearance = .defaults
                playback.rate = PlayerPreferences.defaults.rate
                playback.aspectRatio = PlayerPreferences.defaults.aspectRatio
            }
        }
        .toolbar { ToolbarItem(placement: .primaryAction) { EditButton() } }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .onChange(of: appearance) { $0.save(for: profileID) }
        .onChange(of: playback) { $0.save(profileID: profileID) }
    }

    private func previewGroup(_ group: PlayerCustomization.ToolGroup) -> some View {
        let tools = appearance.toolOrder.filter { appearance.shows($0) && appearance.group(for: $0) == group }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: appearance.layout.spacing) {
                ForEach(tools, id: \.self) { tool in
                    Button {
                        switch tool {
                        case .back: previewProgress = max(0, previewProgress - Double(appearance.skipSeconds) / 120)
                        case .forward: previewProgress = min(1, previewProgress + Double(appearance.skipSeconds) / 120)
                        case .play: previewPlaying.toggle()
                        default: break
                        }
                    } label: {
                        PlayerToolGlyph(tool: tool, customization: appearance, playing: previewPlaying)
                    }
                    .disabled(tool != .play && tool != .back && tool != .forward)
                    .buttonStyle(.plain)
                    .accessibilityLabel(HarborLocalization.text(tool.rawValue))
                }
            }
            .frame(minHeight: 50)
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            Text(HarborLocalization.text(title))
            Slider(value: value, in: range).accessibilityLabel(HarborLocalization.text(title))
        }
    }

    private func picker<T>(_ label: String, selection: Binding<T>) -> some View
    where T: CaseIterable & RawRepresentable & Hashable, T.RawValue == String, T.AllCases: RandomAccessCollection {
        Picker(HarborLocalization.text(label), selection: selection) {
            ForEach(T.allCases, id: \.self) { option in
                Text(HarborLocalization.text(option.rawValue)).tag(option)
            }
        }
    }
}
