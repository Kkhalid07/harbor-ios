import Combine
import Foundation

@MainActor
final class TMDBSettingsStore: ObservableObject {
    enum ValidationState: Equatable {
        case idle
        case checking
        case valid
        case invalid
    }

    static let shared = TMDBSettingsStore()
    private static let keychainAccount = "tmdb-api-key"

    @Published private(set) var apiKey: String
    @Published private(set) var validationState: ValidationState
    @Published private(set) var errorMessage: String?

    private let client: TMDBKeyValidating

    var hasAPIKey: Bool { !apiKey.isEmpty }

    init(client: TMDBKeyValidating = TMDBClient.shared) {
        self.client = client
        let stored = Keychain.string(for: HarborProfiles.scoped(Self.keychainAccount)) ?? ""
        apiKey = stored
        validationState = stored.isEmpty ? .idle : .valid
    }

    @discardableResult
    func verifyAndSave(_ candidate: String) async -> Bool {
        let profile = HarborProfiles.storedID()
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            validationState = .invalid
            errorMessage = HarborLocalization.text("Enter your TMDB v3 API key.")
            return false
        }
        validationState = .checking
        errorMessage = nil
        do {
            try await client.validate(apiKey: trimmed)
            guard !Task.isCancelled, HarborProfiles.storedID() == profile else { return false }
            guard Keychain.set(trimmed, for: HarborProfiles.scoped(Self.keychainAccount, for: profile)) else {
                throw CocoaError(.fileWriteUnknown)
            }
            apiKey = trimmed
            validationState = .valid
            return true
        } catch {
            guard !Task.isCancelled, HarborProfiles.storedID() == profile else { return false }
            validationState = .invalid
            errorMessage = (error as? LocalizedError)?.errorDescription ?? HarborLocalization.text("TMDB validation failed.")
            return false
        }
    }

    func restoreForProfile() {
        apiKey = Keychain.string(for: HarborProfiles.scoped(Self.keychainAccount)) ?? ""
        validationState = apiKey.isEmpty ? .idle : .valid
        errorMessage = nil
    }

    func removeAPIKey() {
        Keychain.delete(account: HarborProfiles.scoped(Self.keychainAccount))
        apiKey = ""
        validationState = .idle
        errorMessage = nil
        TMDBCatalogStore.shared.reset()
    }
}
