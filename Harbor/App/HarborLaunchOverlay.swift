import Foundation
import SwiftUI

struct HarborLaunchArtwork: View {
    var reveal: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 14) {
                Image("HarborMark")
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 96, height: 96)
                    .scaleEffect(0.86 + 0.14 * reveal)
                    .opacity(0.35 + 0.65 * Double(reveal))
                    .offset(y: 14 * (1 - reveal))
                Text("Harbor")
                    .font(.system(.largeTitle, design: .serif).weight(.bold))
                    .opacity(Double(reveal))
            }
            .foregroundStyle(.white)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Harbor")
            .accessibilityIdentifier("harbor.launch.artwork")
        }
    }
}

private struct HarborLaunchAnimation: View, Animatable {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        if progress < 1 {
            let remaining = max(0, 1 - progress / 0.63)
            let reveal = 1 - remaining * remaining
            HarborLaunchArtwork(reveal: reveal)
                .opacity(Double(min(1, (1 - progress) / 0.24)))
        }
    }
}

struct HarborLaunchOverlay: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.harborAppearance) private var appearance
    @State private var progress: CGFloat = 0
    @State private var didStart = false

    func body(content: Content) -> some View {
        content.overlay {
            if allowsMotion, !isUITest {
                HarborLaunchAnimation(progress: progress)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .task {
            guard !didStart else { return }
            didStart = true
            guard allowsMotion, !isUITest else { progress = 1; return }
            withAnimation(.linear(duration: 1.15 / appearance.speed)) { progress = 1 }
        }
    }

    private var allowsMotion: Bool {
        appearance.animates && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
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
