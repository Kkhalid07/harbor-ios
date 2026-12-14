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

    func testSixProfilesHideAddAndDeletingInSettingsRestoresIt() {
        let suite = "HarborUI.\(UUID().uuidString)"
        let app = XCUIApplication()
        app.launchEnvironment["HARBOR_UI_PROFILE_SUITE"] = suite
        app.launchArguments = ["-HarborUITestSignedIn", "-HarborTestProfilePicker",
                               "-HarborNavigationData", "-harbor.language", "en"]
        app.launch()
        defer { app.terminate() }

        let add = app.buttons["harbor.profiles.add"]
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "harbor.profiles.tile."))
        guard tiles.firstMatch.waitForExistence(timeout: 8) else { XCTFail("Profile chooser missing"); return }
        XCTAssertTrue(add.isHittable)
        assertAdd(add, follows: tiles.firstMatch, rtl: false)
        createProfile(in: app, name: "Reading 1", contentKind: "Manga and books")

        app.terminate()
        app.launchArguments = ["-HarborUITestSignedIn", "-HarborTestProfilePicker",
                               "-HarborNavigationData", "-harbor.language", "ar"]
        app.launch()
        let last = tiles.matching(NSPredicate(format: "label == %@", "Reading 1")).firstMatch
        guard last.waitForExistence(timeout: 8), add.waitForExistence(timeout: 5) else {
            XCTFail("Second profile and Add should both persist across launches")
            return
        }
        assertAdd(add, follows: last, rtl: true)

        app.terminate()
        app.launchArguments = ["-HarborUITestSignedIn", "-HarborTestProfilePicker",
                               "-HarborNavigationData", "-harbor.language", "en"]
        app.launch()
        for index in 2...5 { createProfile(in: app, name: "Reading \(index)", contentKind: "Manga and books") }
        let sixth = tiles.matching(NSPredicate(format: "label == %@", "Reading 5")).firstMatch
        for _ in 0..<5 where !sixth.isHittable { app.swipeUp() }
        XCTAssertTrue(sixth.isHittable)
        XCTAssertFalse(add.exists)

        let previous = tiles.matching(NSPredicate(format: "label == %@", "Reading 1")).firstMatch
        for _ in 0..<5 where !previous.isHittable { app.swipeDown() }
        guard previous.isHittable else { XCTFail("The first reading profile is not selectable"); return }
        previous.tap()
        let settings = app.buttons["harbor.tab.settings"]
        guard settings.waitForExistence(timeout: 8) else { XCTFail("Settings tab missing"); return }
        settings.tap()
        let account = app.buttons["harbor.settings.category.account"]
        guard account.waitForExistence(timeout: 5) else { XCTFail("Account settings missing"); return }
        account.tap()
        let manage = app.buttons["harbor.settings.manageProfiles"]
        guard manage.waitForExistence(timeout: 5) else { XCTFail("Manage profiles is missing"); return }
        manage.tap()
        for _ in 0..<5 where !sixth.isHittable { app.swipeUp() }
        guard sixth.isHittable else { XCTFail("Sixth profile missing"); return }
        sixth.press(forDuration: 1)
        let deleteMenu = app.buttons["Delete profile"].firstMatch
        guard deleteMenu.waitForExistence(timeout: 5) else { XCTFail("Delete action missing"); return }
        deleteMenu.tap()
        let deleteConfirmation = app.buttons["Delete profile"].firstMatch
        guard deleteConfirmation.waitForExistence(timeout: 5) else { XCTFail("Delete confirmation missing"); return }
        deleteConfirmation.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(sixth.exists)
    }

    private func assertAdd(_ add: XCUIElement, follows profile: XCUIElement, rtl: Bool) {
        if abs(add.frame.minY - profile.frame.minY) < 8 {
            if rtl { XCTAssertLessThan(add.frame.midX, profile.frame.midX) }
            else { XCTAssertGreaterThan(add.frame.midX, profile.frame.midX) }
        } else {
            XCTAssertGreaterThan(add.frame.minY, profile.frame.minY)
        }
    }

    private func launch(language: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["HARBOR_UI_PROFILE_SUITE"] = "HarborUI.\(UUID().uuidString)"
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
        guard add.isHittable else { XCTFail("Add Profile is not available"); return }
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