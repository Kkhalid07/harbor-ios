import XCTest

final class ProfileQuickSetupUITests: XCTestCase {
    func testNewCinemaAndArabicAnimeProfilesUseDifferentSetup() {
        let cinema = launch(language: "en")
        createProfile(in: cinema, name: "Cinema \(UUID().uuidString.prefix(6))")
        XCTAssertTrue(cinema.staticTexts["harbor.quickSetup.cinema"].waitForExistence(timeout: 8))
        cinema.buttons["harbor.quickSetup.recommended"].tap()
        XCTAssertTrue(cinema.buttons["harbor.profiles.add"].waitForExistence(timeout: 6))
        XCTAssertFalse(cinema.staticTexts["harbor.quickSetup.cinema"].exists)
        cinema.terminate()

        let arabicAnime = launch(language: "ar")
        let name = "أنمي \(UUID().uuidString.prefix(6))"
        createProfile(in: arabicAnime, name: name, contentKind: "الأنمي")
        let heading = arabicAnime.staticTexts["harbor.quickSetup.anime"]
        XCTAssertTrue(heading.waitForExistence(timeout: 8))
        XCTAssertEqual(heading.label, "إعداد ملف الأنمي")
        arabicAnime.buttons["harbor.quickSetup.custom"].tap()
        XCTAssertTrue(arabicAnime.descendants(matching: .any)["harbor.provider.card.tmdb"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(arabicAnime.descendants(matching: .any)["harbor.provider.card.cinemeta"].exists)
        XCTAssertFalse(arabicAnime.descendants(matching: .any)["harbor.provider.card.anilist"].exists)
        arabicAnime.buttons["harbor.quickSetup.later"].tap()
        XCTAssertTrue(arabicAnime.buttons["harbor.profiles.add"].waitForExistence(timeout: 6))
        let tile = arabicAnime.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "harbor.profiles.tile.", name
        )).firstMatch
        for _ in 0..<6 where !tile.isHittable { arabicAnime.swipeUp() }
        XCTAssertTrue(tile.isHittable)
        tile.press(forDuration: 1.0)
        let reopen = arabicAnime.buttons["فتح الإعداد السريع"].firstMatch
        XCTAssertTrue(reopen.waitForExistence(timeout: 5))
        reopen.tap()
        XCTAssertTrue(heading.waitForExistence(timeout: 6))
        arabicAnime.buttons["harbor.quickSetup.recommended"].tap()
        XCTAssertTrue(arabicAnime.buttons["harbor.profiles.add"].waitForExistence(timeout: 6))
        XCTAssertFalse(heading.exists)
    }

    func testReadingProfileDoesNotPresentSetup() {
        let app = launch(language: "en")
        createProfile(in: app, name: "Reading \(UUID().uuidString.prefix(6))", contentKind: "Manga and books")
        XCTAssertTrue(app.buttons["harbor.profiles.add"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["harbor.quickSetup.recommended"].exists)
    }

    private func launch(language: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-HarborUITestSignedIn", "-HarborNavigationData", "-harbor.language", language]
        app.launch()
        let profiles = app.buttons["harbor.profiles.open"]
        XCTAssertTrue(profiles.waitForExistence(timeout: 12))
        profiles.tap()
        return app
    }

    private func createProfile(in app: XCUIApplication, name: String, contentKind: String? = nil) {
        let add = app.buttons["harbor.profiles.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 6))
        for _ in 0..<8 where !add.isHittable { app.swipeUp() }
        XCTAssertTrue(add.isHittable)
        add.tap()
        let nameField = app.textFields["harbor.profiles.name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 6))
        nameField.tap()
        nameField.typeText(name)
        if let contentKind {
            let picker = app.descendants(matching: .any)["harbor.profiles.contentKind"].firstMatch
            XCTAssertTrue(picker.exists)
            picker.tap()
            let option = app.buttons[contentKind].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
        }
        app.buttons["harbor.profiles.save"].tap()
    }
}