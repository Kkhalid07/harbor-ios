import XCTest

final class PerformanceNavigationUITests: XCTestCase {
    func testSettingsReturnControlRestoresHomeAndTabBar() {
        let app = XCUIApplication()
        app.launchArguments = ["-HarborUITestSignedIn"]
        app.launch()

        let settingsTab = app.buttons["harbor.tab.settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 12))
        settingsTab.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["harbor.settings.header"].waitForExistence(timeout: 5)
        )
        // The floating tab bar is replaced by the glass return control.
        let tabGone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: app.buttons["harbor.tab.home"]
        )
        XCTAssertEqual(XCTWaiter.wait(for: [tabGone], timeout: 5), .completed)

        let back = app.buttons["harbor.settings.return.home"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        capture("Settings-Glass-Return", app: app)

        back.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["harbor.home.wordmark"].waitForExistence(timeout: 5)
        )
        XCTAssertTrue(app.buttons["harbor.tab.home"].waitForExistence(timeout: 5))
    }

    func testPerformanceDiagnosticsScreenIsReachableFromSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", "ar"]
        app.launch()

        let settingsTab = app.buttons["harbor.tab.settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 12))
        settingsTab.tap()

        let link = app.descendants(matching: .any)["harbor.settings.performanceDiagnostics"]
        for _ in 0..<8 where !link.exists {
            app.swipeUp()
        }
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["harbor.diagnostics.performance"].waitForExistence(timeout: 5)
        )
        capture("Performance-Diagnostics", app: app)
    }

    func testProfilePickerShowsAddProfileWithoutAnAccountPrompt() {
        let app = XCUIApplication()
        app.launchArguments = ["-HarborUITestSignedIn", "-HarborTestProfilePicker", "-harbor.language", "en"]
        app.launch()

        XCTAssertTrue(app.buttons["harbor.profiles.add"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["Who is watching?"].exists)
        XCTAssertFalse(app.textFields["Email"].exists)
        XCTAssertFalse(app.secureTextFields["Password"].exists)
        capture("Profile-Picker", app: app)
    }

    func testCinemaAndAnimeHomeRenderDistinctScreens() {
        let cinema = XCUIApplication()
        cinema.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", "en"]
        cinema.launch()
        XCTAssertTrue(
            cinema.descendants(matching: .any)["harbor.home.cinema"].waitForExistence(timeout: 15)
        )
        XCTAssertFalse(cinema.descendants(matching: .any)["harbor.home.anime"].exists)
        capture("Cinema-Home", app: cinema)
        cinema.terminate()

        let anime = XCUIApplication()
        anime.launchArguments = [
            "-HarborUITestSignedIn", "-HarborUITestAnimeProfile", "-harbor.language", "en"
        ]
        anime.launch()
        XCTAssertTrue(
            anime.descendants(matching: .any)["harbor.home.anime"].waitForExistence(timeout: 15)
        )
        capture("Anime-Home", app: anime)
    }

    func testCreateProfileAndAvatarEntryScreens() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-HarborUITestSignedIn", "-HarborTestProfilePicker", "-harbor.language", "en"
        ]
        app.launch()

        let add = app.buttons["harbor.profiles.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 12))
        add.tap()

        let name = app.textFields["harbor.profiles.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Anime")
        capture("Create-Profile", app: app)

        let avatar = app.textFields["harbor.profiles.avatarLink"]
        for _ in 0..<6 where !avatar.exists { app.swipeUp() }
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        avatar.tap()
        avatar.typeText("https://example.invalid/avatar.png")
        capture("Profile-Avatar-Entry", app: app)
    }

    func testMetadataProvidersAndPlaybackDiagnosticsScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", "en"]
        app.launch()

        let settingsTab = app.buttons["harbor.tab.settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 12))
        settingsTab.tap()

        let metadata = app.descendants(matching: .any)["harbor.settings.metadataProviders"]
        for _ in 0..<10 where !metadata.exists { app.swipeUp() }
        XCTAssertTrue(metadata.waitForExistence(timeout: 5))
        metadata.tap()
        capture("Metadata-Providers", app: app)
        app.terminate()

        let diagnosticsApp = XCUIApplication()
        diagnosticsApp.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", "en"]
        diagnosticsApp.launch()
        let settings = diagnosticsApp.buttons["harbor.tab.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()

        let playback = diagnosticsApp.descendants(matching: .any)["harbor.settings.playbackDiagnostics"]
        for _ in 0..<10 where !playback.exists { diagnosticsApp.swipeUp() }
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        playback.tap()
        capture("Playback-Diagnostics", app: diagnosticsApp)
    }

    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Harbor-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
