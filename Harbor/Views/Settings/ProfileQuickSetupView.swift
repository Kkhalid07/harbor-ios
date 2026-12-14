import SwiftUI

@MainActor
struct ProfileQuickSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var profiles = HarborProfiles.shared
    @AppStorage("harbor.profileExperience.appearance") private var appearance: ProfileExperienceAppearance = .system
    @StateObject private var model: ProfileExperienceModel
    @State private var step: Step

    private enum Step: Equatable { case welcome, providers, region }

    init(profile: HarborProfile) {
        _model = StateObject(wrappedValue: ProfileExperienceModel(profile: profile))
        _step = State(initialValue: HarborProfiles.shared.configuration(for: profile.id)?.setupState == .incomplete
                      ? .providers : .welcome)
    }

    private var isAnime: Bool { model.profile.enabledKinds == [.anime] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    heading
                    switch step {
                    case .welcome:
                        welcome
                    case .providers:
                        ProfileProviderCards(model: model, allowsDeletion: false)
                        primary("Continue", id: "harbor.quickSetup.continue") { advance(to: .region) }
                            .disabled(model.statuses.values.contains(.checking))
                    case .region:
                        ProfileCatalogRegionPicker(region: Binding(
                            get: { model.region }, set: { model.setRegion($0, immediate: false) }
                        ))
                        primary("Finish setup", id: "harbor.quickSetup.finish") { finish() }
                            .disabled(!model.canSave)
                        if !model.canSave {
                            Text(HarborLocalization.text("Verify the new key or remove it before saving."))
                                .harborFont(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if step != .welcome {
                        Button(HarborLocalization.text("Set up later")) { deferSetup() }
                            .accessibilityIdentifier("harbor.quickSetup.later")
                    }
                    if model.storageError { ProfileStorageError() }
                }
                .padding(20)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(HarborLocalization.text("Quick setup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == .region {
                        Button(HarborLocalization.text("Back")) { advance(to: .providers) }
                    } else {
                        Button(HarborLocalization.text("Close")) { dismiss() }
                    }
                }
                ToolbarItem(placement: .primaryAction) { ProfileAppearanceMenu(appearance: $appearance) }
            }
        }
        .modifier(ProfileExperienceColorScheme(appearance: appearance))
        .onAppear { model.refreshSaved() }
        .onDisappear { model.cancelVerification() }
        .onChange(of: profiles.activeProfileGeneration) { _ in
            model.cancelVerification()
            dismiss()
        }
        .onChange(of: profiles.profiles) { _ in
            if !model.canContinue {
                model.cancelVerification()
                dismiss()
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: isAnime ? "sparkles.tv" : "film")
                .font(.largeTitle)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(HarborLocalization.text(isAnime ? "Set up your anime profile" : "Set up your movies and series profile"))
                .harborFont(.page)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(isAnime ? "harbor.quickSetup.anime" : "harbor.quickSetup.cinema")
            Text(HarborLocalization.text(isAnime
                                        ? "Choose the sources available for your anime catalog."
                                        : "Choose the sources available for films and series."))
                .foregroundStyle(.secondary)
            if step != .welcome {
                let current = step == .providers ? 1 : 2
                ProgressView(value: Double(current), total: 2) {
                    Text(HarborLocalization.text("Step %@ of %@", current, 2))
                }
            }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(HarborLocalization.text("You can start without an external key."))
                .harborFont(.secondary)
                .foregroundStyle(.secondary)
            primary("Recommended setup", id: "harbor.quickSetup.recommended") { finish() }
            Button(HarborLocalization.text("Custom setup")) {
                model.recordSetup(.incomplete)
                if !model.storageError { advance(to: model.providers.isEmpty ? .region : .providers) }
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("harbor.quickSetup.custom")
            Button(HarborLocalization.text("Set up later")) {
                deferSetup()
            }
            .accessibilityIdentifier("harbor.quickSetup.later")
        }
    }

    private func primary(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(HarborLocalization.text(title))
                .harborFont(.headline)
                .frame(maxWidth: .infinity, minHeight: Theme.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier(id)
    }

    private func advance(to next: Step) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { step = next }
    }

    private func deferSetup() {
        model.cancelVerification()
        model.recordSetup(.skipped)
        if !model.storageError { dismiss() }
    }

    private func finish() {
        if model.save(completeSetup: true) { dismiss() }
    }
}

enum ProfileExperienceAppearance: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: return "Match Harbor appearance"
        case .light: return "Light appearance"
        case .dark: return "Dark appearance"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct ProfileExperienceColorScheme: ViewModifier {
    let appearance: ProfileExperienceAppearance

    func body(content: Content) -> some View {
        if let scheme = appearance.scheme { content.environment(\.colorScheme, scheme) }
        else { content }
    }
}

struct ProfileAppearanceMenu: View {
    @Binding var appearance: ProfileExperienceAppearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Menu {
            Picker(HarborLocalization.text("Appearance"), selection: $appearance) {
                ForEach(ProfileExperienceAppearance.allCases, id: \.self) { option in
                    Text(HarborLocalization.text(option.title)).tag(option)
                }
            }
        } label: {
            if reduceTransparency {
                Image(systemName: "circle.lefthalf.filled").frame(width: 44, height: 44)
            } else {
                Image(systemName: "circle.lefthalf.filled").frame(width: 44, height: 44)
                    .harborControlSurface()
            }
        }
        .accessibilityLabel(HarborLocalization.text("Appearance"))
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