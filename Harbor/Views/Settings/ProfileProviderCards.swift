import SwiftUI

@MainActor
struct ProfileProviderCards: View {
    @ObservedObject var model: ProfileExperienceModel
    var allowsDeletion: Bool

    var body: some View {
        ForEach(model.providers, id: \.id) { provider in
            ProfileProviderCard(model: model, provider: provider, allowsDeletion: allowsDeletion)
        }
    }
}

@MainActor
private struct ProfileProviderCard: View {
    @ObservedObject var model: ProfileExperienceModel
    let provider: ProviderDefinition
    let allowsDeletion: Bool
    @State private var expanded = false
    @State private var keyDraft = ""
    @State private var revealsKey = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                Text(provider.summary)
                capabilityLabels
                if provider.authentication == .apiKey { credentials }
                Button {
                    model.verify(provider.id)
                } label: {
                    Label(HarborLocalization.text("Test provider connection"), systemImage: "network")
                }
                .buttonStyle(.bordered)
                .disabled(model.statuses.values.contains(.checking))
                .accessibilityIdentifier("harbor.provider.verify.\(provider.id.rawValue)")
            }
            .padding(.top, 12)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Label(provider.name, systemImage: provider.authentication == .apiKey ? "film.stack" : "rectangle.stack")
                    .font(.headline)
                Text(model.configuration?.providers.enabled.contains(provider.id) == true
                     && model.configuration?.providers.disabled.contains(provider.id) == false
                     ? HarborLocalization.text("Enabled for this profile") : HarborLocalization.text("Disabled"))
                Text(model.status(for: provider.id).title)
            }
            .font(.subheadline)
            .foregroundStyle(.primary)
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("harbor.provider.card.\(provider.id.rawValue)")
        .onChange(of: model.edits[provider.id] == nil) { cleared in
            if cleared {
                keyDraft = ""
                revealsKey = false
            }
        }
        .onDisappear {
            keyDraft = ""
            revealsKey = false
        }
    }

    private var capabilityLabels: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(HarborLocalization.text("Provider capabilities")).font(.caption.weight(.semibold))
            Text(ProviderCapability.allCases.filter { provider.capabilities.contains($0) }
                .map(\.displayTitle).joined(separator: " · "))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var keyBinding: Binding<String> {
        Binding(get: { keyDraft }, set: { value in
            keyDraft = value
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            model.edit(trimmed.isEmpty ? nil : .new(trimmed), for: provider.id)
        })
    }

    private var credentials: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let page = provider.credentialsPage, let url = URL(string: page) {
                Link(destination: url) {
                    Label(HarborLocalization.text("Get a free key"), systemImage: "arrow.up.right.square")
                }
            }
            Group {
                if revealsKey {
                    TextField(HarborLocalization.text("New API key"), text: keyBinding)
                } else {
                    SecureField(HarborLocalization.text("New API key"), text: keyBinding)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textFieldStyle(.roundedBorder)
            .accessibilityIdentifier("harbor.provider.key.\(provider.id.rawValue)")
            ViewThatFits(in: .horizontal) {
                HStack { revealButton; pasteButton }
                VStack(alignment: .leading) { revealButton; pasteButton }
            }

            if let saved = model.saved[provider.id], !saved.isEmpty {
                Menu {
                    ForEach(saved) { entry in
                        Button(credentialTitle(entry)) {
                            revealsKey = false
                            keyDraft = ""
                            model.edit(.saved(entry.id), for: provider.id)
                        }
                    }
                } label: {
                    Label(HarborLocalization.text("Use saved credential"), systemImage: "key.horizontal")
                }
                .accessibilityIdentifier("harbor.provider.saved.\(provider.id.rawValue)")

                if allowsDeletion {
                    Menu {
                        ForEach(saved) { entry in
                            Button(credentialTitle(entry), role: .destructive) { model.proposeDeletion(entry) }
                        }
                    } label: {
                        Label(HarborLocalization.text("Delete saved credential"), systemImage: "trash")
                    }
                }

                if case .saved(let reference) = model.edits[provider.id],
                   let entry = saved.first(where: { $0.id == reference }) {
                    Text(HarborLocalization.text("Selected: %@", credentialTitle(entry))).font(.footnote)
                }
            }

            if model.configuration?.providers.credentialReferences[provider.id] != nil
                || (provider.id == .tmdb && model.status(for: provider.id) == .credentialSaved) {
                Button(HarborLocalization.text("Unlink this profile's credential"), role: .destructive) {
                    revealsKey = false
                    keyDraft = ""
                    model.edit(.detach, for: provider.id)
                }
            }
            if case .new = model.edits[provider.id], keyDraft.isEmpty {
                Text(HarborLocalization.text("New key in this setup draft.")).font(.footnote)
            }
            if case .detach = model.edits[provider.id] {
                Text(HarborLocalization.text("The credential will be unlinked when you save.")).font(.footnote)
            }
            if model.edits[provider.id] != nil {
                Button(HarborLocalization.text("Discard credential change")) { model.edit(nil, for: provider.id) }
                    .font(.footnote)
            }
        }
    }

    private var revealButton: some View {
        Button {
            revealsKey.toggle()
        } label: {
            Label(HarborLocalization.text(revealsKey ? "Hide key" : "Show key"),
                  systemImage: revealsKey ? "eye.slash" : "eye")
        }
        .buttonStyle(.bordered)
        .disabled(keyDraft.isEmpty)
    }

    private var pasteButton: some View {
        PasteButton(payloadType: String.self) { values in
            guard let value = values.first else { return }
            keyBinding.wrappedValue = value
        }
        .labelStyle(.titleAndIcon)
    }

    private func credentialTitle(_ entry: ProfileExperienceModel.SavedCredential) -> String {
        let names = entry.linkedProfiles.joined(separator: " · ")
        return names.isEmpty ? entry.title : HarborLocalization.text("%@ · %@", entry.title, names)
    }
}

private extension ProviderCapability {
    var displayTitle: String {
        let key: String
        switch self {
        case .metadata: key = "Title details"
        case .ratings: key = "Ratings"
        case .posters: key = "Posters"
        case .backdrops: key = "Backdrops"
        case .logos: key = "Logos"
        case .catalogs: key = "Catalogs"
        case .search: key = "Search"
        case .episodes: key = "Episodes"
        case .idMapping: key = "ID mapping"
        case .airingSchedule: key = "Airing schedule"
        case .skipSegments: key = "Skip segments"
        case .watchTracking: key = "Watch tracking"
        }
        return HarborLocalization.text(key)
    }
}