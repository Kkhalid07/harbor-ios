import SwiftUI
import UIKit

struct HarborProfileButton: View {
    @ObservedObject private var profiles = HarborProfiles.shared
    @State private var presented = false

    var body: some View {
        HarborIconButton(title: HarborLocalization.text("Profiles"), icon: profiles.active.symbol) {
            presented = true
        }
        .accessibilityIdentifier("harbor.profiles.open")
        .sheet(isPresented: $presented) {
            HarborProfilesSheet()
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

private struct ProfileAvatarFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct ProfileAvatarArrival: AnimatableModifier {
    var progress: CGFloat
    let travel: CGSize
    let finished: @MainActor () -> Void

    var animatableData: CGFloat {
        get { progress }
        set {
            progress = newValue
            if newValue >= 1 {
                let finish = finished
                DispatchQueue.main.async { finish() }
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(1 + 0.12 * progress)
            .offset(x: travel.width * progress, y: travel.height * progress)
    }
}

struct HarborProfilesSheet: View {
    var managesProfiles = false
    var onSelection: (() -> Void)? = nil
    @ObservedObject private var profiles = HarborProfiles.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pendingSelection: UUID?
    @State private var didCompleteSelection = false
    @State private var avatarFrames: [UUID: CGRect] = [:]
    @State private var avatarTravel = CGSize.zero
    @State private var selectionProgress: CGFloat = 0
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
    @State private var setupAfterEditor: HarborProfile?
    @State private var setupProfile: HarborProfile?
    @State private var deleting: HarborProfile?

    private struct Editor: Identifiable {
        let id = UUID()
        let profile: HarborProfile?
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        HarborWordmark()
                            .frame(maxWidth: .infinity)
                            .opacity(1 - selectionProgress)
                        Spacer(minLength: onSelection == nil ? 0 : 16)
                        Text(HarborLocalization.text(managesProfiles ? "Manage profiles" : "Who is watching?"))
                            .harborFont(.page)
                            .frame(maxWidth: .infinity)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("harbor.profiles.title")
                            .opacity(1 - selectionProgress)
                        LazyVGrid(columns: columns, alignment: .center, spacing: 24) {
                            ForEach(profiles.profiles) { profile in
                                Button {
                                    if managesProfiles {
                                        editor = Editor(profile: profile)
                                    } else {
                                        select(profile, viewport: geometry.size)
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
                                    if managesProfiles {
                                        Button { editor = Editor(profile: profile) } label: {
                                            Label(HarborLocalization.text("Edit profile"), systemImage: "pencil")
                                        }
                                    }
                                    if ProfileConfiguration.supports(profile) {
                                        Button { setupProfile = profile } label: {
                                            Label(HarborLocalization.text("Open quick setup"), systemImage: "wand.and.stars")
                                        }
                                    }
                                    if managesProfiles, !profile.isPrimary {
                                        Button(role: .destructive) { deleting = profile } label: {
                                            Label(HarborLocalization.text("Delete profile"), systemImage: "trash")
                                        }
                                    }
                                }
                                .opacity(pendingSelection == profile.id ? 1 : 1 - selectionProgress)
                                .zIndex(pendingSelection == profile.id ? 1 : 0)
                            }
                            if profiles.canCreateProfile {
                                Button {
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
                                .opacity(1 - selectionProgress)
                            }
                        }
                        .disabled(pendingSelection != nil)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Theme.contentPadding)
                    .padding(.top, 24)
                    .padding(.bottom, 28)
                    .frame(maxWidth: UIDevice.current.userInterfaceIdiom == .pad ? 620 : 430)
                    .frame(minHeight: onSelection == nil ? 0 : geometry.size.height)
                    .frame(maxWidth: .infinity)
                    .opacity(entered ? 1 : 0)
                    .scaleEffect(entered ? 1 : 0.98)
                    .onAppear {
                        guard !entered else { return }
                        if reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled {
                            entered = true
                        } else {
                            withAnimation(.easeOut(duration: 0.22)) { entered = true }
                        }
                    }
                }
                .coordinateSpace(name: "harbor-profile-picker")
                .onPreferenceChange(ProfileAvatarFrames.self) { frames in
                    if pendingSelection == nil { avatarFrames = frames }
                }
                .scrollDisabled(pendingSelection != nil)
                .scrollIndicators(.hidden)
                .background(Color.black)
                .foregroundStyle(.white)
            }
            .navigationTitle(HarborLocalization.text("Profiles"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(onSelection == nil ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if onSelection == nil { Button(HarborLocalization.text("Close")) { dismiss() } }
                }
            }
            .sheet(item: $editor, onDismiss: {
                setupProfile = setupAfterEditor
                setupAfterEditor = nil
            }) { item in
                HarborProfileEditor(profile: item.profile) { saved in
                    if ProfileConfiguration.opensSetupAfterCreation(saved, isNew: item.profile == nil) {
                        setupAfterEditor = saved
                    }
                }
            }
            .alert(HarborLocalization.text("Profile limit reached"), isPresented: $limitReached) {
                Button(HarborLocalization.text("OK"), role: .cancel) {}
            } message: {
                Text(HarborLocalization.text("You can have up to %@ profiles. Remove a profile before adding another.", HarborProfiles.maximumProfiles))
            }
            .sheet(item: $setupProfile) { profile in
                ProfileQuickSetupView(profile: profile)
            }
            .confirmationDialog(HarborLocalization.text("Delete profile?"), isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), titleVisibility: .visible, presenting: deleting) { profile in
                Button(HarborLocalization.text("Delete profile"), role: .destructive) {
                    AuthStore.shared.deleteProfile(profile.id)
                }
            } message: { _ in
                Text(HarborLocalization.text("This removes the profile from this device. Its Stremio account and cloud library are kept."))
            }
        }
    }

    private func select(_ profile: HarborProfile, viewport: CGSize) {
        guard pendingSelection == nil else { return }
        pendingSelection = profile.id
        UISelectionFeedbackGenerator().selectionChanged()
        guard let onSelection else {
            AuthStore.shared.switchProfile(to: profile.id)
            dismiss()
            return
        }
        let frame = avatarFrames[profile.id]
        if let frame, !reduceMotion, !ProcessInfo.processInfo.isLowPowerModeEnabled {
            avatarTravel = CGSize(width: viewport.width / 2 - frame.midX, height: viewport.height / 2 - frame.midY)
            AuthStore.shared.switchProfile(to: profile.id)
            if #available(iOS 17.0, *) {
                withAnimation(.easeInOut(duration: 0.37), completionCriteria: .logicallyComplete) {
                    selectionProgress = 1
                } completion: {
                    finishSelection(for: profile.id)
                }
            } else {
                withAnimation(.easeInOut(duration: 0.37)) { selectionProgress = 1 }
            }
        } else {
            AuthStore.shared.switchProfile(to: profile.id)
            onSelection()
        }
    }

    private func finishSelection(for id: UUID) {
        guard pendingSelection == id, !didCompleteSelection else { return }
        didCompleteSelection = true
        onSelection?()
    }

    private func tile(_ profile: HarborProfile) -> some View {
        let selected = profile.id == profiles.activeID
        let moving = profile.id == pendingSelection
        let kind = profile.contentKind ?? .cinema
        return VStack(spacing: 7) {
            ProfileAvatar(link: profile.avatarLink, symbol: profile.symbol == "person.fill" ? kind.profileIcon : profile.symbol)
                .frame(width: diameter, height: diameter)
                .background(profile.tileColor, in: Circle())
                .clipShape(Circle())
                .overlay { Circle().strokeBorder(selected || moving ? Color.white : Theme.border, lineWidth: selected || moving ? 2 : 1) }
                .overlay(alignment: .bottomTrailing) {
                    if managesProfiles || selected {
                        Image(systemName: managesProfiles ? "pencil" : "checkmark")
                            .font(.caption.weight(.bold))
                            .frame(width: 28, height: 28)
                            .background(selected ? Theme.accent : Theme.surfaceRaised, in: Circle())
                            .foregroundStyle(selected ? .black : .white)
                            .opacity(moving ? 1 - selectionProgress : 1)
                    }
                }
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: ProfileAvatarFrames.self, value: [
                            profile.id: geometry.frame(in: .named("harbor-profile-picker"))
                        ])
                    }
                }
                .modifier(ProfileAvatarArrival(
                    progress: moving ? selectionProgress : 0,
                    travel: moving ? avatarTravel : .zero,
                    finished: {
                        if #available(iOS 17.0, *) { return }
                        finishSelection(for: profile.id)
                    }
                ))
                .accessibilityHidden(true)
            Text(profile.displayTitle)
                .harborFont(.headline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(moving ? 1 - selectionProgress : 1)
            Text(HarborLocalization.text(kind.title))
                .harborFont(.caption)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(moving ? 1 - selectionProgress : 1)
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

struct ProfileAvatar: View {
    let link: String?
    let symbol: String
    @State private var bitmap: UIImage?
    @State private var loadedLink: String?

    var body: some View {
        ZStack {
            if let bitmap {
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
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let image = try? await ArtworkLoader.shared.image(at: url, pixels: 256, avatar: true)
            guard !Task.isCancelled else { return }
            if let image {
                bitmap = image
                loadedLink = link
            } else if loadedLink != link {
                bitmap = nil
                loadedLink = nil
            }
        }
    }
}