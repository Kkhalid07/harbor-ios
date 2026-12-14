import Foundation

enum ProviderConnectionState: Equatable, Sendable {
    case unavailable, notConfigured, credentialSaved, checking, connected, cancelled
    case failed(ProviderConnectionFailure)

    var title: String {
        switch self {
        case .unavailable: return HarborLocalization.text("Provider not available")
        case .notConfigured, .cancelled: return HarborLocalization.text("Not connected")
        case .credentialSaved: return HarborLocalization.text("Key saved. Verification required.")
        case .checking: return HarborLocalization.text("Checking connection")
        case .connected: return HarborLocalization.text("Connected")
        case .failed(let failure): return failure.message
        }
    }
}

enum ProviderConnectionFailure: Error, Equatable, Sendable {
    case invalidCredential, expiredCredential, invalidOrExpiredCredential, accessDenied
    case rateLimited, network, serviceUnavailable, invalidResponse, storageUnavailable

    var message: String {
        switch self {
        case .invalidCredential: return HarborLocalization.text("The provider rejected this key.")
        case .expiredCredential: return HarborLocalization.text("The provider credential has expired.")
        case .invalidOrExpiredCredential: return HarborLocalization.text("The provider credential is invalid or expired.")
        case .accessDenied: return HarborLocalization.text("The provider denied access.")
        case .rateLimited: return HarborLocalization.text("The provider request limit was reached.")
        case .network: return HarborLocalization.text("Could not reach the provider. Check your connection.")
        case .serviceUnavailable: return HarborLocalization.text("The provider is temporarily unavailable.")
        case .invalidResponse: return HarborLocalization.text("The provider returned an unexpected response.")
        case .storageUnavailable: return HarborLocalization.text("Could not access the saved credential.")
        }
    }

    static func http(_ status: Int, vendorCode: Int? = nil) -> Self {
        switch status {
        case 401:
            if vendorCode == 33 { return .invalidOrExpiredCredential }
            if let vendorCode, ![7, 35].contains(vendorCode) { return .accessDenied }
            return .invalidCredential
        case 403: return .accessDenied
        case 429: return .rateLimited
        case 500...599: return .serviceUnavailable
        default: return .invalidResponse
        }
    }
}

/// Explicit probes only. This store does not start work on initialization or a profile switch.
@MainActor
struct ProviderConnectionTester {
    private let tmdb: TMDBKeyValidating
    private let cinemeta: @MainActor () async throws -> Void

    init(
        tmdb: TMDBKeyValidating = TMDBClient.shared,
        cinemeta: @escaping @MainActor () async throws -> Void = {
            let manifest = try await AddonClient.shared.manifest(transportUrl: AddonClient.cinemetaBase)
            guard manifest.id == Cinemeta.manifest.id, manifest.advertises(resource: "meta") else {
                throw ProviderConnectionFailure.invalidResponse
            }
        }
    ) {
        self.tmdb = tmdb
        self.cinemeta = cinemeta
    }

    func check(_ provider: ProviderID, credential: String? = nil) async -> ProviderConnectionState {
        if Task.isCancelled { return .cancelled }
        do {
            switch provider {
            case .tmdb:
                guard let credential, !credential.isEmpty else { return .notConfigured }
                try await tmdb.validate(apiKey: credential)
            case .cinemeta:
                try await cinemeta()
            default:
                return .unavailable
            }
            return Task.isCancelled ? .cancelled : .connected
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                return .cancelled
            }
            if let failure = error as? ProviderConnectionFailure { return .failed(failure) }
            if let failure = error as? TMDBClientError {
                switch failure {
                case .invalidKey: return .failed(.invalidCredential)
                case .connection(let failure): return .failed(failure)
                case .http(let status): return .failed(.http(status))
                default: return .failed(.invalidResponse)
                }
            }
            if let failure = error as? StremioAPIError, case .http(let status) = failure {
                return .failed(.http(status))
            }
            return .failed(error is URLError ? .network : .invalidResponse)
        }
    }
}