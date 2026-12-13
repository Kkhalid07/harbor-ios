import Foundation

struct PlayerPreferences: Equatable {
    static let defaults = PlayerPreferences()
    private static let key = "harbor.playback.preferences"

    var rate: Float = 1
    var subtitleScale: Double = 100
    var subtitlePosition: Double = 0
    var subtitleDelay: Double = 0
    var preferredSubtitleLanguage = ""
    var aspectRatio = VideoAspectRatio.original
    var subtitleColor = SubtitleTextColor.white

    static func load(from storage: UserDefaults = .standard) -> Self {
        guard let values = storage.dictionary(forKey: HarborProfiles.scoped(key, for: HarborProfiles.storedID(in: storage))) else { return defaults }
        return Self(
            rate: Float(bounded(values["rate"] as? Double, to: 0.25...4, fallback: 1)),
            subtitleScale: bounded(values["scale"] as? Double, to: 50...200, fallback: 100),
            subtitlePosition: bounded(values["position"] as? Double, to: 0...300, fallback: 0),
            subtitleDelay: bounded(values["delay"] as? Double, to: -10...10, fallback: 0),
            preferredSubtitleLanguage: values["language"] as? String == "ar" ? "ar" : "",
            aspectRatio: (values["aspect"] as? String).flatMap(VideoAspectRatio.init(rawValue:)) ?? .original,
            subtitleColor: (values["color"] as? String).flatMap(SubtitleTextColor.init(rawValue:)) ?? .white
        )
    }

    func save(to storage: UserDefaults = .standard) {
        storage.set([
            "rate": Double(rate), "scale": subtitleScale, "position": subtitlePosition,
            "delay": subtitleDelay, "language": preferredSubtitleLanguage, "aspect": aspectRatio.rawValue,
            "color": subtitleColor.rawValue
        ], forKey: HarborProfiles.scoped(Self.key, for: HarborProfiles.storedID(in: storage)))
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
