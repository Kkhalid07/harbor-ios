import SwiftUI

@MainActor
struct ProfileExperienceSettings: View {
    enum Section: Equatable { case providers, content }

    let section: Section
    @ObservedObject private var profiles = HarborProfiles.shared
    @StateObject private var model: ProfileExperienceModel

    init(profile: HarborProfile, section: Section) {
        self.section = section
        _model = StateObject(wrappedValue: ProfileExperienceModel(profile: profile))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(model.profile.displayTitle)
                    .harborFont(.title)
                    .accessibilityAddTraits(.isHeader)
                if section == .providers {
                    ProfileProviderCards(model: model)
                    if !model.edits.isEmpty {
                        Button(HarborLocalization.text("Save provider changes")) { model.save() }
                            .buttonStyle(.borderedProminent)
                            .disabled(!model.canSave)
                            .accessibilityIdentifier("harbor.provider.save")
                        if !model.canSave {
                            Text(HarborLocalization.text("Verify the new key or remove it before saving."))
                                .harborFont(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    contentSettings
                }
                if model.storageError { ProfileStorageError() }
            }
            .padding(20)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .onAppear { model.refreshSaved() }
        .onDisappear { model.cancelVerification() }
        .onChange(of: profiles.activeProfileGeneration) { _ in
            model.cancelVerification()
        }
        .confirmationDialog(HarborLocalization.text("Delete this saved credential?"),
                            isPresented: Binding(get: { model.deletion != nil },
                                                 set: { if !$0 { model.deletion = nil } }),
                            titleVisibility: .visible, presenting: model.deletion) { target in
            Button(HarborLocalization.text("Delete saved credential"), role: .destructive) { model.delete(target) }
        } message: { target in
            if target.credential.linkedProfiles.isEmpty {
                Text(HarborLocalization.text("No profile is using this credential."))
            } else {
                Text(HarborLocalization.text("This will unlink the credential from: %@",
                                             target.credential.linkedProfiles.joined(separator: " · ")))
            }
        }
    }

    private var contentSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(HarborLocalization.text("Content preferences")).harborFont(.headline)
            ProfileCatalogRegionPicker(region: Binding(
                get: { model.region }, set: { model.setRegion($0) }
            ))
            Picker(HarborLocalization.text("Content language"), selection: Binding<ProfileConfiguration.ContentLanguage?>(
                get: { model.configuration?.contentLanguage },
                set: { model.setContentLanguage($0) }
            )) {
                Text(HarborLocalization.text("Follow app language")).tag(ProfileConfiguration.ContentLanguage?.none)
                ForEach(ProfileConfiguration.ContentLanguage.allCases, id: \.self) { language in
                    Text(language.title).tag(Optional(language))
                }
            }
            .accessibilityIdentifier("harbor.settings.contentLanguage")
            .accessibilityValue(model.configuration?.contentLanguage?.rawValue.uppercased() ?? HarborLocalization.text("Follow app language"))
            let ratings = model.providers.filter { $0.capabilities.contains(.ratings) }.map(\.name)
            if !ratings.isEmpty {
                LabeledContent(HarborLocalization.text("Available rating sources")) {
                    Text(ratings.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

@MainActor
struct ProfileCatalogRegionPicker: View {
    @Binding var region: String

    var body: some View {
        Picker(HarborLocalization.text("Catalog Region"), selection: $region) {
            if !ProfileExperienceModel.regions.contains(region) { Text(region).tag(region) }
            ForEach(ProfileExperienceModel.regions, id: \.self) { Text($0).tag($0) }
        }
        .accessibilityIdentifier("harbor.settings.catalogRegion")
        .accessibilityValue(region)
    }
}

struct ProfileStorageError: View {
    var body: some View {
        Label(HarborLocalization.text("Could not save or read these profile settings."),
              systemImage: "exclamationmark.circle")
            .foregroundStyle(.red)
    }
}