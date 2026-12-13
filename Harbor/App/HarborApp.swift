import SwiftUI
import UIKit

final class HarborAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AnalyticsService.shared.configure()
        return true
    }
}

@main
struct HarborApp: App {
    @UIApplicationDelegateAdaptor(HarborAppDelegate.self) private var appDelegate

    @AppStorage(HarborLanguage.preferenceKey) private var language: HarborLanguage = .system

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.locale, language.locale)
                .environment(\.layoutDirection, language.layoutDirection)
                .preferredColorScheme(.dark)
        }
    }
}
