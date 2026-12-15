import Foundation
import SwiftUI
import UIKit

enum HarborColorMode: String, CaseIterable {
    static let key = "harbor.interface.colorMode"
    case dark, light, system

    var scheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    var title: String {
        switch self {
        case .dark: return HarborLocalization.text("Dark appearance")
        case .light: return HarborLocalization.text("Light appearance")
        case .system: return HarborLocalization.text("System appearance")
        }
    }
}

enum Theme {
    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light })
    }

    static let background = adaptive(dark: .black, light: .white)
    static let surface = adaptive(dark: UIColor(red: 0.075, green: 0.078, blue: 0.082, alpha: 1),
                                  light: UIColor(white: 0.955, alpha: 1))
    static let surfaceRaised = adaptive(dark: UIColor(red: 0.12, green: 0.123, blue: 0.13, alpha: 1),
                                        light: UIColor(white: 0.91, alpha: 1))
    static let surfaceSelected = adaptive(dark: UIColor(red: 0.16, green: 0.163, blue: 0.17, alpha: 1),
                                          light: UIColor(white: 0.86, alpha: 1))
    static let textPrimary = Color(uiColor: .label)
    static let textSecondary = adaptive(dark: .white.withAlphaComponent(0.58), light: .black.withAlphaComponent(0.65))
    static let accent = textPrimary
    static let onAccent = background
    static let accentSoft = adaptive(dark: UIColor(white: 0.18, alpha: 1), light: UIColor(white: 0.87, alpha: 1))
    static let border = textPrimary.opacity(0.09)
    static let barSurface = adaptive(dark: UIColor(white: 0.11, alpha: 1), light: UIColor(white: 0.96, alpha: 1))
    static let tabInactive = adaptive(dark: UIColor(white: 0.66, alpha: 1), light: UIColor(white: 0.4, alpha: 1))
    static let tabCyan = adaptive(dark: .systemCyan, light: .systemTeal)
    static let tabAmber = adaptive(dark: .systemOrange, light: UIColor(red: 0.67, green: 0.31, blue: 0, alpha: 1))

    static let cardRadius: CGFloat = 14
    static let pillRadius: CGFloat = 18
    static let touchTarget: CGFloat = 44
    static let contentPadding: CGFloat = 16
    static let itemSpacing: CGFloat = 12

    static func posterPlaceholder(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cardRadius)
            .fill(surfaceRaised)
            .frame(width: width, height: height)
            .overlay(
                Image(systemName: "film")
                    .foregroundColor(textSecondary.opacity(0.4))
            )
    }
}

extension Color {
    init(harborHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double
        switch cleaned.count {
        case 8:
            red = Double((value >> 24) & 0xFF) / 255
            green = Double((value >> 16) & 0xFF) / 255
            blue = Double((value >> 8) & 0xFF) / 255
            alpha = Double(value & 0xFF) / 255
        default:
            red = Double((value >> 16) & 0xFF) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
            alpha = 1
        }
        self.init(red: red, green: green, blue: blue, opacity: alpha)
    }
}
