import Foundation

/// Each provider uses one device-only Keychain item. Profile configurations hold UUID references.
@MainActor
struct ProviderCredentialVault {
    struct Storage {
        let read: @MainActor (String) throws -> Data?
        let write: @MainActor (String, Data) -> Bool
        let remove: @MainActor (String) -> Bool

        static let keychain = Self(
            read: { try Keychain.readData(for: $0) },
            write: { Keychain.set($1, for: $0, deviceOnly: true) },
            remove: { Keychain.remove(account: $0) }
        )
    }

    enum Failure: Error {
        case storageUnavailable, missingCredential, unsupportedProfileOrProvider, invalidCredential, stillReferenced
    }

    private let storage: Storage

    init(storage: Storage = .keychain) {
        self.storage = storage
    }

    func references(for provider: ProviderID) throws -> [ProviderCredentialReference] {
        try entries(for: provider).keys.sorted { $0.uuidString < $1.uuidString }
            .map { ProviderCredentialReference(provider: provider, id: $0) }
    }

    func save(_ secret: String, provider: ProviderID) throws -> ProviderCredentialReference {
        try register(secret, provider: provider).reference
    }

    func register(_ secret: String, provider: ProviderID) throws -> (reference: ProviderCredentialReference, created: Bool) {
        guard !secret.isEmpty else { throw Failure.invalidCredential }
        var values = try entries(for: provider)
        if let existing = values.first(where: { $0.value == secret }) {
            return (ProviderCredentialReference(provider: provider, id: existing.key), false)
        }
        let reference = ProviderCredentialReference(provider: provider, id: UUID())
        values[reference.id] = secret
        try write(values, for: provider)
        return (reference, true)
    }

    func credential(for reference: ProviderCredentialReference) throws -> String {
        guard let secret = try entries(for: reference.provider)[reference.id] else { throw Failure.missingCredential }
        return secret
    }

    func remove(_ reference: ProviderCredentialReference) throws {
        var values = try entries(for: reference.provider)
        guard values.removeValue(forKey: reference.id) != nil else { return }
        if values.isEmpty {
            guard storage.remove(Self.account(for: reference.provider)) else { throw Failure.storageUnavailable }
        } else {
            guard let data = try? JSONEncoder().encode(values),
                  storage.write(Self.account(for: reference.provider), data) else { throw Failure.storageUnavailable }
        }
    }

    private static func account(for provider: ProviderID) -> String {
        "harbor.provider-credentials.v1.\(provider.rawValue)"
    }

    private func entries(for provider: ProviderID) throws -> [UUID: String] {
        do {
            guard let data = try storage.read(Self.account(for: provider)) else { return [:] }
            return try JSONDecoder().decode([UUID: String].self, from: data)
        } catch {
            throw Failure.storageUnavailable
        }
    }

    private func write(_ values: [UUID: String], for provider: ProviderID) throws {
        let account = Self.account(for: provider)
        guard let data = try? JSONEncoder().encode(values),
              storage.write(account, data),
              (try? storage.read(account)) == data else { throw Failure.storageUnavailable }
    }
}