import SwiftUI

@MainActor
struct ProfileExperienceSettings: View {
    @ObservedObject private var profiles = HarborProfiles.shared
    @AppStorage("harbor.profileExperience.appearance") private var appearance: ProfileExperienceAppearance = .system
    @StateObject private var model: ProfileExperienceModel
    @State private var wizardPresented = false

    init(profile: HarborProfile) {
        _model = StateObject(wrappedValue: ProfileExperienceModel(profile: profile))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(model.profile.displayTitle)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                ProfileProviderCards(model: model, allowsDeletion: true)
                if !model.edits.isEmpty {
                    Button(HarborLocalization.text("Save provider changes")) { model.save(completeSetup: false) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canSave)
                        .accessibilityIdentifier("harbor.provider.save")
                    if !model.canSave {
                        Text(HarborLocalization.text("Verify the new key or remove it before saving."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if model.storageError { ProfileStorageError() }
                contentSettings
                setupSettings
            }
            .padding(20)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .modifier(ProfileExperienceColorScheme(appearance: appearance))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { ProfileAppearanceMenu(appearance: $appearance) }
        }
        .onAppear { model.refreshSaved() }
        .onDisappear { model.cancelVerification() }
        .onChange(of: profiles.activeProfileGeneration) { _ in
            model.cancelVerification()
            wizardPresented = false
        }
        .sheet(isPresented: $wizardPresented, onDismiss: { model.refreshSaved() }) {
            ProfileQuickSetupView(profile: model.profile)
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
            Text(HarborLocalization.text("Content preferences")).font(.headline)
            ProfileCatalogRegionPicker(region: Binding(
                get: { model.region }, set: { model.setRegion($0, immediate: true) }
            ))
            HarborLanguagePicker()
            Text(HarborLocalization.text("Content language follows the app language where supported."))
                .font(.footnote).foregroundStyle(.secondary)
            let ratings = model.providers.filter { $0.capabilities.contains(.ratings) }.map(\.name)
            if !ratings.isEmpty {
                LabeledContent(HarborLocalization.text("Available rating sources")) {
                    Text(ratings.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
            }
            if profiles.activeID == model.profile.id {
                NavigationLink {
                    AddonsView()
                        .navigationTitle(HarborLocalization.text("Addons"))
                } label: {
                    Label(HarborLocalization.text("Manage profile addons"), systemImage: "puzzlepiece.extension")
                }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var setupSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let state = model.configuration?.setupState {
                Text(HarborLocalization.text(stateTitle(state))).font(.footnote).foregroundStyle(.secondary)
            }
            Button {
                model.cancelVerification()
                wizardPresented = true
            } label: {
                Label(HarborLocalization.text(model.configuration?.setupState == .incomplete ? "Resume setup" : "Open quick setup"),
                      systemImage: "wand.and.stars")
            }
            .buttonStyle(.bordered)
            .disabled(!model.edits.isEmpty)
            .accessibilityIdentifier("harbor.profileExperience.openSetup")
        }
    }

    private func stateTitle(_ state: ProfileConfiguration.SetupState) -> String {
        switch state {
        case .existingProfile, .pending: return "Profile setup is pending"
        case .incomplete: return "Profile setup is incomplete"
        case .skipped: return "Profile setup was deferred"
        case .completed: return "Profile setup is complete"
        }
    }
}