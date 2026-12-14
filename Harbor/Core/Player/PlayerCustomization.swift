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

    var visibleButtons: [Control] { buttons.filter { $0 == .play || !hiddenButtons.contains($0) } }

    static func load(for profile: UUID, storage: UserDefaults = .standard) -> Self {
        guard let data = storage.data(forKey: HarborProfiles.scoped(key, for: profile)),
              var value = try? JSONDecoder().decode(Self.self, from: data) else { return defaults }
        value.opacity = PlayerPreferences.bounded(value.opacity, to: 0...0.85, fallback: defaults.opacity)
        value.hideAfter = (0...12).contains(value.hideAfter) ? value.hideAfter : defaults.hideAfter
        value.skipSeconds = (5...60).contains(value.skipSeconds) ? value.skipSeconds : defaults.skipSeconds
        var seen = Set<Control>()
        value.buttons = (value.buttons + Control.allCases).filter { seen.insert($0).inserted }
        return value
    }

    func save(for profile: UUID, storage: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        storage.set(data, forKey: HarborProfiles.scoped(Self.key, for: profile))
    }
}
