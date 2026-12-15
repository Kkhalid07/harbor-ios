import Foundation
import SwiftUI
import UIKit

struct HarborAppearance: Codable, Equatable {
    enum Tint: String, Codable, CaseIterable {
        case white = "White", gray = "Gray", cyan = "Cyan", amber = "Amber"

        var color: Color {
            switch self {
            case .white: return Theme.textPrimary
            case .gray: return Theme.tabInactive
            case .cyan: return Theme.tabCyan
            case .amber: return Theme.tabAmber
            }
        }
    }

    static let key = "harbor.appearance.motion"
    var animates = true
    var speed = 1.0
    var bounce = 0.12
    var haptics = true
    var barOpacity = 0.90
    private var darkBarVersion: Bool? = true
    var barHeight = 58.0
    var iconSize = 21.0
    var activeTint: Tint = .white
    var inactiveTint: Tint = .gray
    var showsLabels = false

    init() {}

    init(data: Data) {
        self = (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
        speed = PlayerPreferences.bounded(speed, to: 0.65...1.5, fallback: 1)
        bounce = PlayerPreferences.bounded(bounce, to: 0...0.25, fallback: 0.12)
        if darkBarVersion == nil {
            // The old slider controlled glass intensity. Preserve the relative custom setting.
            barOpacity = abs(barOpacity - 0.22) < 0.0001 ? 0.90 : 0.45 + barOpacity
            darkBarVersion = true
        }
        barOpacity = PlayerPreferences.bounded(barOpacity, to: 0.45...0.97, fallback: 0.90)
        barHeight = PlayerPreferences.bounded(barHeight, to: 52...72, fallback: 58)
        iconSize = PlayerPreferences.bounded(iconSize, to: 17...25, fallback: 21)
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    func animation(_ moment: HarborMotion, enabled: Bool) -> Animation? {
        guard animates, enabled, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return nil }
        if moment == .settings || moment == .profile {
            return .timingCurve(0.22, 0.72 + bounce, 0.26, 1, duration: moment.duration / speed)
        }
        return .easeInOut(duration: moment.duration / speed)
    }

    @MainActor func feedback() {
        if haptics { UISelectionFeedbackGenerator().selectionChanged() }
    }
}

enum HarborMotion: Equatable {
    case button, tab, controls, settings, profile

    var duration: Double {
        switch self {
        case .button: return 0.12
        case .tab: return 0.22
        case .controls: return 0.20
        case .settings: return 0.38
        case .profile: return 0.42
        }
    }
}

enum HarborMotionAnchor: Hashable {
    case tabBar, settingsBack, homeAvatar(UUID), pickerAvatar(UUID)
    case homeViewport(UUID), pickerViewport, settingsViewport, tabsViewport

    var viewport: Self? {
        switch self {
        case .homeAvatar(let id): return .homeViewport(id)
        case .pickerAvatar: return .pickerViewport
        case .settingsBack: return .settingsViewport
        case .tabBar: return .tabsViewport
        default: return nil
        }
    }
}

// Resolve all anchors in one physical coordinate space. The overlay owns mirroring.
struct HarborMotionBounds: PreferenceKey {
    static let defaultValue: [HarborMotionAnchor: Anchor<CGRect>] = [:]

    static func reduce(value: inout [HarborMotionAnchor: Anchor<CGRect>],
                       nextValue: () -> [HarborMotionAnchor: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { current, _ in current })
    }
}

struct HarborMotionFrames: PreferenceKey {
    static let defaultValue: [HarborMotionAnchor: CGRect] = [:]

    static func reduce(value: inout [HarborMotionAnchor: CGRect], nextValue: () -> [HarborMotionAnchor: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

struct HarborMotionCompletion: AnimatableModifier {
    var progress: CGFloat
    let completion: () -> Void

    var animatableData: CGFloat {
        get { progress }
        set {
            progress = newValue
            if abs(newValue - 1) < 0.0001 {
                let finish = completion
                DispatchQueue.main.async { finish() }
            }
        }
    }

    func body(content: Content) -> some View { content }
}

extension View {
    func harborMotionAnchor(_ anchor: HarborMotionAnchor) -> some View {
        anchorPreference(key: HarborMotionBounds.self, value: .bounds) { [anchor: $0] }
    }
}

private struct HarborAppearanceKey: EnvironmentKey {
    static let defaultValue = HarborAppearance()
}

extension EnvironmentValues {
    var harborAppearance: HarborAppearance {
        get { self[HarborAppearanceKey.self] }
        set { self[HarborAppearanceKey.self] = newValue }
    }
}


struct HarborMotionButtonStyle: ButtonStyle {
    @Environment(\.harborAppearance) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let animation = appearance.animation(.button, enabled: !reduceMotion)
        return configuration.label
            .scaleEffect(configuration.isPressed && animation != nil ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(animation, value: configuration.isPressed)
    }
}


struct HarborFloatingSurface: View {
    let radius: CGFloat
    @Environment(\.harborAppearance) private var appearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("harbor.appearance.reducedEffects") private var reducedEffects = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        Group {
            if reduceTransparency || reducedEffects {
                shape.fill(Theme.surfaceRaised)
            } else if #available(iOS 26.0, *) {
                shape.fill(Theme.barSurface.opacity(appearance.barOpacity))
                    .glassEffect(.clear, in: shape)
            } else {
                shape.fill(.ultraThinMaterial)
                    .overlay { shape.fill(Theme.barSurface.opacity(appearance.barOpacity)) }
            }
        }
        .overlay { shape.strokeBorder(Theme.textPrimary.opacity(0.12), lineWidth: 1) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}


struct HarborSharedGeometry<Content: View>: View, Animatable {
    let start: CGRect
    let end: CGRect
    var progress: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let phase = min(max(progress, 0), 1)
        let width = start.width + (end.width - start.width) * phase
        let height = start.height + (end.height - start.height) * phase
        let x = start.midX + (end.midX - start.midX) * phase
        let y = start.midY + (end.midY - start.midY) * phase
        content(phase)
            .frame(width: width, height: height)
            .position(x: x, y: y)
    }
}
