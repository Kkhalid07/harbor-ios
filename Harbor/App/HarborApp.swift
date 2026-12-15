import Foundation
import SwiftUI
import UIKit

final class HarborAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        HarborOrientation.supported(for: window?.windowScene)
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        PerformanceDiagnostics.shared.noteMemoryWarning()
        ProfileAvatar.purgeWarmImages()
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

    @AppStorage(HarborLanguage.preferenceKey) private var language: HarborLanguage = .system

    @AppStorage(HarborColorMode.key) private var colorMode: HarborColorMode = .dark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(HarborAppearance.key) private var appearanceData = Data()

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
                .environment(\.harborAppearance, HarborAppearance(data: appearanceData))
                .harborFont(.body)
                .environment(\.harborArabicFonts, HarborTypography.arabicFonts(for: language.resolved()))
                .preferredColorScheme(colorMode.scheme)
                .animation(HarborAppearance(data: appearanceData).animation(.button, enabled: !reduceMotion), value: colorMode)
                .onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification)) { notification in
                    if let scene = notification.object as? UIWindowScene {
                        HarborOrientation.requestCurrentPolicy(in: scene)
                    }
                }
        }
    }
}
