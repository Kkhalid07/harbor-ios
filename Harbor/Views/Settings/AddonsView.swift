import SwiftUI

struct AddonsView: View {
    @Environment(\.harborTabActive) private var active
    @ObservedObject private var manager = AddonManager.shared
    @State private var newAddonURL = ""

    var body: some View {
        List {
            HarborPageHeader(
                title: HarborLocalization.text("Addons"),
                eyebrow: HarborLocalization.text("Extend Harbor"),
                subtitle: HarborLocalization.text("Profile addons")
            )
            .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if let status = manager.statusMessage {
                Label(status, systemImage: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .font(.subheadline)
                    .listRowBackground(Theme.surface)
            }
            if let error = manager.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                    .font(.subheadline)
                    .listRowBackground(Theme.surface)
            }

            Section(HarborLocalization.text("Installed (%@)", manager.cloudAddons.count)) {
                if manager.isLoading && manager.cloudAddons.isEmpty {
                    HStack { Spacer(); ProgressView().tint(Theme.accent); Spacer() }
                } else if manager.cloudAddons.isEmpty {
                    Text(HarborLocalization.text("No addons in your Stremio collection yet."))
                        .foregroundColor(Theme.textSecondary)
                        .font(.subheadline)
                } else {
                    ForEach(manager.cloudAddons) { addon in
                        addonRow(addon)
                            .swipeActions(edge: .leading) {
                                let disabled = manager.disabledIDs.contains(addon.id)
                                Button {
                                    manager.setEnabled(disabled, for: addon)
                                } label: {
                                    Image(systemName: disabled ? "checkmark.circle" : "pause.circle")
                                }
                                .accessibilityLabel(HarborLocalization.text(disabled ? "Enable addon" : "Disable addon"))
                            }
                    }
                    .onMove { offsets, destination in
                        var reordered = manager.cloudAddons
                        reordered.move(fromOffsets: offsets, toOffset: destination)
                        manager.setOrder(reordered)
                    }
                }
            }
            .listRowBackground(Theme.surface)

            Section(HarborLocalization.text("Add by URL")) {
                TextField("https://example.com/manifest.json", text: $newAddonURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote)

                Button {
                    installURL()
                } label: {
                    Label(HarborLocalization.text("Install Addon"), systemImage: "square.and.arrow.down.fill")
                        .frame(maxWidth: .infinity)
                }
                .disabled(newAddonURL.isEmpty || manager.isLoading)
            }
            .listRowBackground(Theme.surface)

            Section {
                Text(HarborLocalization.text("Changes to addons affect this profile only."))
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary)
            }
            .listRowBackground(Theme.surface)
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
        .background(Theme.background)
        .tint(Theme.accent)
        .toolbar { EditButton() }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .harborNavigationChrome()
        .task(id: active) { if active { await reload() } }
        .refreshable { await reload() }
        .onAppear {
            AnalyticsService.shared.setCurrentScreen(.addons, screenClass: "AddonsView")
        }
    }

    private func reload() async {
        guard let authKey = AuthStore.shared.authKey else { return }
        await manager.reload(authKey: authKey)
    }

    private func installURL() {
        guard let authKey = AuthStore.shared.authKey else { return }
        Task {
            let installed = await manager.installFromURL(authKey: authKey, rawURL: newAddonURL)
            if installed {
                newAddonURL = ""
            }
        }
    }

    private func addonRow(_ addon: Addon) -> some View {
        HStack(spacing: 12) {
            HarborArtwork(url: URL(string: addon.manifest.logo ?? ""), pointLimit: 64) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    ZStack {
                        Theme.surfaceRaised
                        Image(systemName: "puzzlepiece.extension")
                            .foregroundColor(Theme.textSecondary)
                    }
                }
            }
            .frame(width: 34, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(addon.displayName)
                    .font(.body.weight(.medium))
                HStack(spacing: 6) {
                    if let version = addon.manifest.version {
                        Text("v\(version)")
                    }
                    Text(addonTypes(addon.manifest.types ?? []))
                }
                .font(.caption2)
                .foregroundColor(Theme.textSecondary)
            }

            Spacer()

            if manager.isRemovable(addon) {
                Button {
                    guard let authKey = AuthStore.shared.authKey else { return }
                    Task { await manager.remove(authKey: authKey, addon: addon) }
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(.red.opacity(0.85))
                }
                .buttonStyle(.borderless)
                .frame(minWidth: Theme.touchTarget, minHeight: Theme.touchTarget)
                .accessibilityLabel(HarborLocalization.text("Remove Addon"))
            } else {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundColor(Theme.textSecondary.opacity(0.5))
            }
        }
        .padding(.vertical, 2)
    }

    private func addonTypes(_ types: [String]) -> String {
        let visible = types.prefix(3)
        if HarborLanguage.stored().resolved() == .arabic {
            return visible.map { HarborLocalization.text($0.capitalized) }.joined(separator: "، ")
        }
        return visible.joined(separator: ", ")
    }
}
