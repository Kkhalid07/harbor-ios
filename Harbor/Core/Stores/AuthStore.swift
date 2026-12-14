import Combine
import Foundation

@MainActor
final class AuthStore: ObservableObject {
    static let shared = AuthStore()

    private static let authKeyAccount = "authKey"
    private static let userCacheKey = "harbor.userCache"
    private static let linkedAccountKey = "harbor.profile.stremioAccount"
    private(set) var generation = UUID()
    private var requestCancellations: [UUID: () -> Void] = [:]

    func withProfileRequest<Value>(_ operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        let id = UUID()
        let task = Task { @MainActor in
            try Task.checkCancellation()
            let value = try await operation()
            try Task.checkCancellation()
            return value
        }
        requestCancellations[id] = { task.cancel() }
        defer { requestCancellations[id] = nil }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
    private var refreshTask: Task<Void, Never>?

    @Published private(set) var authKey: String?
    @Published private(set) var user: StremioUser?

    var isSignedIn: Bool { authKey != nil }

    private init() { restoreSession() }

    func signIn(email: String, password: String) async throws {
        let id = HarborProfiles.shared.activeID
        let expected = generation
        let response = try await withProfileRequest {
            try await StremioAPI.shared.login(email: email, password: password)
        }
        guard !Task.isCancelled, expected == generation, id == HarborProfiles.shared.activeID else {
            throw CancellationError()
        }
        guard Keychain.set(response.authKey, for: Self.authKeyAccount) else {
            throw ProfileSessionError.couldNotSave
        }
        generation = UUID()
        remember(response.user, for: HarborProfile.primaryID)
        user = response.user
        authKey = response.authKey
    }

    func switchProfile(to id: UUID) {
        let profiles = HarborProfiles.shared
        guard profiles.activeID != id, profiles.profiles.contains(where: { $0.id == id }) else { return }
        invalidateProfileScope()
        profiles.select(id)
        TMDBSettingsStore.shared.restoreForProfile()
        TMDBCatalogStore.shared.reset()
    }

    func legacySession(for id: UUID) -> String? {
        guard id != HarborProfile.primaryID else { return nil }
        return Keychain.string(for: HarborProfiles.scoped(Self.authKeyAccount, for: id))
    }

    @discardableResult
    func deleteProfile(_ id: UUID) -> Bool {
        let profiles = HarborProfiles.shared
        guard profiles.canRemove(id) else { return false }
        let references = Set(profiles.retainedConfiguration(for: id)?.providers.credentialReferences.values.map { $0 } ?? [])
        if id == profiles.activeID { switchProfile(to: HarborProfile.primaryID) }
        guard profiles.remove(id) else { return false }

        let credentials = ProfileProviderCredentials(profiles: profiles)
        var succeeded = Keychain.removeProfileEntries(for: id)
        for reference in references {
            do { try credentials.removeUnreferenced(reference) }
            catch ProviderCredentialVault.Failure.stillReferenced { continue }
            catch { succeeded = false }
        }
        return succeeded
    }

    func signOut() {
        let keyToRevoke = authKey
        clearCurrentSession()
        guard let keyToRevoke else { return }
        Task { _ = try? await StremioAPI.shared.logout(authKey: keyToRevoke) }
    }

    private func invalidateProfileScope() {
        generation = UUID()
        requestCancellations.values.forEach { $0() }
        requestCancellations.removeAll()
        LibraryStore.shared.reset()
        CatalogStore.shared.reset()
        AddonManager.shared.reset()
    }

    private func invalidateInMemorySession() {
        refreshTask?.cancel()
        refreshTask = nil
        authKey = nil
        user = nil
        invalidateProfileScope()
    }

    private func clearCurrentSession() {
        let profile = HarborProfile.primaryID
        Keychain.delete(account: HarborProfiles.scoped(Self.authKeyAccount, for: profile))
        UserDefaults.standard.removeObject(forKey: HarborProfiles.scoped(Self.userCacheKey, for: profile))
        invalidateInMemorySession()
    }

    private func restoreSession() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-HarborUITestSignedIn") {
            authKey = "harbor-ui-test-session"
            user = StremioUser(id: "harbor-ui-test-user", email: "viewer@example.invalid",
                               fullname: "Harbor Viewer", avatar: nil)
            return
        }
        #endif

        let profile = HarborProfile.primaryID
        user = Self.cachedUser(for: profile)
        authKey = Keychain.string(for: HarborProfiles.scoped(Self.authKeyAccount, for: profile))
        guard let key = authKey else { user = nil; return }
        if let user { remember(user, for: profile) }
        // Account refresh belongs to the shared Stremio login, independently of the selected profile.
        refreshTask = Task { [weak self] in
            do {
                let fresh = try await StremioAPI.shared.getUser(authKey: key)
                guard let self, !Task.isCancelled, self.authKey == key else { return }
                self.remember(fresh, for: profile)
                self.user = fresh
            } catch let error as StremioAPIError where error.invalidatesSession {
                guard let self, !Task.isCancelled, self.authKey == key else { return }
                self.clearCurrentSession()
            } catch {
                // A network outage does not invalidate the cached session.
            }
        }
    }

    private func remember(_ user: StremioUser, for id: UUID) {
        if let data = try? JSONEncoder().encode(user) {
            UserDefaults.standard.set(data, forKey: HarborProfiles.scoped(Self.userCacheKey, for: id))
        }
        UserDefaults.standard.set(user.id, forKey: HarborProfiles.scoped(Self.linkedAccountKey, for: id))
    }

    private static func cachedUser(for id: UUID) -> StremioUser? {
        UserDefaults.standard.data(forKey: HarborProfiles.scoped(userCacheKey, for: id)).flatMap {
            try? JSONDecoder().decode(StremioUser.self, from: $0)
        }
    }

    private static func accountID(for id: UUID) -> String? {
        UserDefaults.standard.string(forKey: HarborProfiles.scoped(linkedAccountKey, for: id))
            ?? cachedUser(for: id)?.id
    }
}

private enum ProfileSessionError: LocalizedError {
    case accountAlreadyLinked, couldNotSave, unverifiedExistingAccount

    var errorDescription: String? {
        switch self {
        case .accountAlreadyLinked:
            return HarborLocalization.text("This Stremio account is already linked to another profile.")
        case .couldNotSave:
            return HarborLocalization.text("Harbor could not save the session securely.")
        case .unverifiedExistingAccount:
            return HarborLocalization.text("Open your existing profile online before linking a new Stremio account.")
        }
    }
}
