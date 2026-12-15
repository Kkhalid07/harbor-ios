import Foundation
import SwiftUI

struct TMDBKeyPrompt: View {
    var compact = false

    var body: some View {
        if compact {
            NavigationLink {
                TMDBSetupView()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "key.fill")
                        .font(.subheadline.weight(.semibold))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(HarborLocalization.text("Connect TMDB"))
                            .font(.subheadline.weight(.semibold))
                        Text(HarborLocalization.text("Unlock weekly trends and curated discovery"))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: Theme.touchTarget)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textPrimary)
        } else {
            fullPrompt
        }
    }

    private var fullPrompt: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "key.fill")
                .font(.title2)
                .foregroundColor(Theme.accent)
            Text(HarborLocalization.text("Unlock richer discovery"))
                .harborFont(.section)
            Text(HarborLocalization.text("Add a free TMDB API key for weekly trends, top-rated collections, genres and streaming-service charts. The key stays in the device Keychain and is never sent to analytics."))
                .font(.subheadline)
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink {
                TMDBSetupView()
            } label: {
                Label(HarborLocalization.text("Connect TMDB"), systemImage: "arrow.forward")
            }
            .buttonStyle(HarborPrimaryButtonStyle())
        }
        .padding(20)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border, lineWidth: 1))
    }
}

struct TMDBSetupView: View {
    @ObservedObject private var settings = TMDBSettingsStore.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.harborCatalogRegion) private var region
    @State private var draft = ""
    @State private var revealsKey = false
    @State private var verificationTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HarborPageHeader(
                    title: HarborLocalization.text("Connect TMDB"),
                    eyebrow: HarborLocalization.text("Metadata"),
                    subtitle: HarborLocalization.text("Unlock weekly trends and curated discovery")
                )

                privacyNotice
                apiKeyField
                actionButtons

                if settings.hasAPIKey {
                    Button(HarborLocalization.text("Remove saved TMDB key"), role: .destructive) {
                        settings.removeAPIKey()
                        draft = ""
                    }
                    .font(.subheadline)
                }
            }
            .frame(maxWidth: 660, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
        .navigationTitle("TMDB")
        .harborNavigationChrome()
        .onAppear { draft = settings.apiKey }
        .onDisappear { verificationTask?.cancel() }
    }

    private var privacyNotice: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(HarborLocalization.text("Your key stays on this device"), systemImage: "lock.shield.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.accent)
            Text(HarborLocalization.text("Harbor stores the key in Keychain. It is used only for requests to api.themoviedb.org and is never included in analytics or crash reports."))
                .font(.subheadline)
                .foregroundColor(Theme.textSecondary)
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private var apiKeyField: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(HarborLocalization.text("TMDB v3 API key"))
                .font(.caption.weight(.bold))
                .foregroundColor(Theme.textSecondary)
            HStack {
                if revealsKey {
                    TextField(HarborLocalization.text("Paste API key"), text: $draft)
                } else {
                    SecureField(HarborLocalization.text("Paste API key"), text: $draft)
                }
                Button {
                    revealsKey.toggle()
                } label: {
                    Image(systemName: revealsKey ? "eye.slash" : "eye")
                }
                .accessibilityLabel(HarborLocalization.text(revealsKey ? "Hide API key" : "Show API key"))
            }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(Theme.border, lineWidth: 1))
            if let error = settings.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button {
                guard let url = URL(string: "https://www.themoviedb.org/settings/api") else { return }
                openURL(url)
            } label: {
                Label(HarborLocalization.text("Get a free key"), systemImage: "arrow.up.right.square")
            }
            .buttonStyle(HarborSecondaryButtonStyle())

            Button {
                verificationTask = Task { await verifyAndSave() }
            } label: {
                if settings.connectionState == .checking {
                    ProgressView().tint(Theme.onAccent)
                } else {
                    Label(HarborLocalization.text("Verify & Save"), systemImage: "checkmark")
                }
            }
            .buttonStyle(HarborPrimaryButtonStyle())
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || settings.connectionState == .checking)
        }
    }

    private func verifyAndSave() async {
        guard await settings.verifyAndSave(draft), !Task.isCancelled else { return }
        await TMDBCatalogStore.shared.loadDiscovery(
            apiKey: settings.apiKey,
            region: region,
            force: true
        )
        if !Task.isCancelled { dismiss() }
    }
}
