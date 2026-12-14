import OSLog
import SwiftUI
import UIKit

enum HarborTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case discover = "Discover"
    case movies = "Movies"
    case series = "Series"
    case library = "Library"
    case settings = "Settings"

    var id: String { rawValue.lowercased() }
    var title: String { HarborLocalization.text(rawValue) }

    var icons: (normal: String, selected: String) {
        switch self {
        case .home: return ("house", "house.fill")
        case .discover: return ("safari", "safari.fill")
        case .movies: return ("film", "film.fill")
        case .series: return ("tv", "tv.fill")
        case .library: return ("books.vertical", "books.vertical.fill")
        case .settings: return ("gearshape", "gearshape.fill")
        }
    }
}

private struct HarborTabReselectKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var harborTabReselect: Int {
        get { self[HarborTabReselectKey.self] }
        set { self[HarborTabReselectKey.self] = newValue }
    }
}

struct HarborTabScrollTop: ViewModifier {
    @Environment(\.harborTabReselect) private var revision
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: revision) { _ in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo("harbor-tab-start", anchor: .top)
                }
            }
        }
    }
}

private struct HarborTabActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var harborTabActive: Bool {
        get { self[HarborTabActiveKey.self] }
        set { self[HarborTabActiveKey.self] = newValue }
    }
}

private struct HarborCatalogRegionKey: EnvironmentKey {
    static let defaultValue = ProfileConfiguration.defaultCatalogRegion
}

extension EnvironmentValues {
    var harborCatalogRegion: String {
        get { self[HarborCatalogRegionKey.self] }
        set { self[HarborCatalogRegionKey.self] = newValue }
    }
}

struct RootView: View {
    @ObservedObject private var auth = AuthStore.shared
    @ObservedObject private var profiles = HarborProfiles.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: HarborTab = .home
    @State private var selectedForSession = false
    @State private var welcomeReady = false
    @State private var settingsEntry: HarborSettingsEntry?
    @State private var settingsVisible = false
    @State private var profileAfterSettings: UUID?
    @State private var pickerStarted = ProcessInfo.processInfo.systemUptime
    private static let navigationLog = Logger(subsystem: "site.harbor.ios", category: "navigation-timing")

    var body: some View {
        content.harborFont(.body)
            .onChange(of: profiles.activeID) { _ in
                selection = .home
                PerformanceDiagnostics.shared.resetSessionMeasurements()
            }
            .onChange(of: auth.isSignedIn) { signedIn in
                if !signedIn {
                    selectedForSession = false
                    welcomeReady = false
                    profileAfterSettings = nil
                    settingsEntry = nil
                }
            }
            .fullScreenCover(item: $settingsEntry, onDismiss: didCloseSettings) { entry in
                SettingsView(entry: entry) { id in
                    profileAfterSettings = id
                    settingsEntry = nil
                }
                .onAppear { PerformanceDiagnostics.shared.tabViewLaidOut(id: HarborTab.settings.id) }
            }
    }

    private func didCloseSettings() {
        settingsVisible = false
        guard let id = profileAfterSettings, auth.isSignedIn else { return }
        profileAfterSettings = nil
        AuthStore.shared.switchProfile(to: id)
    }

    private func openSettings(_ entry: HarborSettingsEntry) {
        guard !settingsVisible else { return }
        PerformanceDiagnostics.shared.tabSelectionStarted(id: HarborTab.settings.id)
        settingsVisible = true
        settingsEntry = entry
        PerformanceDiagnostics.shared.tabSelectionChanged(id: HarborTab.settings.id)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    @ViewBuilder
    private var content: some View {
        if auth.isSignedIn && !selectedForSession && !skipsPickerForExistingTestFixtures {
            HarborProfilesSheet(onSelection: {
                guard auth.isSignedIn, !selectedForSession else { return }
                let duration = Int((ProcessInfo.processInfo.systemUptime - pickerStarted) * 1_000)
                Self.navigationLog.info("Profile chooser dwell: \(duration, privacy: .public) ms")
                PerformanceDiagnostics.shared.finishProfileChooser()
                if #available(iOS 17.0, *), !reduceMotion, !ProcessInfo.processInfo.isLowPowerModeEnabled {
                    withAnimation(.easeOut(duration: 0.12)) {
                        selectedForSession = true
                    } completion: {
                        welcomeReady = auth.isSignedIn
                    }
                } else {
                    selectedForSession = true
                    welcomeReady = true
                }
            })
            .transition(.opacity)
            .onAppear {
                pickerStarted = ProcessInfo.processInfo.systemUptime
                PerformanceDiagnostics.shared.beginProfileChooser()
            }
        } else if auth.isSignedIn {
            HarborTabs(selection: $selection, welcomeReady: welcomeReady || skipsPickerForExistingTestFixtures,
                       settingsVisible: settingsVisible, openSettings: openSettings)
                .environment(\.harborCatalogRegion, profiles.activeCatalogRegion)
                .id(profiles.activeID)
                .transition(.opacity)
        } else {
            LoginView().id(profiles.activeID)
        }
    }
    private var skipsPickerForExistingTestFixtures: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-HarborUITestSignedIn")
            && !ProcessInfo.processInfo.arguments.contains("-HarborTestProfilePicker")
        #else
        false
        #endif
    }
}

@MainActor
private final class HarborTabModels: ObservableObject {
    let catalog: HomeViewModel

    init(animeOnly: Bool) {
        catalog = HomeViewModel(animeOnly: animeOnly)
    }
}

@MainActor
private final class HarborPresentationWindow {
    weak var window: UIWindow?

    func waitUntilAlertIsGone() async -> Bool {
        while let presented = window?.rootViewController?.presentedViewController {
            guard presented is UIAlertController || presented.isBeingDismissed, !Task.isCancelled else { return false }
            try? await Task.sleep(nanoseconds: 16_000_000)
        }
        return !Task.isCancelled && window != nil
    }
}

private struct HarborPresentationAnchor: UIViewRepresentable {
    let reference: HarborPresentationWindow

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.reference = reference
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) {}

    final class Anchor: UIView {
        weak var reference: HarborPresentationWindow?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            reference?.window = window
        }
    }
}

private struct HarborTabs: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    // Children observe the catalog individually. Its publications must not invalidate the tab shell.
    @StateObject private var models: HarborTabModels
    private var catalog: HomeViewModel { models.catalog }
    @Binding var selection: HarborTab
    let welcomeReady: Bool
    let settingsVisible: Bool
    let openSettings: (HarborSettingsEntry) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var welcomeKind: HarborContentKind?
    @State private var openMetadataAfterWelcome = false
    @State private var presentationWindow = HarborPresentationWindow()

    init(selection: Binding<HarborTab>, welcomeReady: Bool, settingsVisible: Bool,
         openSettings: @escaping (HarborSettingsEntry) -> Void) {
        _selection = selection
        self.welcomeReady = welcomeReady
        self.settingsVisible = settingsVisible
        self.openSettings = openSettings
        _models = StateObject(wrappedValue: HarborTabModels(animeOnly: HarborProfiles.shared.active.enabledKinds == [.anime]))
    }

    @State private var opened: Set<HarborTab> = [.home]
    @State private var visitOrder: [HarborTab] = [.home]
    @AppStorage("harbor.appearance.reducedEffects") private var reducedEffects = false
    @Namespace private var indicator
    @State private var paths: [HarborTab: NavigationPath] = [:]
    @State private var keyboardVisible = false
    @State private var reselections: [HarborTab: Int] = [:]
    private var animatesNavigation: Bool { !reducedEffects && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled }
    private var kinds: Set<HarborContentKind> { HarborProfiles.shared.active.enabledKinds }
    private var visibleTabs: [HarborTab] {
        (kinds.contains(.cinema) || kinds == [.anime]) ? HarborTab.allCases : [.home, .discover, .library, .settings]
    }
    private var selectedTab: HarborTab { visibleTabs.contains(selection) ? selection : .home }
    private var mayShowWelcome: Bool {
        welcomeReady && scenePhase == .active && !settingsVisible && selectedTab == .home
    }

    private var isPad: Bool {
        HarborAdaptiveLayout.resolve(
            userInterfaceIdiom: UIDevice.current.userInterfaceIdiom,
            horizontalSizeClass: horizontalSizeClass
        ) == .pad
    }

    var body: some View {
        tabContent
            .background {
                HarborPresentationAnchor(reference: presentationWindow)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .task(id: mayShowWelcome) {
                guard mayShowWelcome, welcomeKind == nil, !Task.isCancelled else { return }
                welcomeKind = HarborProfiles.shared.takeWelcomeNotice(for: HarborProfiles.shared.activeID)
            }
            .alert(HarborLocalization.text(welcomeKind == .anime ? "Welcome to the world of anime" : "Your profile is ready!"),
                   isPresented: Binding(get: { welcomeKind != nil }, set: { if !$0 { welcomeKind = nil } }),
                   presenting: welcomeKind) { _ in
                Button(HarborLocalization.text("Go to Settings")) {
                    welcomeKind = nil
                    openMetadataAfterWelcome = true
                }
                Button(HarborLocalization.text("Later"), role: .cancel) { welcomeKind = nil }
            } message: { kind in
                Text(HarborLocalization.text(kind == .anime
                    ? "Make it yours by setting up anime metadata, ratings, and content sources."
                    : "For a better viewing experience, set up metadata providers, ratings, and content sources in Settings."))
            }
            .task(id: openMetadataAfterWelcome) {
                guard openMetadataAfterWelcome else { return }
                defer { openMetadataAfterWelcome = false }
                await Task.yield()
                guard welcomeKind == nil, await presentationWindow.waitUntilAlertIsGone() else { return }
                openSettings(.metadata)
            }
    }

    private var tabContent: some View {
        HStack(spacing: 0) {
            if isPad { sidebar }
            VStack(spacing: 0) {
                ZStack {
                    ForEach(visibleTabs.filter { $0 != .settings }) { tab in
                        if opened.contains(tab) || tab == selectedTab {
                            page(tab)
                                .id(locale.identifier)
                                .scrollIndicators(.hidden)
                                .environment(\.harborTabActive, tab == selectedTab)
                                .environment(\.harborTabReselect, reselections[tab, default: 0])
                                .opacity(tab == selectedTab ? 1 : 0)
                                .allowsHitTesting(tab == selectedTab)
                                .accessibilityHidden(tab != selectedTab)
                                .zIndex(tab == selectedTab ? 1 : 0)
                                .background {
                                    if tab == selectedTab {
                                        GeometryReader { geometry in
                                            Color.clear.onAppear {
                                                guard geometry.size.width > 0 && geometry.size.height > 0 else { return }
                                                PerformanceDiagnostics.shared.tabViewLaidOut(id: tab.id)
                                            }
                                        }
                                        .accessibilityHidden(true)
                                        .allowsHitTesting(false)
                                    }
                                }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if !isPad, !keyboardVisible, paths[selectedTab]?.isEmpty != false {
                    floatingBar
                        .padding(.top, 6)
                        .opacity(settingsVisible ? 0 : 1)
                        .allowsHitTesting(!settingsVisible)
                        .accessibilityHidden(settingsVisible)
                }
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .animation(animatesNavigation && !settingsVisible ? .easeOut(duration: 0.2) : nil, value: settingsVisible)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .task(id: selectedTab) {
            let tab = selectedTab
            await Task.yield()
            guard !Task.isCancelled, tab == selectedTab else { return }
            pruneOpened(keeping: tab)
        }
    }

    @ViewBuilder
    private func page(_ tab: HarborTab) -> some View {
        let path = Binding(
            get: { paths[tab] ?? NavigationPath() },
            set: { paths[tab] = $0 }
        )
        switch tab {
        case .home:
            if kinds == [.cinema] || kinds == [.anime] {
                HomeView(path: path, catalog: catalog, onSearch: { select(.discover) }, onLibrary: { select(.library) },
                         animeOnly: kinds == [.anime])
            } else {
                ProfileCatalogView(path: path, kinds: kinds, mode: .browse)
            }
        case .discover:
            if kinds == [.cinema] { SearchView(path: path) }
            else if kinds == [.anime] { AnimeCatalogTab(path: path, catalog: catalog, mode: .search) }
            else { ProfileCatalogView(path: path, kinds: kinds, mode: .search) }
        case .movies: HarborMediaBrowser(path: path, catalog: catalog, kind: .movie, animeOnly: kinds == [.anime])
        case .series: HarborMediaBrowser(path: path, catalog: catalog, kind: .series, animeOnly: kinds == [.anime])
        case .library:
            if kinds == [.cinema] { LibraryView(path: path) }
            else if kinds == [.anime] { AnimeCatalogTab(path: path, catalog: catalog, mode: .library) }
            else { ProfileCatalogView(path: path, kinds: kinds, mode: .library) }
        case .settings: EmptyView()
        }
    }

    private func tabTitle(_ tab: HarborTab) -> String {
        guard kinds == [.anime] else { return tab.title }
        switch tab {
        case .movies: return HarborLocalization.text("Anime movies")
        case .series: return HarborLocalization.text("Anime series")
        default: return tab.title
        }
    }

    private func select(_ tab: HarborTab) {
        guard !settingsVisible else { return }
        if tab == .settings {
            openSettings(.index)
            return
        }
        guard selectedTab != tab else {
            // Re-tapping the active tab only bumps the reselect revision: the
            // tab keeps its view, models, and caches, and no network work runs.
            reselections[tab, default: 0] += 1
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            return
        }
        PerformanceDiagnostics.shared.tabSelectionStarted(id: tab.id)
        opened.insert(tab)
        visitOrder.removeAll { $0 == tab }
        visitOrder.append(tab)
        selection = tab
        PerformanceDiagnostics.shared.tabSelectionChanged(id: tab.id)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Releases tab roots outside the retention window so hidden screens stop
    /// holding their own view models, artwork, and scroll state.
    private func pruneOpened(keeping tab: HarborTab) {
        var order = visitOrder
        if !order.contains(.home) { order.insert(.home, at: 0) }
        let retained = HarborTabRetention.retained(
            opened: Set(opened.map { $0.rawValue.lowercased() }),
            selected: tab.rawValue.lowercased(),
            recency: order.map { $0.rawValue.lowercased() }
        )
        let pruned = Set(HarborTab.allCases.filter { retained.contains($0.rawValue.lowercased()) })
        if pruned != opened {
            paths = paths.filter { pruned.contains($0.key) }
            opened = pruned
        }
        visitOrder.removeAll { !opened.contains($0) }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HarborWordmark(compact: true)
                    .padding(.vertical, 20)
                    .padding(.horizontal, 14)
                ForEach(visibleTabs) { tab in
                    Button {
                        select(tab)
                    } label: {
                        Label(tabTitle(tab), systemImage: tab == selectedTab ? tab.icons.selected : tab.icons.normal)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: Theme.touchTarget, alignment: .leading)
                            .padding(.horizontal, 14)
                            .background(tab == selectedTab ? Theme.surfaceSelected : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(tab == selectedTab ? .white : Theme.textSecondary)
                    .accessibilityIdentifier("harbor.sidebar.\(tab.id)")
                    .accessibilityAddTraits(tab == selectedTab ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(width: 218)
        .background(Theme.surface)
    }

    private var floatingBar: some View {
        Group {
            if #available(iOS 26.0, *), !reduceTransparency, !reducedEffects {
                GlassEffectContainer(spacing: 0) {
                    tabButtons.glassEffect(.regular, in: Capsule())
                }
            } else {
                tabButtons.background {
                    if reduceTransparency || reducedEffects {
                        Capsule().fill(Theme.surfaceRaised)
                    } else {
                        Capsule().fill(.regularMaterial)
                    }
                }
            }
        }
        .frame(maxWidth: 540)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    private var tabButtons: some View {
        HStack(spacing: 0) {
            ForEach(visibleTabs) { tab in
                Button {
                    select(tab)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: selection == tab ? tab.icons.selected : tab.icons.normal)
                            .font(.system(size: 17, weight: .semibold))
                        Text(tabTitle(tab))
                            .harborFont(.tab)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(selection == tab ? .white : Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background {
                        if selection == tab {
                            Capsule().fill(.white.opacity(0.17))
                                .matchedGeometryEffect(id: "selection", in: indicator)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("harbor.tab.\(tab.id)")
                .accessibilityLabel(tabTitle(tab))
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(4)
    }
}
