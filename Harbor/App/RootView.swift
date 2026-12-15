import Foundation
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
        case .movies: return ("movieclapper", "movieclapper.fill")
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
    @Environment(\.harborAppearance) private var appearance

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: revision) { _ in
                withAnimation(appearance.animation(.tab, enabled: !reduceMotion)) {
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

private struct HarborContentLanguageKey: EnvironmentKey {
    static let defaultValue = "en-US"
}

extension EnvironmentValues {
    var harborContentLanguage: String {
        get { self[HarborContentLanguageKey.self] }
        set { self[HarborContentLanguageKey.self] = newValue }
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
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.harborAppearance) private var appearance
    @AppStorage("harbor.appearance.reducedEffects") private var reducedEffects = false
    @State private var selection: HarborTab = .home
    @State private var selectedForSession = false
    @State private var showingSettings = false
    @State private var quickPicker = false
    @Environment(\.layoutDirection) private var interfaceDirection
    @State private var measurements = Measurements()
    @State private var mountedFlight: UUID?
    @State private var missingEndpoint: UUID?
    @State private var flight: Flight?
    @State private var destination: CGRect?
    @State private var progress: CGFloat = 0
    @State private var transitionStarted: TimeInterval?

    // Geometry samples can arrive while a scroll view moves. Only flight state
    // is observable, so these samples don't invalidate the tab shell.
    private final class Measurements {
        var frames: [HarborMotionAnchor: CGRect] = [:]
    }

    private enum Direction: Equatable {
        case settingsIn, settingsOut, chooserIn, chooserOut
        var isSettings: Bool { self == .settingsIn || self == .settingsOut }
    }

    private struct Flight: Identifiable {
        let id = UUID()
        let direction: Direction
        let start: CGRect
        let end: HarborMotionAnchor
        let avatar: HarborProfile?
    }

    private var canMove: Bool { appearance.animates && !reduceMotion && !reducedEffects && !textSize.isAccessibilitySize && !ProcessInfo.processInfo.isLowPowerModeEnabled }
    private var showPicker: Bool {
        auth.isSignedIn && ((!selectedForSession && !skipsPickerForExistingTestFixtures) || quickPicker || flight?.direction == .chooserOut)
    }

    private var layers: some View {
        ZStack {
            if auth.isSignedIn {
                if selectedForSession || skipsPickerForExistingTestFixtures {
                    HarborTabs(selection: $selection,
                               obscured: showingSettings || showPicker || flight != nil,
                               barHidden: showingSettings || flight?.direction.isSettings == true,
                               openSettings: openSettings)
                        .environment(\.harborOpenProfilePicker, openProfilePicker)
                        .environment(\.harborHiddenAvatar, flight?.avatar?.id)
                        .environment(\.harborCatalogRegion, profiles.activeCatalogRegion)
                        .environment(\.harborContentLanguage, profiles.activeContentLanguage)
                        .id(profiles.activeID)
                        .harborMotionAnchor(.homeViewport(profiles.activeID))
                        .harborMotionAnchor(.tabsViewport)
                        .allowsHitTesting(!showingSettings && !showPicker && flight == nil)
                        .accessibilityHidden(showingSettings || showPicker || flight != nil)
                }
                if showPicker {
                    HarborProfilesSheet(onRootSelection: chooseProfile, onRootClose: quickPicker ? closeProfilePicker : nil)
                        .environment(\.harborHiddenAvatar, flight?.avatar?.id)
                        .harborMotionAnchor(.pickerViewport)
                        .opacity(layerOpacity(inward: .chooserIn, outward: .chooserOut))
                        .allowsHitTesting(flight == nil)
                        .accessibilityHidden(flight != nil)
                        .onAppear {
                            if !selectedForSession && !skipsPickerForExistingTestFixtures {
                                PerformanceDiagnostics.shared.beginProfileChooser()
                            }
                        }
                        .zIndex(1)
                }
                if showingSettings {
                    SettingsView(hidesBack: flight?.direction.isSettings == true, onClose: closeSettings) { id in
                        finish(.settingsOut)
                        chooseProfile(id)
                    }
                    .harborMotionAnchor(.settingsViewport)
                    .background(Theme.background.ignoresSafeArea())
                    .opacity(layerOpacity(inward: .settingsIn, outward: .settingsOut))
                    .allowsHitTesting(flight == nil)
                    .accessibilityHidden(flight != nil)
                    .onAppear { PerformanceDiagnostics.shared.tabViewLaidOut(id: HarborTab.settings.id) }
                    .zIndex(2)
                }
            } else {
                LoginView().id(profiles.activeID)
            }
        }
    }

    private func transitionOverlay(_ anchors: [HarborMotionAnchor: Anchor<CGRect>]) -> some View {
        GeometryReader { proxy in
            let frames: [HarborMotionAnchor: CGRect] = anchors.mapValues { proxy[$0] }
            Color.clear.preference(key: HarborMotionFrames.self, value: frames)
            if let flight {
                sharedElement(flight)
                    .onAppear {
                        mountedFlight = flight.id
                        animateIfReady()
                    }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    var body: some View {
        layers
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .overlayPreferenceValue(HarborMotionBounds.self) { transitionOverlay($0) }
        .harborFont(.body)
        .onPreferenceChange(HarborMotionFrames.self) { values in
            measurements.frames = values
            if let flight, let destination, let current = values[flight.end],
               abs(current.midX - destination.midX) > 1 || abs(current.midY - destination.midY) > 1 {
                // A rotation or a safe-area change invalidates the captured endpoint.
                finish(flight.direction, id: flight.id)
            } else {
                animateIfReady()
            }
        }
        .task(id: missingEndpoint) {
            guard let id = missingEndpoint else { return }
            await Task.yield()
            guard !Task.isCancelled, let current = flight, current.id == id, destination == nil else { return }
            animateIfReady()
            if destination == nil { finish(current.direction, id: id) }
        }
        .onDisappear {
            if let flight { finish(flight.direction, id: flight.id) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            if let flight { finish(flight.direction, id: flight.id) }
        }
        .onChange(of: profiles.activeID) { _ in
            selection = .home
            PerformanceDiagnostics.shared.resetSessionMeasurements()
        }
        .onChange(of: auth.isSignedIn) { signedIn in
            if !signedIn {
                selectedForSession = false
                quickPicker = false
                showingSettings = false
                if let flight { PerformanceDiagnostics.shared.endTransition(id: flight.id) }
                flight = nil
                mountedFlight = nil
                transitionStarted = nil
                missingEndpoint = nil
                destination = nil
                progress = 0
            }
        }
    }

    private func isUsable(_ frame: CGRect) -> Bool {
        !frame.isEmpty && !frame.isInfinite && frame.midX.isFinite && frame.midY.isFinite
    }

    private func layerOpacity(inward: Direction, outward: Direction) -> Double {
        if flight?.direction == inward { return Double(progress) }
        if flight?.direction == outward { return 1 - Double(progress) }
        return 1
    }

    private func openSettings() {
        guard !showingSettings, flight == nil, !showPicker else { return }
        PerformanceDiagnostics.shared.tabSelectionStarted(id: HarborTab.settings.id)
        stage(.settingsIn, from: .tabBar, to: .settingsBack)
        showingSettings = true
        appearance.feedback()
        PerformanceDiagnostics.shared.tabSelectionChanged(id: HarborTab.settings.id)
        animateIfReady()
    }

    private func closeSettings() {
        guard showingSettings, flight == nil else { return }
        stage(.settingsOut, from: .settingsBack, to: .tabBar)
        if flight == nil { finish(.settingsOut) }
        animateIfReady()
    }

    private func openProfilePicker() {
        guard !showPicker, !showingSettings, flight == nil else { return }
        let profile = profiles.active
        stage(.chooserIn, from: .homeAvatar(profile.id), to: .pickerAvatar(profile.id), avatar: profile)
        quickPicker = true
        appearance.feedback()
        animateIfReady()
    }

    private func closeProfilePicker() {
        guard quickPicker, flight == nil else { return }
        chooseProfile(profiles.activeID)
    }

    private func chooseProfile(_ id: UUID) {
        guard auth.isSignedIn, flight == nil, let profile = profiles.profiles.first(where: { $0.id == id }) else { return }
        if !selectedForSession && !skipsPickerForExistingTestFixtures {
            PerformanceDiagnostics.shared.finishProfileChooser()
        }
        stage(.chooserOut, from: .pickerAvatar(id), to: .homeAvatar(id), avatar: profile)
        selection = .home
        let activation = ProcessInfo.processInfo.systemUptime
        auth.switchProfile(to: id)
        PerformanceDiagnostics.shared.recordInteraction("Profile activation", since: activation)
        selectedForSession = true
        if flight == nil { finish(.chooserOut) }
        appearance.feedback()
        animateIfReady()
    }

    private func stage(_ direction: Direction, from: HarborMotionAnchor, to: HarborMotionAnchor, avatar: HarborProfile? = nil) {
        guard canMove, let start = measurements.frames[from], isUsable(start) else { return }
        progress = 0
        destination = nil
        transitionStarted = ProcessInfo.processInfo.systemUptime
        flight = Flight(direction: direction, start: start, end: to, avatar: avatar)
    }

    private func animateIfReady() {
        guard let flight, mountedFlight == flight.id, destination == nil else { return }
        guard let end = measurements.frames[flight.end], isUsable(end) else {
            if let viewport = flight.end.viewport, measurements.frames[viewport] != nil, missingEndpoint != flight.id {
                missingEndpoint = flight.id
            }
            return
        }
        missingEndpoint = nil
        destination = end
        let kind: HarborMotion = flight.direction.isSettings ? .settings : .profile
        guard canMove else { finish(flight.direction, id: flight.id); return }
        PerformanceDiagnostics.shared.beginTransition(id: flight.id)
        if #available(iOS 17.0, *) {
            withAnimation(appearance.animation(kind, enabled: canMove), completionCriteria: .removed) { progress = 1 } completion: {
                finish(flight.direction, id: flight.id)
            }
        } else {
            withAnimation(.easeInOut(duration: kind.duration / appearance.speed)) { progress = 1 }
        }
    }

    private func finish(_ direction: Direction, id: UUID? = nil) {
        if let id, flight?.id != id { return }
        if let flight { PerformanceDiagnostics.shared.endTransition(id: flight.id) }
        if destination != nil, let transitionStarted {
            let label = direction.isSettings ? (direction == .settingsIn ? "Settings opening" : "Settings closing") : "Profile transition"
            PerformanceDiagnostics.shared.recordInteraction(label, since: transitionStarted)
        }
        transitionStarted = nil
        switch direction {
        case .settingsOut: showingSettings = false
        case .chooserOut: quickPicker = false
        case .settingsIn, .chooserIn: break
        }
        flight = nil
        mountedFlight = nil
        missingEndpoint = nil
        destination = nil
        progress = 0
    }

    private func sharedElement(_ flight: Flight) -> some View {
        HarborSharedGeometry(start: flight.start, end: destination ?? flight.start, progress: progress) { phase in
            if let avatar = flight.avatar {
                HarborAvatarFace(profile: avatar)
                    .environment(\.layoutDirection, interfaceDirection)
            } else {
                let opening = flight.direction == .settingsIn ? phase : 1 - phase
                HarborFloatingSurface(radius: 27 - opening * 3)
                    .overlay {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 17, weight: .semibold))
                            .environment(\.layoutDirection, interfaceDirection)
                            .opacity(Double(opening))
                    }
                    .overlay {
                        if opening < 0.45 {
                            HStack(spacing: 0) {
                                ForEach(flightTabs) { tab in
                                    Image(systemName: tab == selection ? tab.icons.selected : tab.icons.normal)
                                        .font(.system(size: appearance.iconSize, weight: .medium))
                                        .foregroundStyle(tab == selection ? appearance.activeTint.color : appearance.inactiveTint.color)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .padding(.horizontal, 5)
                            .environment(\.layoutDirection, interfaceDirection)
                            .opacity(Double(1 - opening / 0.45))
                        }
                    }
            }
        }
        .modifier(HarborMotionCompletion(progress: progress) {
            if #available(iOS 17.0, *) { return }
            finish(flight.direction, id: flight.id)
        })
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var flightTabs: [HarborTab] {
        let kinds = profiles.active.enabledKinds
        return kinds.contains(.cinema) || kinds == [.anime] ? HarborTab.allCases : [.home, .discover, .library, .settings]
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

private struct HarborBarHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct HarborTabs: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Children observe the catalog individually. Its publications must not invalidate the tab shell.
    @StateObject private var models: HarborTabModels
    private var catalog: HomeViewModel { models.catalog }
    @Binding var selection: HarborTab
    let obscured: Bool
    let barHidden: Bool
    let openSettings: () -> Void
    init(selection: Binding<HarborTab>, obscured: Bool, barHidden: Bool,
         openSettings: @escaping () -> Void) {
        _selection = selection
        self.obscured = obscured
        self.barHidden = barHidden
        self.openSettings = openSettings
        _models = StateObject(wrappedValue: HarborTabModels(animeOnly: HarborProfiles.shared.active.enabledKinds == [.anime]))
    }

    @State private var opened: Set<HarborTab> = [.home]
    @State private var visitOrder: [HarborTab] = [.home]
    @AppStorage("harbor.appearance.reducedEffects") private var reducedEffects = false
    @State private var paths: [HarborTab: NavigationPath] = [:]
    @State private var measuredBarHeight: CGFloat = 0
    @State private var keyboardVisible = false
    @State private var reselections: [HarborTab: Int] = [:]
    @Environment(\.harborAppearance) private var appearance
    @Environment(\.dynamicTypeSize) private var textSize
    private var tabAnimation: Animation? { appearance.animation(.tab, enabled: !reducedEffects && !reduceMotion) }
    private var showFloatingBar: Bool { !isPad && !keyboardVisible && paths[selectedTab]?.isEmpty != false }
    private var showsLabels: Bool { appearance.showsLabels || textSize.isAccessibilitySize }
    private var barHeight: CGFloat { max(appearance.barHeight, showsLabels ? 66 : 52) }
    private var kinds: Set<HarborContentKind> { HarborProfiles.shared.active.enabledKinds }
    private var visibleTabs: [HarborTab] {
        (kinds.contains(.cinema) || kinds == [.anime]) ? HarborTab.allCases : [.home, .discover, .library, .settings]
    }
    private var selectedTab: HarborTab { visibleTabs.contains(selection) ? selection : .home }
    private var isPad: Bool {
        HarborAdaptiveLayout.resolve(
            userInterfaceIdiom: UIDevice.current.userInterfaceIdiom,
            horizontalSizeClass: horizontalSizeClass
        ) == .pad
    }

    var body: some View {
        HStack(spacing: 0) {
            if isPad { sidebar }
            ZStack {
                ForEach(visibleTabs.filter { $0 != .settings }) { tab in
                    if opened.contains(tab) || tab == selectedTab {
                        page(tab)
                            .id(locale.identifier)
                            .transformPreference(HarborMotionBounds.self) { bounds in
                                if tab != selectedTab { bounds.removeAll() }
                            }
                            .scrollIndicators(.hidden)
                            .environment(\.harborTabActive, tab == selectedTab)
                            .environment(\.harborTabReselect, reselections[tab, default: 0])
                            .opacity(tab == selectedTab ? 1 : 0)
                            .allowsHitTesting(tab == selectedTab)
                            .accessibilityHidden(tab != selectedTab)
                            .zIndex(tab == selectedTab ? 1 : 0)
                            .background {
                                if tab == selectedTab {
                                    Color.clear.onAppear { PerformanceDiagnostics.shared.tabViewLaidOut(id: tab.id) }
                                }
                            }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showFloatingBar {
                    Color.clear.frame(height: max(barHeight, measuredBarHeight) + 8)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottom) {
                if showFloatingBar {
                    floatingBar
                        .harborMotionAnchor(.tabBar)
                        .background {
                            GeometryReader { proxy in
                                Color.clear.preference(key: HarborBarHeight.self, value: proxy.size.height)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                        .padding(.bottom, 4)
                        .opacity(barHidden ? 0 : 1)
                        .allowsHitTesting(!obscured)
                        .accessibilityHidden(obscured)
                }
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .onPreferenceChange(HarborBarHeight.self) { height in
            if height > 0, measuredBarHeight != height { measuredBarHeight = height }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            let retained = HarborTabRetention.retained(opened: Set(opened.map(\.id)), selected: selectedTab.id,
                                                       recency: visitOrder.map(\.id))
            opened = Set(opened.filter { retained.contains($0.id) })
            paths = paths.filter { opened.contains($0.key) }
            visitOrder.removeAll { !opened.contains($0) }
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
        guard !obscured else { return }
        if tab == .settings {
            openSettings()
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
        withAnimation(tabAnimation) { selection = tab }
        PerformanceDiagnostics.shared.tabSelectionChanged(id: tab.id)
        appearance.feedback()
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
                    .foregroundStyle(tab == selectedTab ? Theme.textPrimary : Theme.textSecondary)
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
        HStack(spacing: 0) {
            ForEach(visibleTabs) { tab in
                let selected = selectedTab == tab
                Button { select(tab) } label: {
                    VStack(spacing: 4) {
                        ZStack {
                            Image(systemName: tab.icons.normal).opacity(selected ? 0 : 1)
                            Image(systemName: tab.icons.selected).opacity(selected ? 1 : 0)
                        }
                        .font(.system(size: appearance.iconSize, weight: .medium))
                        .scaleEffect(selected ? 1.05 : 1)
                        .accessibilityHidden(true)

                        if showsLabels {
                            Text(tabTitle(tab)).harborFont(.tab).lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                    .foregroundStyle(selected ? appearance.activeTint.color : appearance.inactiveTint.color)
                    .frame(maxWidth: .infinity, minHeight: barHeight)
                    .contentShape(Rectangle())
                    .animation(tabAnimation, value: selected)
                }
                .buttonStyle(HarborMotionButtonStyle())
                .accessibilityIdentifier("harbor.tab.\(tab.id)")
                .accessibilityLabel(tabTitle(tab))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: 540)
        .background { HarborFloatingSurface(radius: 27) }
    }
}
