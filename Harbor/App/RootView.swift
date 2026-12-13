import SwiftUI
import UIKit

private enum HarborTab: String, CaseIterable, Identifiable {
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

private struct HarborTabActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var harborTabActive: Bool {
        get { self[HarborTabActiveKey.self] }
        set { self[HarborTabActiveKey.self] = newValue }
    }
}

struct RootView: View {
    @ObservedObject private var auth = AuthStore.shared
    @ObservedObject private var profiles = HarborProfiles.shared
    @Environment(\.locale) private var locale
    @State private var selection: HarborTab = .home
    @State private var selectedForSession = false

    var body: some View {
        if auth.isSignedIn && !selectedForSession && !skipsPickerForExistingTestFixtures {
            HarborProfilesSheet(onSelection: { selectedForSession = true })
        } else if auth.isSignedIn {
            HarborTabs(selection: $selection).id(profiles.activeID.uuidString + locale.identifier)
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

private struct HarborTabs: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @StateObject private var catalog = HomeViewModel()
    @Binding var selection: HarborTab
    @State private var opened: Set<HarborTab> = [.home]
    @Namespace private var indicator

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
                ForEach(HarborTab.allCases) { tab in
                    if opened.contains(tab) || tab == selection {
                        page(tab)
                            .environment(\.harborTabActive, tab == selection)
                            .opacity(tab == selection ? 1 : 0)
                            .allowsHitTesting(tab == selection)
                            .accessibilityHidden(tab != selection)
                            .zIndex(tab == selection ? 1 : 0)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !isPad { floatingBar }
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }

    @ViewBuilder
    private func page(_ tab: HarborTab) -> some View {
        switch tab {
        case .home:
            HomeView(catalog: catalog, onSearch: { select(.discover) }, onLibrary: { select(.library) })
        case .discover: SearchView()
        case .movies: HarborMediaBrowser(catalog: catalog, kind: .movie)
        case .series: HarborMediaBrowser(catalog: catalog, kind: .series)
        case .library: LibraryView()
        case .settings: SettingsView()
        }
    }

    private func select(_ tab: HarborTab) {
        guard selection != tab else { return }
        opened.insert(selection)
        opened.insert(tab)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            selection = tab
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HarborWordmark(compact: true)
                    .padding(.vertical, 20)
                    .padding(.horizontal, 14)
                ForEach(HarborTab.allCases) { tab in
                    Button {
                        select(tab)
                    } label: {
                        Label(tab.title, systemImage: tab == selection ? tab.icons.selected : tab.icons.normal)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: Theme.touchTarget, alignment: .leading)
                            .padding(.horizontal, 14)
                            .background(tab == selection ? Theme.surfaceSelected : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(tab == selection ? .white : Theme.textSecondary)
                    .accessibilityIdentifier("harbor.sidebar.\(tab.id)")
                    .accessibilityAddTraits(tab == selection ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(width: 218)
        .background(Theme.surface)
    }

    private var floatingBar: some View {
        Group {
            if #available(iOS 26.0, *), !reduceTransparency {
                GlassEffectContainer(spacing: 0) {
                    tabButtons.glassEffect(.regular, in: Capsule())
                }
            } else {
                tabButtons.background {
                    if reduceTransparency {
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
            ForEach(HarborTab.allCases) { tab in
                Button {
                    select(tab)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: selection == tab ? tab.icons.selected : tab.icons.normal)
                            .font(.system(size: 17, weight: .semibold))
                        Text(tab.title)
                            .font(.caption2.weight(.semibold))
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
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(4)
    }
}
