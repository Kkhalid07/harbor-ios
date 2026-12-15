import Combine
import Foundation

@MainActor
final class ProfileExperienceModel: ObservableObject {
    struct SavedCredential: Identifiable {
        let id: ProviderCredentialReference
        let number: Int
        let linkedProfiles: [String]

        var title: String { HarborLocalization.text("Saved credential %@", number) }
    }

    struct Deletion: Identifiable {
        let credential: SavedCredential
        let profileIDs: Set<UUID>
        var id: ProviderCredentialReference { credential.id }
    }

    static let regions = ["US", "UK", "CA", "AU", "DE", "FR", "ES", "IT", "NL", "BR", "MX", "AR", "JP", "KR", "SE", "PL"]

    let profile: HarborProfile
    let providers: [ProviderDefinition]
    private let profiles: HarborProfiles
    private let credentials: ProfileProviderCredentials
    private let tester: ProviderConnectionTester
    private let generation: UUID

    @Published var region: String
    @Published private(set) var configuration: ProfileConfiguration?
    @Published private(set) var saved: [ProviderID: [SavedCredential]] = [:]
    @Published private(set) var edits: [ProviderID: ProfileProviderCredentials.Edit] = [:]
    @Published private(set) var statuses: [ProviderID: ProviderConnectionState] = [:]
    @Published private(set) var storageError = false
    @Published var deletion: Deletion?

    private var verification: Task<Void, Never>?
    private var attempt = UUID()

    init(profile: HarborProfile, profiles: HarborProfiles? = nil, tester: ProviderConnectionTester? = nil,
         storage: ProviderCredentialVault.Storage = .keychain) {
        let profiles = profiles ?? .shared
        self.profiles = profiles
        self.profile = profile
        self.tester = tester ?? ProviderConnectionTester()
        generation = profiles.activeProfileGeneration
        credentials = ProfileProviderCredentials(profiles: profiles, storage: storage)
        providers = ProviderRegistry.available(for: profile.contentKind ?? .cinema)
        let config = profiles.configuration(for: profile.id)
        configuration = config
        region = config?.catalogRegion ?? ProfileConfiguration.defaultCatalogRegion
    }

    var canContinue: Bool {
        profiles.activeProfileGeneration == generation
            && profiles.profiles.contains { $0.id == profile.id && $0.contentKind == profile.contentKind }
    }

    var canSave: Bool {
        !statuses.values.contains(.checking) && edits.allSatisfy { entry in
            if case .new = entry.value { return statuses[entry.key] == .connected }
            return true
        }
    }

    func refreshSaved() {
        guard canContinue else { return }
        configuration = profiles.configuration(for: profile.id)
        for provider in providers where provider.authentication == .apiKey {
            do {
                saved[provider.id] = try credentials.savedReferences(for: provider.id).enumerated().map { number, id in
                    SavedCredential(id: id, number: number + 1,
                                    linkedProfiles: credentials.linkedProfiles(for: id).map(\.displayTitle))
                }
            } catch {
                storageError = true
            }
        }
    }

    func status(for provider: ProviderID) -> ProviderConnectionState {
        if let status = statuses[provider] { return status }
        if let edit = edits[provider] {
            if case .saved = edit { return .credentialSaved }
            return .notConfigured
        }
        if configuration?.providers.credentialReferences[provider] != nil { return .credentialSaved }
        if provider == .tmdb, profiles.activeID == profile.id { return TMDBSettingsStore.shared.connectionState }
        return .notConfigured
    }

    func edit(_ edit: ProfileProviderCredentials.Edit?, for provider: ProviderID) {
        cancelVerification()
        edits[provider] = edit
        statuses[provider] = nil
        storageError = false
    }

    func verify(_ provider: ProviderID) {
        guard canContinue, verification == nil else { return }
        let key: String?
        do {
            switch edits[provider] {
            case .new(let value): key = value
            case .saved(let reference): key = try credentials.storedSecret(for: reference)
            case .detach: key = nil
            case nil:
                key = try credentials.secretForVerification(provider, profileID: profile.id)
            }
        } catch {
            statuses[provider] = .failed(.storageUnavailable)
            return
        }
        let token = UUID()
        attempt = token
        statuses[provider] = .checking
        let tester = tester
        verification = Task { [weak self] in
            let result = await tester.check(provider, credential: key)
            guard let self, self.attempt == token else { return }
            self.verification = nil
            guard !Task.isCancelled, self.canContinue else { return }
            self.statuses[provider] = result
        }
    }

    func cancelVerification() {
        attempt = UUID()
        verification?.cancel()
        verification = nil
        statuses = statuses.filter { $0.value != .checking }
    }

    func setContentLanguage(_ language: ProfileConfiguration.ContentLanguage?) {
        guard canContinue else { return }
        let previous = profiles.activeContentLanguage
        let saved = profiles.updateConfiguration(for: profile.id) { $0.contentLanguage = language }
        storageError = !saved
        guard saved else { return }
        configuration = profiles.configuration(for: profile.id)
        if previous != profiles.activeContentLanguage, profiles === HarborProfiles.shared {
            TMDBCatalogStore.shared.reset()
        }
    }

    func setRegion(_ value: String) {
        guard canContinue else { return }
        profiles.setCatalogRegion(value, for: profile.id)
        configuration = profiles.configuration(for: profile.id)
        region = configuration?.catalogRegion ?? region
    }

    @discardableResult
    func save() -> Bool {
        guard canContinue, canSave else { return false }
        let changedTMDB = edits[.tmdb] != nil
        do {
            try credentials.commit(edits, to: profile.id) { _ in }
            for (provider, edit) in edits {
                if case .detach = edit { statuses[provider] = nil }
            }
            edits.removeAll()
            storageError = false
            refreshSaved()
            if changedTMDB, profiles.activeID == profile.id { reloadActiveTMDB() }
            return true
        } catch {
            storageError = true
            return false
        }
    }

    func proposeDeletion(_ credential: SavedCredential) {
        let linked = credentials.linkedProfiles(for: credential.id)
        deletion = Deletion(credential: SavedCredential(id: credential.id, number: credential.number,
                                                         linkedProfiles: linked.map(\.displayTitle)),
                            profileIDs: Set(linked.map(\.id)))
    }

    func delete(_ target: Deletion) {
        guard canContinue else { return }
        cancelVerification()
        do {
            try credentials.delete(target.id, confirming: target.profileIDs)
            edit(nil, for: target.id.provider)
            if target.id.provider == .tmdb, target.profileIDs.contains(profiles.activeID) { reloadActiveTMDB() }
            refreshSaved()
        } catch {
            storageError = true
        }
    }

    private func reloadActiveTMDB() {
        TMDBSettingsStore.shared.restoreForProfile()
        TMDBCatalogStore.shared.reset()
    }
}