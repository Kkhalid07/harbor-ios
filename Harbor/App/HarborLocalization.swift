import SwiftUI

enum HarborLanguage: String, CaseIterable, Identifiable {
    case system
    case arabic = "ar"
    case english = "en"

    static let preferenceKey = "harbor.language"
    var id: Self { self }

    static func stored(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .system
    }

    func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> Self {
        guard self == .system else { return self }
        for identifier in preferredLanguages {
            let code = Locale(identifier: identifier).language.languageCode?.identifier
            if code == Self.arabic.rawValue { return .arabic }
            if code == Self.english.rawValue { return .english }
        }
        return .english
    }

    var locale: Locale { Locale(identifier: resolved().rawValue) }
    var layoutDirection: LayoutDirection { resolved() == .arabic ? .rightToLeft : .leftToRight }
    var tmdbLanguage: String { resolved() == .arabic ? "ar-SA" : "en-US" }

    var optionTitle: String {
        switch self {
        case .system: return HarborLocalization.text("System Language")
        case .arabic: return "العربية"
        case .english: return "English"
        }
    }
}

enum HarborLocalization {
    static func text(_ key: String, _ arguments: Any...) -> String {
        let language = HarborLanguage.stored().resolved()
        let format = translation(key, language: language)
        guard !arguments.isEmpty else { return format }
        let values: [CVarArg] = arguments.map { argument in
            if let number = argument as? Int {
                return number.formatted(.number.grouping(.never).locale(language.locale)) as NSString
            }
            return String(describing: argument) as NSString
        }
        return String(format: format, locale: language.locale, arguments: values)
    }

    static func translation(_ key: String, language: HarborLanguage) -> String {
        let code = language.resolved().rawValue
        guard let url = Bundle.main.url(forResource: code, withExtension: "lproj"),
              let bundle = Bundle(url: url) else { return key }
        return bundle.localizedString(forKey: key, value: key, table: "Localizable")
    }
}

@MainActor
struct HarborLanguagePicker: View {
    @AppStorage(HarborLanguage.preferenceKey) private var selection: HarborLanguage = .system

    var body: some View {
        Picker(HarborLocalization.text("Language"), selection: Binding(
            get: { selection },
            set: { newValue in
                if selection.resolved() != newValue.resolved() {
                    TMDBCatalogStore.shared.reset()
                }
                selection = newValue
            }
        )) {
            ForEach(HarborLanguage.allCases) { language in
                Text(language.optionTitle).tag(language)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("harbor.language")
    }
}
