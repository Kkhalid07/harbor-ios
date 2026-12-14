import Foundation

@MainActor
struct ProfileConfigurationStore {
    private static let legacyRegionKey = "harbor.region"
    private let storage: UserDefaults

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
        if let stored = storage.object(forKey: key) {
            guard let data = stored as? Data,
                  let configuration = try? JSONDecoder().decode(ProfileConfiguration.self, from: data),
                  configuration.schemaVersion == ProfileConfiguration.currentSchemaVersion,
                  configuration.profileID == profile.id else { return nil }
            return configuration
        }

        let configuration = ProfileConfiguration(
            profileID: profile.id, catalogRegion: legacyRegion(for: profile.id),
            setupState: initialSetupState
        )
        write(configuration)
        return configuration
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