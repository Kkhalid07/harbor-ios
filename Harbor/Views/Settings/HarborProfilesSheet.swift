import Foundation
import SwiftUI
import UIKit

struct HarborProfileButton: View {
    @ObservedObject private var profiles = HarborProfiles.shared
    @Environment(\.harborOpenProfilePicker) private var openPicker
    @Environment(\.harborHiddenAvatar) private var hiddenAvatar
    @State private var presented = false
    @State private var selectedProfile: UUID?

    var body: some View {
        let profile = profiles.active
        Button {
            if let openPicker { openPicker() }
            else { presented = true }
        } label: {
            HarborAvatarFace(profile: profile)
                .frame(width: 44, height: 44)
                .harborMotionAnchor(.homeAvatar(profile.id))
                .opacity(hiddenAvatar == profile.id ? 0 : 1)
        }
        .buttonStyle(HarborMotionButtonStyle())
        .accessibilityLabel(HarborLocalization.text("Profiles"))
        .accessibilityIdentifier("harbor.profiles.open")
        .sheet(isPresented: $presented, onDismiss: {
            guard let id = selectedProfile else { return }
            selectedProfile = nil
            AuthStore.shared.switchProfile(to: id)
        }) {
            HarborProfilesSheet(onSheetSelection: { selectedProfile = $0 })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }
}

extension HarborProfile {
    var displayTitle: String {
        name.isEmpty ? HarborLocalization.text("Default profile") : name
    }

    static let icons = ["person.fill", "person.2.fill", "star.fill", "moon.stars.fill", "film.fill", "sparkles"]
    static let colors = [
        Color(harborHex: "334B6B"), Color(harborHex: "614D72"), Color(harborHex: "355C50"),
        Color(harborHex: "765044"), Color(harborHex: "454B58")
    ]

    var tileColor: Color {
        Self.colors.indices.contains(palette) ? Self.colors[palette] : Self.colors[0]
    }
}

private extension HarborContentKind {
    var profileIcon: String {
        switch self {
        case .cinema: return "film"
        case .anime: return "sparkles"
        case .reading: return "book"
        case .live: return "dot.radiowaves.left.and.right"
        case .custom: return "square.grid.2x2"
        }
    }
}

private struct HarborOpenProfilePickerKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct HarborHiddenAvatarKey: EnvironmentKey {
    static let defaultValue: UUID? = nil
}

extension EnvironmentValues {
    var harborOpenProfilePicker: (() -> Void)? {
        get { self[HarborOpenProfilePickerKey.self] }
        set { self[HarborOpenProfilePickerKey.self] = newValue }
    }
    var harborHiddenAvatar: UUID? {
        get { self[HarborHiddenAvatarKey.self] }
        set { self[HarborHiddenAvatarKey.self] = newValue }
    }
}

struct HarborAvatarFace: View {
    let profile: HarborProfile

    var body: some View {
        let kind = profile.contentKind ?? .cinema
        ProfileAvatar(link: profile.avatarLink, symbol: profile.symbol == "person.fill" ? kind.profileIcon : profile.symbol)
            .background(profile.tileColor, in: Circle())
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.19), lineWidth: 1) }
    }
}

struct HarborProfilesSheet: View {
    var managesProfiles = false
    var onRootSelection: ((UUID) -> Void)? = nil
    var onRootClose: (() -> Void)? = nil
    var onSheetSelection: ((UUID) -> Void)? = nil
    @ObservedObject private var profiles = HarborProfiles.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pendingSelection: UUID?
    @Environment(\.harborHiddenAvatar) private var hiddenAvatar
    @Environment(\.harborAppearance) private var appearance
    @State private var limitReached = false
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .body) private var avatarSize = 96.0
    private var diameter: CGFloat { min(CGFloat(avatarSize), 112) }
    private var columns: [GridItem] {
        if textSize.isAccessibilitySize { return [GridItem(.flexible())] }
        return [GridItem(.adaptive(minimum: 104, maximum: 164), spacing: 16, alignment: .top)]
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false
    @State private var editor: Editor?
    @State private var createdProfile: UUID?
    @State private var deleting: HarborProfile?
    @State private var cleanupFailed = false

    private struct Editor: Identifiable {
        let id = UUID()
        let profile: HarborProfile?
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            HarborWordmark()
                                .frame(maxWidth: .infinity)

                            Spacer(minLength: onRootSelection == nil ? 0 : 16)
                            Text(HarborLocalization.text(managesProfiles ? "Manage profiles" : "Who is watching?"))
                                .harborFont(.page)
                                .frame(maxWidth: .infinity)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("harbor.profiles.title")

                            LazyVGrid(columns: columns, alignment: .center, spacing: 24) {
                                ForEach(profiles.profiles) { profile in
                                    let index = profiles.profiles.firstIndex(where: { $0.id == profile.id }) ?? 0
                                    Button {
                                        if managesProfiles {
                                            edit(profile)
                                        } else {
                                            select(profile)
                                        }
                                    } label: {
                                        tile(profile)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(profile.displayTitle)
                                    .accessibilityValue(HarborLocalization.text((profile.contentKind ?? .cinema).title))
                                    .accessibilityIdentifier("harbor.profiles.tile.\(profile.id.uuidString)")
                                    .accessibilityAddTraits(profile.id == profiles.activeID ? .isSelected : [])
                                    .contextMenu {
                                        Button { edit(profile) } label: {
                                            Label(HarborLocalization.text("Edit profile"), systemImage: "pencil")
                                        }
                                        Button(role: .destructive) { confirmDeletion(profile) } label: {
                                            Label(HarborLocalization.text("Delete profile"), systemImage: "trash")
                                        }
                                        .disabled(!profiles.canRemove(profile.id))
                                    }
                                    .accessibilityActions {
                                        Button(HarborLocalization.text("Edit profile")) { edit(profile) }
                                        if profiles.canRemove(profile.id) {
                                            Button(HarborLocalization.text("Delete profile")) { confirmDeletion(profile) }
                                        }
                                    }
                                    .id(profile.id)
                                    .opacity(entered ? 1 : 0.01)
                                    .offset(y: entered ? 0 : 12)
                                    .animation(appearance.animation(.tab, enabled: !reduceMotion)?.delay(Double(index) * 0.04), value: entered)
                                }
                                if profiles.canCreateProfile {
                                    Button {
                                        guard editor == nil, deleting == nil, pendingSelection == nil else { return }
                                        if profiles.canCreateProfile { editor = Editor(profile: nil) }
                                        else { limitReached = true }
                                    } label: {
                                        VStack(spacing: 8) {
                                            Image(systemName: "plus")
                                                .font(.title2.weight(.semibold))
                                                .frame(width: diameter, height: diameter)
                                                .background(Theme.surface, in: Circle())
                                                .overlay { Circle().strokeBorder(Theme.textSecondary, style: StrokeStyle(lineWidth: 1, dash: [4, 5])) }
                                            Text(HarborLocalization.text("Add profile")).harborFont(.control)
                                                .multilineTextAlignment(.center)
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("harbor.profiles.add")

                                }
                            }
                            .disabled(pendingSelection != nil)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Theme.contentPadding)
                        .padding(.top, 24)
                        .padding(.bottom, 28)
                        .frame(maxWidth: UIDevice.current.userInterfaceIdiom == .pad ? 620 : 430)
                        .frame(minHeight: onRootSelection == nil ? 0 : geometry.size.height)
                        .frame(maxWidth: .infinity)
                        .onAppear {
                            if onRootClose != nil { scroll.scrollTo(profiles.activeID, anchor: .center) }
                            entered = true
                        }
                    }
                    .scrollDisabled(pendingSelection != nil)
                    .scrollIndicators(.hidden)
                    .background(Color.black)
                    .foregroundStyle(.white)
                }
            }
            .navigationTitle(HarborLocalization.text("Profiles"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(onRootSelection == nil || onRootClose != nil ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if onRootSelection == nil || onRootClose != nil {
                        Button(HarborLocalization.text("Close")) {
                            if let onRootClose { onRootClose() } else { dismiss() }
                        }
                    }
                }
            }
            .sheet(item: $editor, onDismiss: {
                guard let id = createdProfile else { return }
                createdProfile = nil
                if let onRootSelection {
                    onRootSelection(id)
                } else {
                    onSheetSelection?(id)
                    dismiss()
                }
            }) { item in
                HarborProfileEditor(profile: item.profile) { saved in
                    if item.profile == nil { createdProfile = saved.id }
                }
            }
            .alert(HarborLocalization.text("Profile limit reached"), isPresented: $limitReached) {
                Button(HarborLocalization.text("OK"), role: .cancel) {}
            } message: {
                Text(HarborLocalization.text("You can have up to %@ profiles. Remove a profile before adding another.", HarborProfiles.maximumProfiles))
            }
            .confirmationDialog(HarborLocalization.text("Delete %@?", deleting?.displayTitle ?? ""), isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), titleVisibility: .visible, presenting: deleting) { profile in
                Button(HarborLocalization.text("Delete profile"), role: .destructive) {
                    guard profiles.canRemove(profile.id) else { return }
                    cleanupFailed = !AuthStore.shared.deleteProfile(profile.id)
                }
            } message: { _ in
                Text(HarborLocalization.text("This removes the profile from this device. Its Stremio account and cloud library are kept."))
            }
            .alert(HarborLocalization.text("Some local profile data could not be cleared. Your other profiles and Stremio account are unchanged."),
                   isPresented: $cleanupFailed) {
                Button(HarborLocalization.text("OK"), role: .cancel) {}
            }
        }
    }

    private func edit(_ profile: HarborProfile) {
        guard editor == nil, deleting == nil, pendingSelection == nil else { return }
        editor = Editor(profile: profile)
    }

    private func confirmDeletion(_ profile: HarborProfile) {
        guard editor == nil, deleting == nil, pendingSelection == nil,
              profiles.canRemove(profile.id) else { return }
        deleting = profile
    }

    private func select(_ profile: HarborProfile) {
        guard pendingSelection == nil, editor == nil, deleting == nil else { return }
        if let onRootSelection {
            onRootSelection(profile.id)
        } else {
            pendingSelection = profile.id
            appearance.feedback()
            onSheetSelection?(profile.id)
            dismiss()
        }
    }

    private func tile(_ profile: HarborProfile) -> some View {
        let selected = profile.id == profiles.activeID
        let kind = profile.contentKind ?? .cinema
        return VStack(spacing: 7) {
            HarborAvatarFace(profile: profile)
                .frame(width: diameter, height: diameter)
                .overlay { Circle().strokeBorder(selected ? Color.white : Theme.border, lineWidth: selected ? 2 : 1) }
                .overlay(alignment: .bottomTrailing) {
                    if managesProfiles || selected {
                        Image(systemName: managesProfiles ? "pencil" : "checkmark")
                            .font(.caption.weight(.bold))
                            .frame(width: 28, height: 28)
                            .background(selected ? Theme.accent : Theme.surfaceRaised, in: Circle())
                            .foregroundStyle(selected ? .black : .white)
                    }
                }
                .harborMotionAnchor(.pickerAvatar(profile.id))
                .opacity(hiddenAvatar == profile.id ? 0 : 1)
                .accessibilityHidden(true)
            Text(profile.displayTitle)
                .harborFont(.headline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(HarborLocalization.text(kind.title))
                .harborFont(.caption)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

}

struct HarborProfileEditor: View {
    @ObservedObject private var profiles = HarborProfiles.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    let profile: HarborProfile?
    @State private var name: String
    @State private var symbol: String
    @State private var palette: Int
    @State private var avatarLink: String
    @State private var kind: HarborContentKind
    @State private var customKinds: Set<HarborContentKind>
    @State private var sourceProfile: UUID?
    @State private var addonIDs: Set<String> = []
    @State private var importMain = false
    @State private var saving = false
    @State private var importFailed = false
    @State private var limitReached = false
    @State private var saveTask: Task<Void, Never>?
    @State private var newProfileID = UUID()

    private let onSave: (HarborProfile) -> Void

    init(profile: HarborProfile?, onSave: @escaping (HarborProfile) -> Void) {
        self.onSave = onSave
        self.profile = profile
        _name = State(initialValue: profile?.name ?? "")
        _symbol = State(initialValue: profile?.symbol ?? HarborProfile.icons[0])
        _palette = State(initialValue: profile?.palette ?? 0)
        _avatarLink = State(initialValue: profile?.avatarLink ?? "")
        _kind = State(initialValue: profile?.contentKind ?? .cinema)
        _customKinds = State(initialValue: profile?.customKinds ?? [.cinema])
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(HarborLocalization.text("Profile name"), text: $name)
                    .focused($nameFocused)
                    .accessibilityIdentifier("harbor.profiles.name")
                    .submitLabel(.done)
                    .onSubmit { nameFocused = false }
                if profile == nil {
                    Picker(HarborLocalization.text("Content type"), selection: $kind) {
                        ForEach(HarborContentKind.allCases) { value in
                            Text(HarborLocalization.text(value.title)).tag(value)
                        }
                    }
                    .accessibilityIdentifier("harbor.profiles.contentKind")
                    if kind == .custom {
                        ForEach(HarborContentKind.allCases.filter { $0 != .custom }) { value in
                            Toggle(HarborLocalization.text(value.title), isOn: Binding(
                                get: { customKinds.contains(value) },
                                set: { if $0 { customKinds.insert(value) } else { customKinds.remove(value) } }
                            ))
                        }
                    }
                } else {
                    LabeledRow(label: HarborLocalization.text("Content type"), value: HarborLocalization.text(kind.title))
                }
                if profile == nil {
                    Section(HarborLocalization.text("Addons")) {
                        Toggle(HarborLocalization.text("Import main account addons"), isOn: $importMain)
                        if !importMain {
                            Picker(HarborLocalization.text("Copy addons from"), selection: $sourceProfile) {
                                Text(HarborLocalization.text("None")).tag(nil as UUID?)
                                ForEach(profiles.profiles) { source in
                                    Text(source.displayTitle).tag(Optional(source.id))
                                }
                            }
                            .onChange(of: sourceProfile) { id in
                                addonIDs = Set(id.map { AddonManager.shared.addons(in: $0).map(\.id) } ?? [])
                            }
                            if let sourceProfile {
                                ForEach(AddonManager.shared.addons(in: sourceProfile)) { addon in
                                    Toggle(addon.displayName, isOn: Binding(
                                        get: { addonIDs.contains(addon.id) },
                                        set: { if $0 { addonIDs.insert(addon.id) } else { addonIDs.remove(addon.id) } }
                                    ))
                                }
                            }
                        }
                        if importFailed { Text(HarborLocalization.text("Could not import addons")) }
                    }
                }
                Section(HarborLocalization.text("Profile image link")) {
                    TextField("https://", text: $avatarLink)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("harbor.profiles.avatarLink")
                    ProfileAvatar(link: avatarLink, symbol: symbol).frame(width: 64, height: 64)
                    if !avatarLink.isEmpty {
                        Button(HarborLocalization.text("Remove profile image")) { avatarLink = "" }
                    }
                }
                Section(HarborLocalization.text("Profile icon")) {
                    Picker(HarborLocalization.text("Profile icon"), selection: $symbol) {
                        ForEach(Array(HarborProfile.icons.enumerated()), id: \.element) { index, icon in
                            Image(systemName: icon)
                                .accessibilityLabel(HarborLocalization.text("Icon %@", index + 1))
                                .tag(icon)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section(HarborLocalization.text("Profile color")) {
                    HStack(spacing: 8) {
                        ForEach(HarborProfile.colors.indices, id: \.self) { index in
                            Button { palette = index } label: {
                                Circle()
                                    .fill(HarborProfile.colors[index])
                                    .frame(width: 42, height: 42)
                                    .overlay {
                                        if index == palette { Image(systemName: "checkmark").foregroundStyle(.white) }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(HarborLocalization.text("Color %@", index + 1))
                            .accessibilityAddTraits(index == palette ? .isSelected : [])
                        }
                    }
                }
            }
            .disabled(saving)
            .scrollDismissesKeyboard(.interactively)
            .onDisappear { saveTask?.cancel() }
            .alert(HarborLocalization.text("Profile limit reached"), isPresented: $limitReached) {
                Button(HarborLocalization.text("OK"), role: .cancel) {}
            } message: {
                Text(HarborLocalization.text("You can have up to %@ profiles. Remove a profile before adding another.", HarborProfiles.maximumProfiles))
            }
            .navigationTitle(HarborLocalization.text(profile == nil ? "Add profile" : "Edit profile"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(HarborLocalization.text("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(HarborLocalization.text("Save profile")) {
                        guard !saving else { return }
                        if let profile, !profiles.profiles.contains(where: { $0.id == profile.id }) {
                            dismiss()
                            return
                        }
                        let id = profile?.id ?? newProfileID
                        let isNew = profile == nil
                        if isNew, !profiles.reserveCreation(for: id) {
                            limitReached = true
                            return
                        }
                        saving = true
                        importFailed = false
                        saveTask = Task { @MainActor in
                            defer {
                                if isNew { profiles.cancelCreation(for: id) }
                                saving = false
                                saveTask = nil
                            }
                            do {
                                try Task.checkCancellation()

                                if profile == nil, importMain {
                                    guard let authKey = AuthStore.shared.authKey else {
                                        importFailed = true
                                        return
                                    }
                                    try await AddonManager.shared.importMainAddons(into: id, authKey: authKey)
                                } else if profile == nil, let sourceProfile {
                                    try AddonManager.shared.copyAddons(from: sourceProfile, to: id, ids: addonIDs)
                                }
                                if let saved = profiles.save(id: id, name: name, symbol: symbol, palette: palette,
                                                             kind: kind, customKinds: customKinds, avatarLink: avatarLink) {
                                    onSave(saved)
                                    dismiss()
                                } else if isNew {
                                    limitReached = true
                                }
                            } catch is CancellationError {
                                return
                            } catch { importFailed = true }
                        }
                    }
                    .disabled(saving || (!avatarLink.isEmpty && HarborProfile.avatarURL(from: avatarLink) == nil) || (kind == .custom && customKinds.isEmpty)
                              || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("harbor.profiles.save")
                }
            }
        }
    }
}

@MainActor
struct ProfileAvatar: View {
    private static let warmImages: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = HarborProfiles.maximumProfiles
        cache.totalCostLimit = 2 * 1024 * 1024
        return cache
    }()

    static func purgeWarmImages() { warmImages.removeAllObjects() }

    let link: String?
    let symbol: String
    @State private var bitmap: UIImage?
    @State private var loadedLink: String?

    init(link: String?, symbol: String) {
        self.link = link
        self.symbol = symbol
        let cached = link.flatMap { Self.warmImages.object(forKey: $0 as NSString) }
        _bitmap = State(initialValue: cached)
        _loadedLink = State(initialValue: cached == nil ? nil : link)
    }

    var body: some View {
        ZStack {
            if let bitmap, loadedLink == link {
                Image(uiImage: bitmap).resizable().scaledToFill()
            } else {
                Image(systemName: symbol).font(.title2.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .task(id: link) {
            guard let link, let url = HarborProfile.avatarURL(from: link) else {
                bitmap = nil
                loadedLink = nil
                return
            }
            // The decoded 256 px thumbnail is served from the shared artwork
            // cache, so reopening the picker or switching profiles never
            // re-downloads the same avatar. The previous bitmap stays visible
            // until the new one is ready to avoid a flash.
            if loadedLink == link, bitmap != nil { return }
            let image = try? await ArtworkLoader.shared.image(at: url, pixels: 256, avatar: true)
            guard !Task.isCancelled else { return }
            if let image {
                Self.warmImages.setObject(image, forKey: link as NSString, cost: 256 * 256 * 4)
                bitmap = image
                loadedLink = link
            } else if loadedLink != link {
                bitmap = nil
                loadedLink = nil
            }
        }
    }
}