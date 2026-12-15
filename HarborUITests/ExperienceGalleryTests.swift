import UIKit
import XCTest

final class ExperienceGalleryTests: XCTestCase {
    func testSignedInColdStartOffersProfileChoice() {
        let app = XCUIApplication()
        app.launchEnvironment["HARBOR_UI_PROFILE_SUITE"] = "HarborUI.\(UUID().uuidString)"
        app.launchArguments = ["-HarborUITestSignedIn", "-HarborTestProfilePicker", "-HarborNavigationData"]
        app.launch()
        defer { app.terminate() }
        let chooser = app.staticTexts["harbor.profiles.title"]
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "harbor.profiles.tile."))
        guard wait(chooser), wait(tiles.firstMatch) else { return }
        XCTAssertEqual(tiles.count, 1)
        XCTAssertFalse(app.buttons["harbor.profiles.manage"].exists)
        capture("Cold-Start-Single-Profile", app)

        tiles.firstMatch.tap()
        guard wait(app.buttons["harbor.tab.home"]) else { return }
        XCTAssertFalse(chooser.exists)
        XCUIDevice.shared.press(.home)
        app.activate()
        guard wait(app.buttons["harbor.tab.home"]) else { return }
        XCTAssertFalse(chooser.exists)

        app.terminate()
        app.launch()
        XCTAssertTrue(chooser.waitForExistence(timeout: 12))
        XCTAssertEqual(tiles.count, 1)
    }

    func testEnglishExperienceGallery() { captureGallery(language: "en") }
    func testArabicExperienceGallery() { captureGallery(language: "ar") }

    func testLegacyNavigationGallery() {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        defer { app.terminate() }
        for language in ["en", "ar"] {
            launch(app, language: language)
            guard wait(app.buttons["harbor.tab.home"]), wait(app.buttons["harbor.tab.series"]) else { return }
            capture("\(language)-Navigation-\(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)", app)
        }
    }

    func testKeyboardDismissesOutsideLoginField() {
        let app = XCUIApplication()
        launch(app, language: "en", signedIn: false)
        defer { app.terminate() }
        let email = app.textFields.firstMatch
        guard wait(email) else { return }
        email.tap()
        guard wait(app.keyboards.firstMatch) else { return }
        let heading = element("harbor.login.heading", in: app)
        guard wait(heading) else { return }
        heading.tap()
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch
        )
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 6), .completed)
    }

    private func captureGallery(language: String) {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }

        launch(app, language: language, signedIn: false)
        guard wait(app.textFields.firstMatch), wait(app.secureTextFields.firstMatch) else { return }
        capture("\(language)-Login", app)

        launch(app, language: language)
        guard wait(app.buttons["harbor.tab.home"]) else { return }
        let home = app.buttons["harbor.tab.home"]
        let settings = app.buttons["harbor.tab.settings"]
        guard wait(settings) else { return }
        if language == "ar" {
            XCTAssertGreaterThan(home.frame.midX, settings.frame.midX)
        } else {
            XCTAssertLessThan(home.frame.midX, settings.frame.midX)
        }
        XCTAssertLessThanOrEqual(home.frame.maxY, app.windows.firstMatch.frame.maxY)
        capture("\(language)-Home-Navigation", app)
        let profiles = app.buttons["harbor.profiles.open"]
        guard wait(profiles) else { return }
        profiles.tap()
        guard wait(app.buttons["harbor.profiles.add"]) else { return }
        capture("\(language)-Profiles", app)
        app.buttons[language == "ar" ? "إغلاق" : "Close"].tap()
        guard wait(profiles), wait(settings) else { return }
        XCTAssertFalse(app.staticTexts["harbor.profiles.title"].exists)
        capture("\(language)-Home-After-Profile-Return", app)
        launch(app, language: language, fixture: "splash")
        guard wait(element("harbor.launch.artwork", in: app)) else { return }
        capture("\(language)-Launch", app)
        launch(app, language: language)
        for tab in ["movies", "series"] {
            let button = app.buttons["harbor.tab.\(tab)"]
            guard wait(button) else { return }
            button.tap()
            XCTAssertTrue(button.isSelected)
            capture("\(language)-\(tab)-Tab", app)
        }
        app.buttons["harbor.tab.discover"].tap()
        guard wait(element("harbor.discover.header", in: app)) else { return }
        capture("\(language)-Discover", app)
        let search = app.textFields.firstMatch
        let libraryTab = app.buttons["harbor.tab.library"]
        guard wait(search) else { return }
        search.tap()
        guard wait(app.keyboards.firstMatch) else { return }
        let barHiddenByKeyboard = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: libraryTab
        )
        XCTAssertEqual(XCTWaiter.wait(for: [barHiddenByKeyboard], timeout: 5), .completed)
        capture("\(language)-Search", app)
        element("harbor.discover.header", in: app).tap()
        guard wait(libraryTab) else { return }
        libraryTab.tap()
        guard wait(element("harbor.library.header", in: app)) else { return }
        capture("\(language)-Library", app)
        app.buttons["harbor.tab.settings"].tap()
        guard wait(element("harbor.settings.header", in: app)) else { return }
        capture("\(language)-Settings", app)
        let settingsBack = app.buttons["harbor.settings.close"]
        guard wait(settingsBack) else { return }
        settingsBack.tap()
        guard wait(libraryTab) else { return }
        XCTAssertTrue(libraryTab.isSelected)
        capture("\(language)-Library-After-Settings-Return", app)

        for (route, marker) in [
            ("movie", "harbor.detail.banner"),
            ("series", "harbor.detail.banner"),
            ("streams", "harbor.streams.header")
        ] {
            launch(app, language: language, fixture: route)
            guard wait(element(marker, in: app)) else { return }
            capture("\(language)-\(route)", app)
            if route == "series" {
                app.swipeUp()
                capture("\(language)-Episodes", app)
            }
        }

        launch(app, language: language, fixture: "player")
        let options = app.buttons["harbor.player.options"]
        guard wait(options, timeout: 35) else { return }
        let window = app.windows.firstMatch
        let landscape = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in window.frame.width > window.frame.height },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 10), .completed)
        captureLandscape("\(language)-Player-Controls-Landscape", window: window)
        let surface = element("harbor.player.control_surface", in: app)
        guard wait(surface) else { return }
        surface.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45)).tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: options)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 8), .completed)
        captureLandscape("\(language)-Player-Fullscreen", window: window)
        surface.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45)).tap()
        guard wait(options) else { return }
        options.tap()
        let audio = element("harbor.player.audio.heading", in: app)
        for _ in 0..<4 where !audio.isHittable { app.swipeUp() }
        XCTAssertTrue(audio.exists)
        capture("\(language)-Audio", app)
        guard wait(app.buttons["harbor.player.options.close"]) else { return }
        app.buttons["harbor.player.options.close"].tap()

        let subtitles = app.buttons["harbor.player.subtitles"]
        guard wait(subtitles) else { return }
        subtitles.tap()
        guard wait(element("harbor.player.subtitles.heading", in: app)) else { return }
        XCTAssertTrue(app.buttons["harbor.player.subtitleSearch"].exists)
        XCTAssertTrue(app.buttons["harbor.player.subtitleImport"].exists)
        captureLandscape("\(language)-Subtitle-Selection", window: window)
        app.buttons["harbor.player.subtitleTiming"].tap()
        captureLandscape("\(language)-Subtitle-Timing", window: window)
        app.buttons["harbor.player.subtitleAppearance"].tap()
        guard wait(element("harbor.player.appearance.heading", in: app)) else { return }
        captureLandscape("\(language)-Subtitle-Appearance", window: window)
        app.buttons["harbor.player.subtitles.close"].tap()
        let close = app.buttons["harbor.player.close"]
        guard wait(close) else { return }
        close.tap()
        guard wait(app.buttons["harbor.fixture.openPlayer"]) else { return }
        let portrait = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in window.frame.height > window.frame.width },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [portrait], timeout: 10), .completed)
        capture("\(language)-Player-Returned-Portrait", app)
    }

    private func launch(_ app: XCUIApplication, language: String, fixture: String? = nil, signedIn: Bool = true) {
        app.terminate()
        app.launchArguments = ["-HarborDesignGallery", "-harbor.language", language]
        if signedIn { app.launchArguments.append("-HarborUITestSignedIn") }
        if let fixture { app.launchArguments += ["-HarborFixture", fixture] }
        app.launch()
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func wait(_ element: XCUIElement, timeout: TimeInterval = 12) -> Bool {
        let found = element.waitForExistence(timeout: timeout)
        XCTAssertTrue(found, "Missing \(element)")
        return found
    }

    private func captureLandscape(_ title: String, window: XCUIElement) {
        var stableScreen: XCUIScreenshot?
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline {
            if window.frame.width > window.frame.height {
                let shot = XCUIScreen.main.screenshot()
                if shot.image.size.width > shot.image.size.height {
                    stableScreen = shot
                    break
                }
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertNotNil(stableScreen, "Landscape screen did not settle for \(title)")
        if let stableScreen { attach(title, screenshot: stableScreen) }
    }

    private func capture(_ title: String, _ app: XCUIApplication) {
        attach(title, screenshot: app.screenshot())
    }

    private func attach(_ title: String, screenshot: XCUIScreenshot) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "Harbor-\(title)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
