import Foundation

struct ProfileConfiguration: Codable, Equatable {
    static let currentSchemaVersion = 1
    static let defaultCatalogRegion = "US"

    enum SetupState: String, Codable {
        case existingProfile
        case pending
    }

    let schemaVersion: Int
    let profileID: UUID
    var catalogRegion: String
    let setupState: SetupState

    init(profileID: UUID, catalogRegion: String, setupState: SetupState) {
        schemaVersion = Self.currentSchemaVersion
        self.profileID = profileID
        self.catalogRegion = catalogRegion
        self.setupState = setupState
    }

    static func supports(_ profile: HarborProfile) -> Bool {
        switch profile.contentKind ?? .cinema {
        case .cinema, .anime: return true
        case .reading, .live, .custom: return false
        }
    }
}