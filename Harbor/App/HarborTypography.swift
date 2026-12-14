import SwiftUI
import UIKit

enum HarborTypography {
    enum Role: Equatable {
        case tab, caption, footnote, secondary, body, control, headline, section, title, page, cinematic

        var style: Font.TextStyle {
            switch self {
            case .tab: return .caption2
            case .caption: return .caption
            case .footnote: return .footnote
            case .secondary: return .subheadline
            case .body, .control: return .body
            case .headline: return .headline
            case .section: return .title3
            case .title: return .title
            case .page, .cinematic: return .largeTitle
            }
        }

        var size: CGFloat {
            switch self {
            case .tab: return 11
            case .caption: return 12
            case .footnote: return 13
            case .secondary: return 15
            case .body, .control, .headline: return 17
            case .section: return 20
            case .title: return 28
            case .page, .cinematic: return 34
            }
        }

        var weight: Font.Weight {
            switch self {
            case .caption, .footnote, .secondary, .body: return .regular
            case .control: return .medium
            case .tab, .headline: return .semibold
            case .section, .title, .page, .cinematic: return .bold
            }
        }
    }

    struct ArabicFonts: Equatable {
        let regular: String
        let medium: String
        let bold: String

        func name(for role: Role) -> String {
            switch role {
            case .caption, .footnote, .secondary, .body: return regular
            case .tab, .control, .headline: return medium
            case .section, .title, .page, .cinematic: return bold
            }
        }
    }

    static func arabicFonts(for language: HarborLanguage) -> ArabicFonts? {
        guard language == .arabic else { return nil }
        return installedThmanyahFaces
    }

    private static let installedThmanyahFaces: ArabicFonts? = {
        let candidates = ["ThmanyahSans-Regular", "ThmanyahSans-Normal", "ThmanyahSans",
                          "ThmanyahSans-Medium", "ThmanyahSans-Bold"]
        return resolveThmanyahFaces(candidates.compactMap { UIFont(name: $0, size: 17)?.fontName })
    }()

    static func resolveThmanyahFaces(_ names: [String]) -> ArabicFonts? {
        let faces = names.filter { $0.lowercased().filter(\.isLetter).hasPrefix("thmanyahsans") }
        guard let regular = faces.first(where: {
            let name = $0.lowercased().filter(\.isLetter)
            return name == "thmanyahsans" || name.hasSuffix("regular") || name.hasSuffix("normal")
        }) else { return nil }
        let medium = faces.first { $0.lowercased().hasSuffix("medium") } ?? regular
        let bold = faces.first { $0.lowercased().hasSuffix("-bold") }
            ?? faces.first { $0.lowercased().hasSuffix("bold") } ?? medium
        return ArabicFonts(regular: regular, medium: medium, bold: bold)
    }

    static func font(for role: Role, arabicFonts: ArabicFonts?) -> Font {
        if let arabicFonts {
            return .custom(arabicFonts.name(for: role), size: role.size, relativeTo: role.style)
        }
        return .system(role.style, design: role == .cinematic ? .serif : .default).weight(role.weight)
    }
}

private struct HarborArabicFontsKey: EnvironmentKey {
    static let defaultValue: HarborTypography.ArabicFonts? = nil
}

extension EnvironmentValues {
    var harborArabicFonts: HarborTypography.ArabicFonts? {
        get { self[HarborArabicFontsKey.self] }
        set { self[HarborArabicFontsKey.self] = newValue }
    }
}

private struct HarborFont: ViewModifier {
    let role: HarborTypography.Role
    @Environment(\.harborArabicFonts) private var arabicFonts

    func body(content: Content) -> some View {
        content.font(HarborTypography.font(for: role, arabicFonts: arabicFonts))
    }
}

extension View {
    func harborFont(_ role: HarborTypography.Role) -> some View {
        modifier(HarborFont(role: role))
    }
}
