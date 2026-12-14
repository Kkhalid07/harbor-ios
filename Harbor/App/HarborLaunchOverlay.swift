import SwiftUI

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
                    .font(.system(.largeTitle, design: .serif).weight(.bold))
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
            if allowsMotion {
                try? await Task.sleep(nanoseconds: 880_000_000)
                guard !Task.isCancelled else { visible = false; return }
                withAnimation(.easeInOut(duration: 0.27)) { visible = false }
            } else {
                visible = false
            }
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
