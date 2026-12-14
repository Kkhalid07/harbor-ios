import Foundation

struct ProviderCredentialReference: Codable, Equatable, Hashable, Sendable {
    let provider: ProviderID
    let id: UUID
}

struct ProfileProviderPreferences: Codable, Equatable {
    struct Selection: Codable, Equatable {
        var primary: ProviderID?
        var fallback: ProviderID?
    }

    var enabled: Set<ProviderID>
    var disabled: Set<ProviderID> = []
    var priority: [ProviderID] = []
    var selections: [ProviderCapability: Selection] = [:]
    var ratingSources: [ProviderID] = []
    var credentialReferences: [ProviderID: ProviderCredentialReference] = [:]
    // Suppress fallback to a legacy secret once a profile explicitly replaces or removes it.
    var legacyCredentialHandled: Set<ProviderID> = []

    static func defaults(for kind: HarborContentKind) -> Self {
        let providers = ProviderRegistry.available(for: kind)
        return Self(enabled: Set(providers.map(\.id)))
    }

    func candidates(
        for capability: ProviderCapability, kind: HarborContentKind, ready: (ProviderID) -> Bool
    ) -> [ProviderID] {
        var seen = Set<ProviderID>()
        let selectable = ProviderRegistry.available(for: kind)
            .filter { provider in
                provider.capabilities.contains(capability) && enabled.contains(provider.id)
                    && !disabled.contains(provider.id) && ready(provider.id)
            }
        let supported = Set(selectable.map(\.id))
        let implicitOrder = selectable.sorted { $0.defaultPriority < $1.defaultPriority }.map(\.id)
        let explicit = [selections[capability]?.primary, selections[capability]?.fallback].compactMap { $0 }
        let ratings = capability == .ratings ? ratingSources : []
        return (explicit + ratings + priority + implicitOrder)
            .filter { supported.contains($0) && seen.insert($0).inserted }
    }
}