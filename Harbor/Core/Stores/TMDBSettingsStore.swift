import Combine
import Foundation

@MainActor
final class TMDBSettingsStore: ObservableObject {
    static let shared = TMDBSettingsStore()

    @Published private(set) var apiKey = ""
    @Published private(set) var connectionState: ProviderConnectionState = .notConfigured
    @Published private(set) var errorMessage: String?

    private let profiles: HarborProfiles
    private let credentials: ProfileProviderCredentials
    private let tester: ProviderConnectionTester
    private var verification: Task<ProviderConnectionState, Never>?
    private var verificationID: UUID?

    var hasAPIKey: Bool { !apiKey.isEmpty }

    init(client: TMDBKeyValidating = TMDBClient.shared, profiles: HarborProfiles? = nil,
         storage: ProviderCredentialVault.Storage = .keychain) {
        let profiles = profiles ?? .shared
        self.profiles = profiles
        credentials = ProfileProviderCredentials(profiles: profiles, storage: storage)
        tester = ProviderConnectionTester(tmdb: client)
        restoreForProfile()
    }

    @discardableResult
    func verifyAndSave(_ candidate: String) async -> Bool {
        guard verification == nil, !Task.isCancelled else { return false }
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = HarborLocalization.text("Enter your TMDB v3 API key.")
            return false
        }
        let id = profiles.activeID
        let generation = profiles.activeProfileGeneration
        let attempt = UUID()
        let previousState = connectionState
        let tester = tester
        connectionState = .checking
        errorMessage = nil
        verificationID = attempt
        let task = Task { await tester.check(.tmdb, credential: trimmed) }
        verification = task
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard verificationID == attempt else { return false }
        verification = nil
        verificationID = nil
        guard profiles.activeProfileGeneration == generation else {
            restoreForProfile()
            return false
        }
        guard !Task.isCancelled, result != .cancelled else {
            connectionState = previousState
            return false
        }
        guard result == .connected else {
            connectionState = hasAPIKey && trimmed != apiKey ? previousState : result
            errorMessage = result.title
            return false
        }
        do {
            if trimmed != apiKey {
                let previous = profiles.configuration(for: id)?.providers.credentialReferences[.tmdb]
                let reference = try credentials.replace(trimmed, for: .tmdb, in: id)
                if let previous, previous != reference { try? credentials.removeUnreferenced(previous) }
                TMDBCatalogStore.shared.reset()
            }
            apiKey = trimmed
            connectionState = .connected
            return true
        } catch {
            connectionState = .failed(.storageUnavailable)
            errorMessage = connectionState.title
            return false
        }
    }

    func restoreForProfile() {
        cancelVerification()
        errorMessage = nil
        do {
            apiKey = try credentials.credential(for: .tmdb, in: profiles.activeID) ?? ""
            connectionState = apiKey.isEmpty ? .notConfigured : .credentialSaved
        } catch {
            apiKey = ""
            connectionState = .failed(.storageUnavailable)
            errorMessage = connectionState.title
        }
    }

    func removeAPIKey() {
        cancelVerification()
        do {
            if let reference = try credentials.detach(.tmdb, from: profiles.activeID) {
                try? credentials.removeUnreferenced(reference)
            }
            apiKey = ""
            connectionState = .notConfigured
            errorMessage = nil
            TMDBCatalogStore.shared.reset()
        } catch {
            connectionState = .failed(.storageUnavailable)
            errorMessage = connectionState.title
        }
    }

    private func cancelVerification() {
        verification?.cancel()
        verification = nil
        verificationID = nil
    }
}