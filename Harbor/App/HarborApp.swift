import SwiftUI
import UIKit

final class HarborAppDelegate: NSObject, UIApplicationDelegate {
    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        PerformanceDiagnostics.shared.noteMemoryWarning()
        Task { await ArtworkLoader.shared.purgeMemory() }
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AnalyticsService.shared.configure()
        PerformanceDiagnostics.shared.activate()
        return true
    }
}

@main
struct HarborApp: App {
    @UIApplicationDelegateAdaptor(HarborAppDelegate.self) private var appDelegate

    @AppStorage(HarborTypography.preferenceKey) private var fontName = ""
    @AppStorage(HarborLanguage.preferenceKey) private var language: HarborLanguage = .system

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let route = HarborFixture.route {
                    HarborFixtureView(route: route)
                } else {
                    RootView()
                }
                #else
                RootView()
                #endif
            }
                .environment(\.locale, language.locale)
                .environment(\.layoutDirection, language.layoutDirection)
                .background(HarborKeyboardDismissal().allowsHitTesting(false))
                .modifier(HarborLaunchOverlay())
                .environment(\.harborFontName, HarborTypography.usableName(fontName))
                .preferredColorScheme(.dark)
        }
    }
}
