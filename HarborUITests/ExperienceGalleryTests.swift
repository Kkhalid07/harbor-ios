import XCTest

final class ExperienceGalleryTests: XCTestCase {
    func testEnglishExperienceGallery() { captureGallery(language: "en") }
    func testArabicExperienceGallery() { captureGallery(language: "ar") }

    private func captureGallery(language: String) {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        defer {
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }

        launch(app, language: language)
        guard wait(app.buttons["harbor.tab.home"]) else { return }
        capture("\(language)-Home", app)
        app.buttons["harbor.tab.discover"].tap()
        guard wait(element("harbor.discover.header", in: app)) else { return }
        capture("\(language)-Discover", app)
        let search = app.textFields.firstMatch
        if wait(search) {
            search.tap()
            capture("\(language)-Search", app)
        }
        app.buttons["harbor.tab.library"].tap()
        guard wait(element("harbor.library.header", in: app)) else { return }
        capture("\(language)-Library", app)
        app.buttons["harbor.tab.settings"].tap()
        guard wait(element("harbor.settings.header", in: app)) else { return }
        capture("\(language)-Settings", app)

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
        capture("\(language)-Player-Portrait", app)
        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let landscape = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in window.frame.width > window.frame.height },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 10), .completed)
        capture("\(language)-Player-Controls-Landscape", app)
        let surface = element("harbor.player.control_surface", in: app)
        surface.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45)).tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: options)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 8), .completed)
        capture("\(language)-Player-Fullscreen", app)
        surface.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45)).tap()
        guard wait(options) else { return }
        XCUIDevice.shared.orientation = .portrait
        options.tap()
        for (identifier, name) in [
            ("harbor.player.audio.heading", "Audio"),
            ("harbor.player.subtitles.heading", "Subtitle-Selection"),
            ("harbor.player.appearance.heading", "Subtitle-Appearance")
        ] {
            let heading = element(identifier, in: app)
            for _ in 0..<6 where !heading.isHittable { app.swipeUp() }
            XCTAssertTrue(heading.exists, identifier)
            capture("\(language)-\(name)", app)
        }
    }

    private func launch(_ app: XCUIApplication, language: String, fixture: String? = nil) {
        app.terminate()
        app.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", language]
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

    private func capture(_ title: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Harbor-\(title)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
