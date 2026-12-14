import XCTest

final class LaunchSmokeTests: XCTestCase {
    func testFreshLaunchShowsLoginScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-harbor.language", "en"]
        app.launch()

        let heading = app.staticTexts["harbor.login.heading"]
        guard heading.waitForExistence(timeout: 10) else {
            XCTFail("Cold launch did not reach the signed-out login screen")
            return
        }
        XCTAssertTrue(app.descendants(matching: .any)["harbor.login.wordmark"].firstMatch.exists)
        XCTAssertTrue(app.textFields["Email"].exists)
        XCTAssertTrue(app.secureTextFields["Password"].exists)
        XCTAssertTrue(app.buttons["Sign In"].exists)
        capture("Login", app: app)
    }

    func testSignedInDesignNavigationShowsPrimaryScreens() {
        let app = XCUIApplication()
        app.launchArguments.append("-HarborUITestSignedIn")
        app.launch()

        let homeTab = navigationButton("home", app: app)
        XCTAssertTrue(homeTab.waitForExistence(timeout: 10))
        XCTAssertTrue(homeTab.isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["harbor.home.wordmark"].exists)
        capture("Home", app: app)

        let discoverTab = navigationButton("discover", app: app)
        discoverTab.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["harbor.discover.header"].waitForExistence(timeout: 5)
        )
        XCTAssertTrue(discoverTab.isSelected)
        capture("Discover", app: app)

        let libraryTab = navigationButton("library", app: app)
        libraryTab.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["harbor.library.header"].waitForExistence(timeout: 5)
        )
        XCTAssertTrue(libraryTab.isSelected)
        capture("Library", app: app)

        let settingsTab = navigationButton("settings", app: app)
        settingsTab.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["harbor.settings.header"].waitForExistence(timeout: 5)
        )
        capture("Settings", app: app)

        XCTAssertFalse(settingsTab.exists)
        let back = app.navigationBars.firstMatch.buttons.firstMatch
        guard back.waitForExistence(timeout: 5), back.isHittable else {
            XCTFail("Settings should provide a native back button")
            return
        }
        back.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["harbor.library.header"].waitForExistence(timeout: 5)
        )
        let libraryAfterReturn = navigationButton("library", app: app)
        XCTAssertTrue(libraryAfterReturn.waitForExistence(timeout: 5))
        XCTAssertTrue(libraryAfterReturn.isSelected)
    }

    func testIPhoneRotationKeepsCompactNavigationHierarchy() {
        XCUIDevice.shared.orientation = .portrait
        addTeardownBlock {
            XCUIDevice.shared.orientation = .portrait
        }

        let app = XCUIApplication()
        app.launchArguments.append("-HarborUITestSignedIn")
        app.launch()

        XCTAssertTrue(app.buttons["harbor.tab.home"].waitForExistence(timeout: 10))

        XCUIDevice.shared.orientation = .landscapeLeft

        let window = app.windows.firstMatch
        let landscapeExpectation = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in window.frame.width > window.frame.height },
            object: nil
        )
        landscapeExpectation.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [landscapeExpectation], timeout: 3), .completed)
        XCTAssertGreaterThan(window.frame.height, window.frame.width)

        XCTAssertTrue(app.buttons["harbor.tab.home"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["harbor.sidebar.home"].exists)
    }

    func testLanguageChangesTabLabelsAndReadingOrder() {
        let app = XCUIApplication()
        app.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", "ar"]
        app.launch()

        let home = app.buttons["harbor.tab.home"]
        let settings = app.buttons["harbor.tab.settings"]
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        XCTAssertTrue(settings.exists)
        XCTAssertEqual(home.label, "الرئيسية")
        XCTAssertEqual(settings.label, "الإعدادات")
        XCTAssertGreaterThan(home.frame.midX, settings.frame.midX)
        capture("Arabic-Home", app: app)
        navigationButton("discover", app: app).tap()
        XCTAssertTrue(app.descendants(matching: .any)["harbor.discover.header"].waitForExistence(timeout: 5))
        capture("Arabic-Discover", app: app)
        navigationButton("library", app: app).tap()
        XCTAssertTrue(app.descendants(matching: .any)["harbor.library.header"].waitForExistence(timeout: 5))
        capture("Arabic-Library", app: app)
        settings.tap()
        XCTAssertTrue(app.descendants(matching: .any)["harbor.settings.header"].waitForExistence(timeout: 5))
        capture("Arabic-Settings", app: app)
        app.terminate()

        app.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", "en"]
        app.launch()
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        XCTAssertTrue(settings.exists)
        XCTAssertEqual(home.label, "Home")
        XCTAssertEqual(settings.label, "Settings")
        XCTAssertLessThan(home.frame.midX, settings.frame.midX)
    }

    private func navigationButton(_ name: String, app: XCUIApplication) -> XCUIElement {
        let compact = app.buttons["harbor.tab.\(name)"]
        if compact.waitForExistence(timeout: 2) { return compact }
        return app.buttons["harbor.sidebar.\(name)"]
    }

    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Harbor-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
