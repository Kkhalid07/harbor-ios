import Foundation

@MainActor
struct ProfileProviderCredentials {
    private static let legacyTMDBAccount = "tmdb-api-key"

    private let profiles: HarborProfiles
    private let storage: ProviderCredentialVault.Storage
    private let vault: ProviderCredentialVault

    init(profiles: HarborProfiles, storage: ProviderCredentialVault.Storage = .keychain) {
        self.profiles = profiles
        self.storage = storage
        vault = ProviderCredentialVault(storage: storage)
    }

    func credential(for provider: ProviderID, in profileID: UUID) throws -> String? {
        guard let profile = profile(profileID) else { throw ProviderCredentialVault.Failure.unsupportedProfileOrProvider }
        let legacy = legacyAccount(for: provider, profileID: profileID)
        guard let config = profiles.configuration(for: profile.id) else {
            if let previous = try legacyCredential(legacy) { return previous }
            // An existing profile can change to a content kind that does not use provider preferences.
            if provider == .tmdb, let reference = profiles.retainedConfiguration(for: profileID)?
                .providers.credentialReferences[provider], reference.provider == provider {
                return try vault.credential(for: reference)
            }
            return nil
        }
        guard ProviderRegistry.available(for: profile.contentKind ?? .cinema)
            .contains(where: { $0.id == provider }) else {
            throw ProviderCredentialVault.Failure.unsupportedProfileOrProvider
        }
        if let reference = config.providers.credentialReferences[provider] {
            guard reference.provider == provider else { throw ProviderCredentialVault.Failure.missingCredential }
            guard let account = legacy, !config.providers.legacyCredentialHandled.contains(provider) else {
                return try vault.credential(for: reference)
            }
            do {
                let secret = try vault.credential(for: reference)
                // This is a subsequent read of the reference. The old entry was kept for recovery
                // during the initial migration write.
                if storage.remove(account) {
                    _ = profiles.updateConfiguration(for: profileID) {
                        $0.providers.legacyCredentialHandled.insert(provider)
                    }
                }
                return secret
            } catch {
                if let previous = try legacyCredential(account) { return previous }
                throw error
            }
        }
        guard !config.providers.legacyCredentialHandled.contains(provider),
              let previous = try legacyCredential(legacy) else { return nil }
        // Failure leaves the pre-upgrade credential in place and usable.
        if let reference = try? vault.save(previous, provider: provider) {
            _ = profiles.updateConfiguration(for: profileID) {
                $0.providers.credentialReferences[provider] = reference
            }
        }
        return previous
    }

    @discardableResult
    func replace(_ secret: String, for provider: ProviderID, in profileID: UUID) throws -> ProviderCredentialReference? {
        guard let profile = profile(profileID), !secret.isEmpty else {
            throw ProviderCredentialVault.Failure.invalidCredential
        }
        if profiles.configuration(for: profile.id) == nil,
           let account = legacyAccount(for: provider, profileID: profileID) {
            if profiles.retainedConfiguration(for: profileID)?.providers.credentialReferences[provider] != nil {
                let reference = try vault.save(secret, provider: provider)
                guard profiles.updateRetainedConfiguration(for: profileID, {
                    $0.providers.credentialReferences[provider] = reference
                }), storage.remove(account) else { throw ProviderCredentialVault.Failure.storageUnavailable }
                return reference
            }
            guard storage.write(account, Data(secret.utf8)) else { throw ProviderCredentialVault.Failure.storageUnavailable }
            return nil
        }
        try checkSupport(for: provider, in: profile)
        let reference = try vault.save(secret, provider: provider)
        try attach(reference, to: profile.id)
        return reference
    }

    func attach(_ reference: ProviderCredentialReference, to profileID: UUID) throws {
        guard let profile = profile(profileID) else { throw ProviderCredentialVault.Failure.unsupportedProfileOrProvider }
        try checkSupport(for: reference.provider, in: profile)
        _ = try vault.credential(for: reference)
        guard profiles.updateConfiguration(for: profileID, {
            $0.providers.credentialReferences[reference.provider] = reference
            $0.providers.legacyCredentialHandled.insert(reference.provider)
        }) else { throw ProviderCredentialVault.Failure.storageUnavailable }
        if let legacy = legacyAccount(for: reference.provider, profileID: profileID) {
            _ = storage.remove(legacy)
        }
    }

    @discardableResult
    func detach(_ provider: ProviderID, from profileID: UUID) throws -> ProviderCredentialReference? {
        guard profile(profileID) != nil else { throw ProviderCredentialVault.Failure.unsupportedProfileOrProvider }
        let legacy = legacyAccount(for: provider, profileID: profileID)
        guard let config = profiles.configuration(for: profileID) else {
            if let legacy, !storage.remove(legacy) { throw ProviderCredentialVault.Failure.storageUnavailable }
            if provider == .tmdb, let previous = profiles.retainedConfiguration(for: profileID)?
                .providers.credentialReferences[provider] {
                guard profiles.updateRetainedConfiguration(for: profileID, {
                    $0.providers.credentialReferences.removeValue(forKey: provider)
                    $0.providers.legacyCredentialHandled.insert(provider)
                }) else { throw ProviderCredentialVault.Failure.storageUnavailable }
                return previous
            }
            return nil
        }
        let previous = config.providers.credentialReferences[provider]
        guard profiles.updateConfiguration(for: profileID, {
            $0.providers.credentialReferences.removeValue(forKey: provider)
            $0.providers.legacyCredentialHandled.insert(provider)
        }) else { throw ProviderCredentialVault.Failure.storageUnavailable }
        if let legacy, !storage.remove(legacy) { throw ProviderCredentialVault.Failure.storageUnavailable }
        return previous
    }

    func removeUnreferenced(_ reference: ProviderCredentialReference) throws {
        guard !profiles.mayReferenceCredential(reference) else { throw ProviderCredentialVault.Failure.stillReferenced }
        try vault.remove(reference)
    }

    private func checkSupport(for provider: ProviderID, in profile: HarborProfile) throws {
        guard let definition = ProviderRegistry.definition(provider), definition.isIntegrated,
              definition.profileKinds.contains(profile.contentKind ?? .cinema),
              definition.authentication == .apiKey || definition.authentication == .clientIDOrOAuth,
              profiles.configuration(for: profile.id) != nil else {
            throw ProviderCredentialVault.Failure.unsupportedProfileOrProvider
        }
    }

    private func profile(_ id: UUID) -> HarborProfile? {
        profiles.profiles.first { $0.id == id }
    }

    private func legacyAccount(for provider: ProviderID, profileID: UUID) -> String? {
        provider == .tmdb ? HarborProfiles.scoped(Self.legacyTMDBAccount, for: profileID) : nil
    }

    private func legacyCredential(_ account: String?) throws -> String? {
        guard let account, let data = try storage.read(account) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}