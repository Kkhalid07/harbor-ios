import Foundation

struct ProfileConfiguration: Codable, Equatable {
    static let currentSchemaVersion = 2
    static let defaultCatalogRegion = "US"

    enum SetupState: String, Codable {
        case existingProfile
        case pending
        case incomplete
        case completed
        case skipped
    }

    static let currentSetupVersion = 1

    // Nil on records created before the welcome notice was introduced.
    enum WelcomeNotice: String, Codable {
        case pending, shown
    }

    var welcomeNotice: WelcomeNotice?

    mutating func recordSetup(_ state: SetupState) {
        // Leaving a reopened wizard never downgrades a previously completed setup.
        guard setupState != .completed || state == .completed else { return }
        setupState = state
        setupVersion = Self.currentSetupVersion
    }

    let schemaVersion: Int
    let profileID: UUID
    var catalogRegion: String
    var setupState: SetupState
    var setupVersion: Int?
    var providers: ProfileProviderPreferences

    init(profileID: UUID, catalogRegion: String, setupState: SetupState,
         providers: ProfileProviderPreferences = .defaults(for: .cinema),
         welcomeNotice: WelcomeNotice? = nil) {
        schemaVersion = Self.currentSchemaVersion
        self.profileID = profileID
        self.catalogRegion = catalogRegion
        self.setupState = setupState
        self.providers = providers
        self.welcomeNotice = welcomeNotice
    }

    static func supports(_ profile: HarborProfile) -> Bool {
        switch profile.contentKind ?? .cinema {
        case .cinema, .anime: return true
        case .reading, .live, .custom: return false
        }
    }
}