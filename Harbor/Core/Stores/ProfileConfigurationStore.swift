import Foundation

@MainActor
struct ProfileConfigurationStore {
    private static let legacyRegionKey = "harbor.region"
    private let storage: UserDefaults

    private struct VersionOne: Decodable {
        let schemaVersion: Int
        let profileID: UUID
        let catalogRegion: String
    }

    init(storage: UserDefaults) {
        self.storage = storage
    }

    nonisolated static func storageKey(for profileID: UUID) -> String {
        "harbor.profile-configuration.\(profileID.uuidString)"
    }

    func configuration(for profile: HarborProfile) -> ProfileConfiguration? {
        guard ProfileConfiguration.supports(profile) else { return nil }
        let key = Self.storageKey(for: profile.id)
        if let stored = storage.object(forKey: key) {
            guard let data = stored as? Data else { return nil }
            if let current = try? JSONDecoder().decode(ProfileConfiguration.self, from: data),
               current.schemaVersion == ProfileConfiguration.currentSchemaVersion, current.profileID == profile.id {
                // Drop only obsolete fields from recognized records, preserving provider references.
                if var fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   fields["setupState"] != nil || fields["welcomeNotice"] != nil || fields["setupVersion"] != nil {
                    fields.removeValue(forKey: "setupState")
                    fields.removeValue(forKey: "setupVersion")
                    fields.removeValue(forKey: "welcomeNotice")
                    if let cleaned = try? JSONSerialization.data(withJSONObject: fields) {
                        storage.set(cleaned, forKey: key)
                    }
                }
                return current
            }
            guard let old = try? JSONDecoder().decode(VersionOne.self, from: data),
                  old.schemaVersion == 1, old.profileID == profile.id else { return nil }
            let migrated = ProfileConfiguration(profileID: old.profileID, catalogRegion: old.catalogRegion,
                                                providers: .defaults(for: profile.contentKind ?? .cinema))
            write(migrated)
            return migrated
        }

        let configuration = ProfileConfiguration(
            profileID: profile.id, catalogRegion: legacyRegion(for: profile.id),
            providers: .defaults(for: profile.contentKind ?? .cinema)
        )
        write(configuration)
        return configuration
    }

    @discardableResult
    func update(for profile: HarborProfile, _ change: (inout ProfileConfiguration) -> Void) -> Bool {
        guard var configuration = configuration(for: profile) else { return false }
        let previousRegion = configuration.catalogRegion
        change(&configuration)
        guard write(configuration) else { return false }
        if previousRegion != configuration.catalogRegion {
            storage.set(configuration.catalogRegion, forKey: legacyKey(for: profile.id))
        }
        return true
    }

    func retainedConfiguration(for profileID: UUID) -> ProfileConfiguration? {
        guard let data = storage.data(forKey: Self.storageKey(for: profileID)),
              let config = try? JSONDecoder().decode(ProfileConfiguration.self, from: data),
              config.schemaVersion == ProfileConfiguration.currentSchemaVersion, config.profileID == profileID else { return nil }
        return config
    }

    func updateRetained(for profileID: UUID, _ change: (inout ProfileConfiguration) -> Void) -> Bool {
        guard var config = retainedConfiguration(for: profileID) else { return false }
        change(&config)
        return write(config)
    }

    func mayReference(_ reference: ProviderCredentialReference, profileID: UUID) -> Bool {
        guard let stored = storage.object(forKey: Self.storageKey(for: profileID)) else { return false }
        guard let data = stored as? Data else { return true }
        if let current = try? JSONDecoder().decode(ProfileConfiguration.self, from: data),
           current.schemaVersion == ProfileConfiguration.currentSchemaVersion, current.profileID == profileID {
            return current.providers.credentialReferences.values.contains(reference)
        }
        if let old = try? JSONDecoder().decode(VersionOne.self, from: data),
           old.schemaVersion == 1, old.profileID == profileID { return false }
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

    @discardableResult
    private func write(_ configuration: ProfileConfiguration) -> Bool {
        guard let data = try? JSONEncoder().encode(configuration) else { return false }
        let key = Self.storageKey(for: configuration.profileID)
        storage.set(data, forKey: key)
        return storage.data(forKey: key) == data
    }
}