import AVFoundation
import OSLog
import SwiftUI

enum HarborLaunchSound {
    static let preferenceKey = "harbor.launch.sound"
    static let defaultEnabled = true

    enum PlaybackResult: Sendable {
        case started, otherAudio, unavailable
    }

    static func playIfAppropriate() async -> PlaybackResult {
        await AudioCuePlayer.shared.play()
    }

    private actor AudioCuePlayer {
        static let shared = AudioCuePlayer()
        private static let diagnostics = Logger(subsystem: "site.harbor.ios", category: "launch")
        private var player: AVAudioPlayer?

        // Core Audio calls can wait for a system service. Keep them off the main actor.
        func play() -> PlaybackResult {
            guard !Task.isCancelled else { return .unavailable }
            Self.diagnostics.info("Opening sound preparation started")
            let session = AVAudioSession.sharedInstance()
            guard !session.isOtherAudioPlaying, !session.secondaryAudioShouldBeSilencedHint else {
                return .otherAudio
            }

            do {
                let sound = try AVAudioPlayer(data: HarborLaunchSound.originalCue())
                sound.volume = 0.35
                try session.setCategory(.ambient)
                guard !Task.isCancelled, sound.prepareToPlay(), sound.play() else { return .unavailable }
                player = sound
                Self.diagnostics.info("Opening sound started")
                return .started
            } catch {
                Self.diagnostics.error("Opening sound unavailable")
                return .unavailable
            }
        }
    }

    static var bundledCueURL: URL? {
        Bundle.main.url(forResource: "HarborLaunchCue", withExtension: "wav")
    }

    static func originalCue() -> Data {
        if let url = bundledCueURL, let data = try? Data(contentsOf: url) { return data }
        return synthesizedCue()
    }

    private static func synthesizedCue() -> Data {
        let rate: UInt32 = 22_050
        let samples: UInt32 = 9_261
        var wave = Data()
        func label(_ value: String) { wave.append(contentsOf: value.utf8) }
        func number<T: FixedWidthInteger>(_ value: T) {
            var encoded = value.littleEndian
            withUnsafeBytes(of: &encoded) { wave.append(contentsOf: $0) }
        }
        label("RIFF"); number(36 + samples * 2); label("WAVE")
        label("fmt "); number(UInt32(16)); number(UInt16(1)); number(UInt16(1))
        number(rate); number(rate * 2); number(UInt16(2)); number(UInt16(16))
        label("data"); number(samples * 2)
        for index in 0..<samples {
            let t = Double(index) / Double(rate)
            let envelope = min(t / 0.04, 1) * pow(max(1 - t / 0.42, 0), 2)
            let chord = 0.56 * sin(2 * .pi * 196 * t) + 0.26 * sin(2 * .pi * 293.66 * t)
            number(Int16(chord * envelope * 12_000))
        }
        return wave
    }
}

struct HarborLaunchArtwork: View {
    let revealed: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 14) {
                Image("HarborMark")
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 96, height: 96)
                    .scaleEffect(revealed ? 1 : 0.86)
                    .opacity(revealed ? 1 : 0.35)
                    .shadow(color: .white.opacity(revealed ? 0.17 : 0), radius: 18)
                    .offset(y: revealed ? 0 : 14)
                Text("Harbor")
                    .harborFont(.cinematic)
                    .opacity(revealed ? 1 : 0)
            }
            .foregroundStyle(.white)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Harbor")
            .accessibilityIdentifier("harbor.launch.artwork")
        }
    }
}

struct HarborLaunchOverlay: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(HarborLaunchSound.preferenceKey) private var soundEnabled = HarborLaunchSound.defaultEnabled
    @State private var visible = true
    @State private var revealed = false
    @State private var didStart = false

    func body(content: Content) -> some View {
        content.overlay {
            if visible, allowsMotion, !isUITest {
                HarborLaunchArtwork(revealed: revealed)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .task {
            guard !didStart else { return }
            didStart = true
            guard !isUITest else { visible = false; return }
            if allowsMotion { withAnimation(.easeOut(duration: 0.72)) { revealed = true } }
            let playSound = soundEnabled
            async let openingSound: HarborLaunchSound.PlaybackResult? =
                playSound ? HarborLaunchSound.playIfAppropriate() : nil
            if allowsMotion {
                try? await Task.sleep(nanoseconds: 880_000_000)
                guard !Task.isCancelled else { visible = false; return }
                withAnimation(.easeInOut(duration: 0.27)) { visible = false }
            } else {
                visible = false
            }
            _ = await openingSound
        }
    }

    private var allowsMotion: Bool {
        !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private var isUITest: Bool {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-HarborUITestSignedIn") || arguments.contains("-HarborDesignGallery")
            || HarborFixture.route != nil
        #else
        return false
        #endif
    }
}
