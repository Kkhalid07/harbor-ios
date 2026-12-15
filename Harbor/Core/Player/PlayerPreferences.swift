import Foundation

struct PlayerPreferences: Equatable {
    static let defaults = PlayerPreferences()
    static let rates: [Float] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 3.5, 4]
    private static let key = "harbor.playback.preferences"

    var rate: Float = 1
    var subtitleScale: Double = 100
    var subtitlePosition: Double = 0
    var subtitleDelay: Double = 0
    var preferredSubtitleLanguage = ""
    var aspectRatio = VideoAspectRatio.original
    var subtitleColor = SubtitleTextColor.white
    var subtitleStyle = SubtitleStyle.defaults

    static func load(from storage: UserDefaults = .standard, profileID: UUID? = nil) -> Self {
        guard let values = storage.dictionary(forKey: HarborProfiles.scoped(key, for: profileID ?? HarborProfiles.storedID(in: storage))) else { return defaults }
        return Self(
            rate: Float(bounded(values["rate"] as? Double, to: 0.25...4, fallback: 1)),
            subtitleScale: bounded(values["scale"] as? Double, to: 50...200, fallback: 100),
            subtitlePosition: bounded(values["position"] as? Double, to: 0...300, fallback: 0),
            subtitleDelay: bounded(values["delay"] as? Double, to: -SubtitleCue.maximumOffset...SubtitleCue.maximumOffset, fallback: 0),
            preferredSubtitleLanguage: (values["language"] as? String).flatMap { ["ar", "en"].contains($0) ? $0 : nil } ?? "",
            aspectRatio: (values["aspect"] as? String).flatMap(VideoAspectRatio.init(rawValue:)) ?? .original,
            subtitleColor: (values["color"] as? String).flatMap(SubtitleTextColor.init(rawValue:)) ?? .white,
            subtitleStyle: SubtitleStyle(values: values)
        )
    }

    func save(to storage: UserDefaults = .standard, profileID: UUID? = nil) {
        var values: [String: Any] = [
            "rate": Double(rate), "scale": subtitleScale, "position": subtitlePosition,
            "delay": subtitleDelay, "language": preferredSubtitleLanguage, "aspect": aspectRatio.rawValue,
            "color": subtitleColor.rawValue
        ]
        values.merge(subtitleStyle.values) { _, incoming in incoming }
        storage.set(values, forKey: HarborProfiles.scoped(Self.key, for: profileID ?? HarborProfiles.storedID(in: storage)))
    }

    static func bounded(_ value: Double?, to range: ClosedRange<Double>, fallback: Double) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

enum VideoAspectRatio: String, CaseIterable {
    case original
    case widescreen = "16:9"
    case standard = "4:3"

    var title: String {
        self == .original ? HarborLocalization.text("Original aspect ratio") : rawValue
    }
}

enum SubtitleTextColor: String, CaseIterable {
    case white
    case yellow

    var rgb: Int { self == .white ? 0xFFFFFF : 0xFFFF00 }
    var title: String { HarborLocalization.text(self == .white ? "White subtitle text" : "Yellow subtitle text") }
}


struct SubtitleStyle: Equatable {
    enum SurfaceColor: String, CaseIterable {
        case black = "Black", white = "White"
        var rgb: Int { self == .black ? 0 : 0xFFFFFF }
    }

    static let defaults = SubtitleStyle()
    var background: SurfaceColor = .black
    var backgroundOpacity = 0.0
    var outline: SurfaceColor = .black
    var outlineEnabled = true
    var shadowEnabled = true
    var bold = false
    var outlineThickness = 4

    init() {}

    init(values: [String: Any]) {
        background = (values["subtitleBackground"] as? String).flatMap(SurfaceColor.init(rawValue:)) ?? .black
        outline = (values["subtitleOutline"] as? String).flatMap(SurfaceColor.init(rawValue:)) ?? .black
        backgroundOpacity = PlayerPreferences.bounded(values["subtitleBackgroundOpacity"] as? Double, to: 0...1, fallback: 0)
        outlineEnabled = values["subtitleOutlineEnabled"] as? Bool ?? true
        shadowEnabled = values["subtitleShadowEnabled"] as? Bool ?? true
        bold = values["subtitleBold"] as? Bool ?? false
        outlineThickness = min(max(values["subtitleOutlineThickness"] as? Int ?? 4, 0), 12)
    }

    var values: [String: Any] {
        [
            "subtitleBackground": background.rawValue, "subtitleBackgroundOpacity": backgroundOpacity,
            "subtitleOutline": outline.rawValue, "subtitleOutlineEnabled": outlineEnabled,
            "subtitleShadowEnabled": shadowEnabled, "subtitleBold": bold, "subtitleOutlineThickness": outlineThickness
        ]
    }

    var textRendererOptions: [String] {
        let opacity = Int((PlayerPreferences.bounded(backgroundOpacity, to: 0...1, fallback: 0) * 255).rounded())
        return [
            ":freetype-background-opacity=\(opacity)", ":freetype-background-color=\(background.rgb)",
            ":freetype-outline-opacity=\(outlineEnabled ? 255 : 0)", ":freetype-outline-color=\(outline.rgb)",
            ":freetype-shadow-opacity=\(shadowEnabled ? 128 : 0)",
            ":freetype-outline-thickness=\(outlineThickness)", bold ? ":freetype-bold" : ":no-freetype-bold"
        ]
    }
}
