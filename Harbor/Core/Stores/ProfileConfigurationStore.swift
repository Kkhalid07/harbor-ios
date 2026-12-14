import Foundation

@MainActor
struct ProfileConfigurationStore {
    private static let legacyRegionKey = "harbor.region"
    private let storage: UserDefaults

    private struct VersionOne: Decodable {
        let schemaVersion: Int
        let profileID: UUID
        let catalogRegion: String
        let setupState: ProfileConfiguration.SetupState
    }

    init(storage: UserDefaults) {
        self.storage = storage
    }

    nonisolated static func storageKey(for profileID: UUID) -> String {
        "harbor.profile-configuration.\(profileID.uuidString)"
    }

    func configuration(
        for profile: HarborProfile,
        initialSetupState: ProfileConfiguration.SetupState = .existingProfile
    ) -> ProfileConfiguration? {
        guard ProfileConfiguration.supports(profile) else { return nil }
        let key = Self.storageKey(for: profile.id)
        let defaults = ProfileProviderPreferences.defaults(for: profile.contentKind ?? .cinema)
        if let stored = storage.object(forKey: key) {
            guard let data = stored as? Data else { return nil }
            if let current = try? JSONDecoder().decode(ProfileConfiguration.self, from: data),
               current.schemaVersion == ProfileConfiguration.currentSchemaVersion, current.profileID == profile.id {
                return current
            }
            guard let old = try? JSONDecoder().decode(VersionOne.self, from: data),
                  old.schemaVersion == 1, old.profileID == profile.id,
                  old.setupState == .pending || old.setupState == .existingProfile else { return nil }
            let migrated = ProfileConfiguration(profileID: old.profileID, catalogRegion: old.catalogRegion,
                                                setupState: old.setupState, providers: defaults)
            write(migrated)
            return migrated
        }

        let configuration = ProfileConfiguration(
            profileID: profile.id, catalogRegion: legacyRegion(for: profile.id),
            setupState: initialSetupState, providers: defaults
        )
        write(configuration)
        return configuration
    }

    @discardableResult
    func update(for profile: HarborProfile, _ change: (inout ProfileConfiguration) -> Void) -> Bool {
        guard var configuration = configuration(for: profile) else { return false }
        change(&configuration)
        write(configuration)
        return true
    }

    func catalogRegion(for profile: HarborProfile) -> String {
        configuration(for: profile)?.catalogRegion ?? legacyRegion(for: profile.id)
    }

    func setCatalogRegion(_ region: String, for profile: HarborProfile) {
        if var configuration = configuration(for: profile), configuration.catalogRegion != region {
            configuration.catalogRegion = region
            write(configuration)
        }
        // Keep the fallback and older app versions able to read a user edit.
        storage.set(region, forKey: legacyKey(for: profile.id))
    }

    private func legacyKey(for profileID: UUID) -> String {
        HarborProfiles.scoped(Self.legacyRegionKey, for: profileID)
    }

    private func legacyRegion(for profileID: UUID) -> String {
        storage.string(forKey: legacyKey(for: profileID)) ?? ProfileConfiguration.defaultCatalogRegion
    }

    private func write(_ configuration: ProfileConfiguration) {
        guard let data = try? JSONEncoder().encode(configuration) else { return }
        storage.set(data, forKey: Self.storageKey(for: configuration.profileID))
    }
}