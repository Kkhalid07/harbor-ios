import Foundation

struct ProfileConfiguration: Codable, Equatable {
    static let currentSchemaVersion = 2
    static let defaultCatalogRegion = "US"

    enum ContentLanguage: String, Codable, CaseIterable {
        case arabic = "ar"
        case english = "en"

        var title: String {
            let key = self == .arabic ? "Arabic" : "English"
            return HarborLocalization.text(key) + " · " + rawValue.uppercased()
        }

        var tmdbLanguage: String { self == .arabic ? "ar-SA" : "en-US" }
    }

    let schemaVersion: Int
    let profileID: UUID
    var catalogRegion: String
    var contentLanguage: ContentLanguage?
    var providers: ProfileProviderPreferences

    init(profileID: UUID, catalogRegion: String,
         providers: ProfileProviderPreferences = .defaults(for: .cinema)) {
        schemaVersion = Self.currentSchemaVersion
        self.profileID = profileID
        self.catalogRegion = catalogRegion
        self.providers = providers
    }

    static func supports(_ profile: HarborProfile) -> Bool {
        switch profile.contentKind ?? .cinema {
        case .cinema, .anime: return true
        case .reading, .live, .custom: return false
        }
    }
}