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
                    PlayerTransportBar(customization: appearance, isPlaying: previewPlaying) { control in
                        switch control {
                        case .back: previewProgress = max(0, previewProgress - Double(appearance.skipSeconds) / 120)
                        case .forward: previewProgress = min(1, previewProgress + Double(appearance.skipSeconds) / 120)
                        case .play: previewPlaying.toggle()
                        }
                    }
                    Slider(value: $previewProgress)
                        .playerProgressStyle(appearance)
                        .accessibilityLabel(HarborLocalization.text("Playback position"))
                }
                .padding(10)
                .background(.black, in: RoundedRectangle(cornerRadius: 16))
                .environment(\.layoutDirection, .leftToRight)
            }
            Section(HarborLocalization.text("Appearance")) {
                picker("Player style", selection: $appearance.style)
                    .accessibilityIdentifier("harbor.player.customization.style")
                picker("Control color", selection: $appearance.color)
                picker("Button size", selection: $appearance.buttonSize)
                picker("Progress bar size", selection: $appearance.progressSize)
                picker("Control blur", selection: $appearance.blur)
                VStack(alignment: .leading) {
                    Text(HarborLocalization.text("Control opacity"))
                    Slider(value: $appearance.opacity, in: 0...0.85, step: 0.05)
                        .accessibilityLabel(HarborLocalization.text("Control opacity"))
                }
            }
            Section(HarborLocalization.text("Playback buttons")) {
                ForEach(appearance.buttons, id: \.self) { button in
                    Toggle(HarborLocalization.text(button.rawValue), isOn: Binding(
                        get: { appearance.visibleButtons.contains(button) },
                        set: { if $0 { appearance.hiddenButtons.remove(button) } else { appearance.hiddenButtons.insert(button) } }
                    ))
                    .disabled(button == .play)
                }
                .onMove { appearance.buttons.move(fromOffsets: $0, toOffset: $1) }
            }
            Section(HarborLocalization.text("Playback gestures")) {
                Stepper(HarborLocalization.text("Skip %@ seconds", appearance.skipSeconds),
                        value: $appearance.skipSeconds, in: 5...60, step: 5)
                Stepper(appearance.hideAfter == 0
                        ? HarborLocalization.text("Keep controls visible")
                        : HarborLocalization.text("Hide controls after %@ seconds", appearance.hideAfter),
                        value: $appearance.hideAfter, in: 0...12)
                Toggle(HarborLocalization.text("Double-tap to seek"), isOn: $appearance.doubleTap)
                Toggle(HarborLocalization.text("Brightness gesture"), isOn: $appearance.brightnessGesture)
                Toggle(HarborLocalization.text("Show system volume slider"), isOn: $appearance.showsVolumeSlider)
                Toggle(HarborLocalization.text("Player haptics"), isOn: $appearance.haptics)
                Toggle(HarborLocalization.text("Player animations"), isOn: $appearance.animations)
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

    private func picker<T>(_ label: String, selection: Binding<T>) -> some View
    where T: CaseIterable & RawRepresentable & Hashable, T.RawValue == String, T.AllCases: RandomAccessCollection {
        Picker(HarborLocalization.text(label), selection: selection) {
            ForEach(T.allCases, id: \.self) { option in
                Text(HarborLocalization.text(option.rawValue)).tag(option)
            }
        }
    }
}

struct PlayerTransportBar: View {
    let customization: PlayerCustomization
    let isPlaying: Bool
    let action: (PlayerCustomization.Control) -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: customization.style == .classic ? 30 : 12) {
            ForEach(customization.visibleButtons, id: \.self) { control in
                Button { action(control) } label: {
                    Group {
                        if control == .play {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: pointSize + 6, weight: .semibold))
                        } else {
                            VStack(spacing: 2) {
                                Image(systemName: control == .back ? "gobackward" : "goforward")
                                    .font(.system(size: pointSize, weight: .medium))
                                Text(customization.skipSeconds.formatted())
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                            }
                        }
                    }
                    .frame(width: hitSize, height: hitSize)
                    .background {
                        if customization.style == .modern {
                            Circle().fill(customization.tint.opacity(0.13))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("harbor.player.transport." + control.rawValue)
                .accessibilityLabel(HarborLocalization.text(control == .play ? (isPlaying ? "Pause" : "Play") : control.rawValue))
            }
        }
        .foregroundStyle(customization.tint)
        .padding(customization.style == .minimal ? 2 : 8)
        .background {
            let shape = Capsule()
            if reduceTransparency {
                shape.fill(.black)
            } else {
                ZStack {
                    if customization.blur == .light { shape.fill(.ultraThinMaterial) }
                    if customization.blur == .regular { shape.fill(.regularMaterial) }
                    shape.fill(.black.opacity(customization.opacity))
                }
            }
        }
    }

    private var pointSize: CGFloat {
        switch customization.buttonSize { case .small: return 17; case .regular: return 23; case .large: return 29 }
    }
    private var hitSize: CGFloat {
        switch customization.buttonSize { case .small: return 44; case .regular: return 54; case .large: return 64 }
    }
}

extension PlayerCustomization {
    var tint: Color {
        switch color { case .white: return .white; case .cyan: return .cyan; case .amber: return .orange }
    }
}

extension View {
    func playerProgressStyle(_ customization: PlayerCustomization) -> some View {
        let scale: CGFloat = customization.progressSize == .large ? 1.35 : (customization.progressSize == .small ? 0.8 : 1)
        return tint(customization.tint).scaleEffect(x: 1, y: scale).frame(minHeight: 44)
    }
}
