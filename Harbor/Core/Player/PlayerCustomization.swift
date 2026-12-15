import Foundation

struct PlayerCustomization: Codable, Equatable {
    enum Style: String, Codable, CaseIterable { case classic = "Classic", modern = "Modern", minimal = "Minimal" }
    enum ColorChoice: String, Codable, CaseIterable { case white = "White", cyan = "Cyan", amber = "Amber" }
    enum Size: String, Codable, CaseIterable { case small = "Small", regular = "Regular", large = "Large" }
    enum Blur: String, Codable, CaseIterable { case off = "Off", light = "Light", regular = "Regular" }
    enum Orientation: String, Codable { case landscape, portrait }
    enum Control: String, Codable, CaseIterable {
        case back = "Skip backward", play = "Play or pause", forward = "Skip forward"
    }

    enum ToolGroup: String, Codable, CaseIterable {
        case left = "Left controls", center = "Center controls", right = "Right controls"
    }

    enum Tool: String, Codable, CaseIterable {
        case volume = "System volume", previous = "Previous episode", back = "Skip backward"
        case play = "Play or pause", forward = "Skip forward", next = "Next episode"
        case speed = "Playback speed", sources = "Change source", audio = "Audio track", subtitles = "Subtitle language"

        var group: ToolGroup {
            switch self {
            case .volume: return .left
            case .previous, .back, .play, .forward, .next: return .center
            case .speed, .sources, .audio, .subtitles: return .right
            }
        }

        var legacy: Control? {
            switch self {
            case .back: return .back
            case .play: return .play
            case .forward: return .forward
            default: return nil
            }
        }
    }

    struct Layout: Codable, Equatable {
        enum VisibilityMotion: String, Codable, CaseIterable {
            case slide = "Slide", scale = "Scale", instant = "Instant"
        }
        enum DoubleTap: String, Codable, CaseIterable {
            case seek = "Seek by side", playback = "Play or pause"
        }

        var progressColor: ColorChoice = .amber
        var thumb: Size = .small
        var playButton: Size = .regular
        var gradient = 0.32
        var spacing = 6.0
        var motionSpeed = 1.0
        var visibilityMotion: VisibilityMotion = .slide
        var doubleTapAction: DoubleTap = .seek
        var showsRemaining = false
        var pauseForSubtitles: Bool?
        var order: [Tool]? = nil
        var placements: [Tool: ToolGroup] = [:]
        var hidden: Set<Tool> = []
    }

    static let defaults = PlayerCustomization()
    private static let key = "harbor.playback.customization"

    var style: Style = .classic
    var color: ColorChoice = .white
    var buttonSize: Size = .regular
    var progressSize: Size = .regular
    var blur: Blur = .off
    var opacity = 0.6
    var hideAfter = 4
    var skipSeconds = 10
    var doubleTap = true
    var brightnessGesture = true
    var showsVolumeSlider = true
    var haptics = false
    var animations = true
    var orientation: Orientation = .landscape
    var buttons = Control.allCases
    var hiddenButtons: Set<Control> = []
    // Optional on disk so existing profile settings decode with the new layout defaults.
    private var savedLayout: Layout?

    var layout: Layout {
        get { savedLayout ?? Layout() }
        set { savedLayout = newValue }
    }

    var toolOrder: [Tool] {
        let oldOrder = buttons.compactMap { control in Tool.allCases.first { $0.legacy == control } }
        let migrated = [.volume, .previous] + oldOrder + [.next, .speed, .sources, .audio, .subtitles]
        var seen = Set<Tool>()
        return ((layout.order ?? migrated) + Tool.allCases).filter { seen.insert($0).inserted }
    }

    func group(for tool: Tool) -> ToolGroup { layout.placements[tool] ?? tool.group }

    func shows(_ tool: Tool) -> Bool {
        tool == .play || (!layout.hidden.contains(tool) && !(tool.legacy.map { hiddenButtons.contains($0) } ?? false))
    }

    mutating func setShown(_ shown: Bool, tool: Tool) {
        guard tool != .play else { return }
        if let control = tool.legacy { hiddenButtons.remove(control) }
        if shown { layout.hidden.remove(tool) } else { layout.hidden.insert(tool) }
    }

    var visibleButtons: [Control] { buttons.filter { $0 == .play || !hiddenButtons.contains($0) } }

    static func load(for profile: UUID, storage: UserDefaults = .standard) -> Self {
        guard let data = storage.data(forKey: HarborProfiles.scoped(key, for: profile)),
              var value = try? JSONDecoder().decode(Self.self, from: data) else { return defaults }
        value.opacity = PlayerPreferences.bounded(value.opacity, to: 0...0.85, fallback: defaults.opacity)
        value.hideAfter = (0...12).contains(value.hideAfter) ? value.hideAfter : defaults.hideAfter
        value.skipSeconds = (5...60).contains(value.skipSeconds) ? value.skipSeconds : defaults.skipSeconds
        if value.savedLayout != nil {
            value.layout.gradient = PlayerPreferences.bounded(value.layout.gradient, to: 0...0.65, fallback: 0.32)
            value.layout.spacing = PlayerPreferences.bounded(value.layout.spacing, to: 0...14, fallback: 6)
            value.layout.motionSpeed = PlayerPreferences.bounded(value.layout.motionSpeed, to: 0.65...1.5, fallback: 1)
        }
        var seen = Set<Control>()
        value.buttons = (value.buttons + Control.allCases).filter { seen.insert($0).inserted }
        return value
    }

    func save(for profile: UUID, storage: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        storage.set(data, forKey: HarborProfiles.scoped(Self.key, for: profile))
    }
}
