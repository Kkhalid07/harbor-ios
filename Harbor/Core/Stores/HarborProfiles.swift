import Combine
import Foundation

enum HarborContentKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case cinema, anime, reading, live, custom

    var id: Self { self }
    var title: String {
        switch self {
        case .cinema: return "Movies and series"
        case .anime: return "Anime"
        case .reading: return "Manga and books"
        case .live: return "Live channels"
        case .custom: return "Custom"
        }
    }
}

struct HarborProfile: Codable, Identifiable, Equatable {
    static let primaryID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
    var id: UUID
    var name: String
    var symbol: String
    var palette: Int
    var contentKind: HarborContentKind? = nil
    var customKinds: Set<HarborContentKind>? = nil
    var avatarLink: String? = nil

    static func avatarURL(from input: String) -> URL? {
        guard let parts = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil else { return nil }
        return parts.url
    }

    var enabledKinds: Set<HarborContentKind> {
        let kind = contentKind ?? .cinema
        return kind == .custom ? (customKinds ?? [.cinema]) : [kind]
    }

    var isPrimary: Bool { id == Self.primaryID }
}

@MainActor
final class HarborProfiles: ObservableObject {
    static let maximumProfiles = 6

    static let shared: HarborProfiles = {
        #if DEBUG
        let restoreTestProfile = ProcessInfo.processInfo.arguments.contains("-HarborUITestAnimeProfile")
        #else
        let restoreTestProfile = false
        #endif
        return HarborProfiles(storage: liveStorage, restoreSelection: restoreTestProfile)
    }()

    nonisolated private static var liveStorage: UserDefaults {
        #if DEBUG
        if let suite = ProcessInfo.processInfo.environment["HARBOR_UI_PROFILE_SUITE"],
           let isolated = UserDefaults(suiteName: suite) {
            return isolated
        }
        #endif
        return .standard
    }
    private static let recordsKey = "harbor.profiles.records"
    nonisolated static let selectionKey = "harbor.profiles.selected"
    private let storage: UserDefaults
    private let configurationStore: ProfileConfigurationStore
    @Published private(set) var profiles: [HarborProfile]
    @Published private var creationReservations: Set<UUID> = []

    var canCreateProfile: Bool {
        profiles.count + creationReservations.count < Self.maximumProfiles
    }
    private struct ActiveSelection {
        let id: UUID
        let region: String
        let language: ProfileConfiguration.ContentLanguage?
        var generation = UUID()
    }

    @Published private var activeSelection: ActiveSelection
    var activeID: UUID { activeSelection.id }
    var activeCatalogRegion: String { activeSelection.region }
    var activeContentLanguage: String {
        activeSelection.language?.tmdbLanguage ?? HarborLanguage.stored().tmdbLanguage
    }
    var activeProfileGeneration: UUID { activeSelection.generation }

    init(storage: UserDefaults = .standard, restoreSelection: Bool = true) {
        self.storage = storage
        let configurationStore = ProfileConfigurationStore(storage: storage)
        self.configurationStore = configurationStore
        let saved = storage.data(forKey: Self.recordsKey).flatMap {
            try? JSONDecoder().decode([HarborProfile].self, from: $0)
        } ?? []
        let primary = HarborProfile(id: HarborProfile.primaryID, name: "", symbol: "person.fill", palette: 0)
        var records = saved.contains(where: \.isPrimary) ? saved : [primary] + saved
        #if DEBUG
        records = Self.applyingUITestProfiles(to: records, storage: storage)
        #endif
        profiles = records
        let chosen = Self.storedID(in: storage)
        let resolved = restoreSelection && records.contains { $0.id == chosen } ? chosen : HarborProfile.primaryID
        let selected = records.first { $0.id == resolved } ?? primary
        let config = configurationStore.configuration(for: selected)
        activeSelection = ActiveSelection(id: resolved, region: config?.catalogRegion ?? configurationStore.catalogRegion(for: selected),
                                          language: config?.contentLanguage)
        if resolved != chosen { storage.removeObject(forKey: Self.selectionKey) }
    }

    #if DEBUG
    /// Seeds and then cleans up the deterministic anime profile used by the
    /// screenshot UI tests. Cleanup keeps later tests on the primary cinema
    /// profile instead of leaking test state between launches.
    private static func applyingUITestProfiles(
        to records: [HarborProfile], storage: UserDefaults
    ) -> [HarborProfile] {
        let fixtureID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
        var result = records
        if ProcessInfo.processInfo.arguments.contains("-HarborUITestAnimeProfile") {
            if !result.contains(where: { $0.id == fixtureID }) {
                result.append(HarborProfile(
                    id: fixtureID,
                    name: "Anime",
                    symbol: "sparkles",
                    palette: 2,
                    contentKind: .anime,
                    customKinds: nil,
                    avatarLink: nil
                ))
            }
            storage.set(fixtureID.uuidString, forKey: Self.selectionKey)
            if let data = try? JSONEncoder().encode(result) {
                storage.set(data, forKey: Self.recordsKey)
            }
        } else if result.contains(where: { $0.id == fixtureID }) {
            result.removeAll { $0.id == fixtureID }
            if Self.storedID(in: storage) == fixtureID {
                storage.removeObject(forKey: Self.selectionKey)
            }
            if let data = try? JSONEncoder().encode(result) {
                storage.set(data, forKey: Self.recordsKey)
            }
        }
        return result
    }
    #endif

    var active: HarborProfile {
        profiles.first { $0.id == activeID } ?? profiles[0]
    }

    nonisolated static func storedID() -> UUID {
        storedID(in: liveStorage)
    }

    nonisolated static func storedID(in storage: UserDefaults) -> UUID {
        storage.string(forKey: selectionKey).flatMap(UUID.init(uuidString:)) ?? HarborProfile.primaryID
    }

    /// Reserve a slot before an editor starts importing addons asynchronously.
    func reserveCreation(for id: UUID) -> Bool {
        guard canCreateProfile, !creationReservations.contains(id),
              !profiles.contains(where: { $0.id == id }) else { return false }
        creationReservations.insert(id)
        return true
    }

    func cancelCreation(for id: UUID) {
        creationReservations.remove(id)
    }

    nonisolated static func scoped(
        _ key: String, for id: UUID = HarborProfiles.storedID()
    ) -> String {
        id == HarborProfile.primaryID ? key : key + secondaryScopeSuffix(id)
    }

    @discardableResult
    func save(id: UUID? = nil, name: String, symbol: String, palette: Int,
              kind: HarborContentKind = .cinema, customKinds: Set<HarborContentKind> = [], avatarLink: String? = nil) -> HarborProfile? {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !name.isEmpty else { return nil }
        let profile = HarborProfile(id: id ?? UUID(), name: name, symbol: symbol, palette: palette,
                                    contentKind: kind, customKinds: customKinds,
                                    avatarLink: avatarLink.flatMap { HarborProfile.avatarURL(from: $0)?.absoluteString })
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            guard creationReservations.contains(profile.id) || canCreateProfile else { return nil }
            creationReservations.remove(profile.id)
            _ = configurationStore.configuration(for: profile)
            profiles.append(profile)
        }
        if profile.id == activeID { updateActivePreferences(for: profile) }
        persist()
        return profile
    }

    func configuration(for id: UUID) -> ProfileConfiguration? {
        guard let profile = profiles.first(where: { $0.id == id }) else { return nil }
        return configurationStore.configuration(for: profile)
    }

    @discardableResult
    func updateConfiguration(for id: UUID, _ change: (inout ProfileConfiguration) -> Void) -> Bool {
        guard let profile = profiles.first(where: { $0.id == id }),
              configurationStore.update(for: profile, change) else { return false }
        if id == activeID { updateActivePreferences(for: profile) }
        return true
    }

    func retainedConfiguration(for id: UUID) -> ProfileConfiguration? {
        guard profiles.contains(where: { $0.id == id }) else { return nil }
        return configurationStore.retainedConfiguration(for: id)
    }

    func updateRetainedConfiguration(for id: UUID, _ change: (inout ProfileConfiguration) -> Void) -> Bool {
        guard profiles.contains(where: { $0.id == id }) else { return false }
        return configurationStore.updateRetained(for: id, change)
    }

    func mayReferenceCredential(_ reference: ProviderCredentialReference) -> Bool {
        profiles.contains { configurationStore.mayReference(reference, profileID: $0.id) }
    }

    func setCatalogRegion(_ region: String, for id: UUID) {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        configurationStore.setCatalogRegion(region, for: profile)
        if id == activeID { updateActivePreferences(for: profile) }
    }

    func select(_ id: UUID) {
        guard activeID != id, let profile = profiles.first(where: { $0.id == id }) else { return }
        storage.set(id.uuidString, forKey: Self.selectionKey)
        let config = configurationStore.configuration(for: profile)
        activeSelection = ActiveSelection(id: id, region: config?.catalogRegion ?? configurationStore.catalogRegion(for: profile),
                                          language: config?.contentLanguage)
    }

    private func updateActivePreferences(for profile: HarborProfile) {
        let config = configurationStore.configuration(for: profile)
        let region = config?.catalogRegion ?? configurationStore.catalogRegion(for: profile)
        if activeCatalogRegion != region || activeSelection.language != config?.contentLanguage {
            activeSelection = ActiveSelection(id: profile.id, region: region, language: config?.contentLanguage,
                                              generation: activeSelection.generation)
        }
    }

    func canRemove(_ id: UUID) -> Bool {
        id != HarborProfile.primaryID && profiles.count > 1 && profiles.contains { $0.id == id }
    }

    @discardableResult
    func remove(_ id: UUID) -> Bool {
        guard canRemove(id), id != activeID else { return false }
        profiles.removeAll { $0.id == id }
        persist()
        storage.removeObject(forKey: ProfileConfigurationStore.storageKey(for: id))
        let suffix = Self.secondaryScopeSuffix(id)
        let keys = storage.dictionaryRepresentation().keys
        for key in keys where key.hasSuffix(suffix)
            || (key.hasPrefix("harbor.local-library.v1.") && key.hasSuffix(suffix + ".imported")) {
            storage.removeObject(forKey: key)
        }
        return true
    }

    nonisolated static func secondaryScopeSuffix(_ id: UUID) -> String {
        ".profile.\(id.uuidString)"
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(profiles) { storage.set(data, forKey: Self.recordsKey) }
    }
}
