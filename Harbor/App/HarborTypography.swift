import SwiftUI

enum HarborTypography {
    static let body: Font = .system(.body)
    static let section: Font = .system(.title3).weight(.bold)
    static let page: Font = .system(.largeTitle).weight(.bold)
    static let cinematic: Font = .system(.largeTitle, design: .serif).weight(.bold)
}