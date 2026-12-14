import SwiftUI
import UIKit

enum HarborTypography {
    private static let installedSans: [String] = {
        UIFont.familyNames.filter { family in
            let normalized = family.lowercased().filter(\.isLetter)
            return normalized.contains("thmanyah") && normalized.contains("sans")
        }
        .flatMap { UIFont.fontNames(forFamilyName: $0) }
        .filter { UIFont(name: $0, size: 17) != nil }
        .sorted()
    }()

    static var installedBodyPostScriptName: String? {
        face("regular") ?? installedSans.first
    }

    static let body: Font = custom(installedBodyPostScriptName, size: 17, relativeTo: .body) ?? .system(.body)
    static let section: Font = custom(face("bold") ?? installedBodyPostScriptName, size: 20, relativeTo: .title3)
        ?? .system(.title3).weight(.bold)
    static let page: Font = custom(face("bold") ?? installedBodyPostScriptName, size: 34, relativeTo: .largeTitle)
        ?? .system(.largeTitle).weight(.bold)
    static let cinematic: Font = custom(face("bold") ?? installedBodyPostScriptName, size: 34, relativeTo: .largeTitle)
        ?? .system(.largeTitle, design: .serif).weight(.bold)
    static let control: Font = custom(face("medium") ?? installedBodyPostScriptName, size: 17, relativeTo: .body)
        ?? .system(.body).weight(.medium)

    private static func face(_ weight: String) -> String? {
        installedSans.first { $0.lowercased().hasSuffix(weight) }
    }

    private static func custom(_ name: String?, size: CGFloat, relativeTo style: Font.TextStyle) -> Font? {
        name.map { .custom($0, size: size, relativeTo: style) }
    }
}