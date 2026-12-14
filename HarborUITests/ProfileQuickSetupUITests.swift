import XCTest

final class ProfileQuickSetupUITests: XCTestCase {
    func testNewCinemaAndArabicAnimeProfilesUseDifferentSetup() {
        let cinema = launch(language: "en")
        createProfile(in: cinema, name: "Cinema")
        let ready = cinema.alerts["Your profile is ready!"]
        guard ready.waitForExistence(timeout: 8) else { XCTFail("Cinema welcome notice missing"); return }
        XCTAssertFalse(cinema.staticTexts["harbor.quickSetup.cinema"].exists)
        ready.buttons["Go to Settings"].tap()
        let cinemaProvider = cinema.descendants(matching: .any)["harbor.provider.card.cinemeta"].firstMatch
        XCTAssertTrue(cinemaProvider.waitForExistence(timeout: 8))
        XCTAssertFalse(cinema.buttons["harbor.tab.settings"].exists)
        cinema.terminate()

        let anime = launch(language: "ar")
        defer { anime.terminate() }
        let name = "أنمي Harbor"
        createProfile(in: anime, name: name, contentKind: "الأنمي")
        let welcome = anime.alerts["مرحبًا بك في عالم الأنمي"]
        guard welcome.waitForExistence(timeout: 8) else { XCTFail("Arabic anime welcome notice missing"); return }
        welcome.buttons["لاحقًا"].tap()
        XCTAssertTrue(anime.buttons["harbor.tab.home"].waitForExistence(timeout: 8))
        XCTAssertFalse(anime.staticTexts["harbor.quickSetup.anime"].exists)

        anime.terminate()
        anime.launchArguments.append("-HarborTestProfilePicker")
        anime.launch()
        let tile = anime.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "harbor.profiles.tile.", name
        )).firstMatch
        guard tile.waitForExistence(timeout: 8) else { XCTFail("Created anime profile missing"); return }
        tile.tap()
        let settings = anime.buttons["harbor.tab.settings"]
        guard settings.waitForExistence(timeout: 8), settings.isHittable else {
            XCTFail("Welcome notice should not block the next launch")
            return
        }
        XCTAssertFalse(welcome.exists)
        settings.tap()
        let sources = anime.buttons["harbor.settings.category.sources"]
        guard sources.waitForExistence(timeout: 5) else { XCTFail("Sources category missing"); return }
        sources.tap()
        anime.buttons["harbor.settings.section.content"].tap()
        let manualSetup = anime.buttons["harbor.profileExperience.openSetup"]
        guard manualSetup.waitForExistence(timeout: 6) else { XCTFail("Manual setup missing"); return }
        manualSetup.tap()
        let heading = anime.staticTexts["harbor.quickSetup.anime"]
        XCTAssertTrue(heading.waitForExistence(timeout: 8))
        XCTAssertEqual(heading.label, "إعداد ملف الأنمي")
        anime.buttons["harbor.quickSetup.custom"].tap()
        XCTAssertTrue(anime.descendants(matching: .any)["harbor.provider.card.tmdb"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(anime.descendants(matching: .any)["harbor.provider.card.cinemeta"].exists)
        XCTAssertFalse(anime.descendants(matching: .any)["harbor.provider.card.anilist"].exists)
        anime.buttons["harbor.quickSetup.later"].tap()
        XCTAssertTrue(manualSetup.waitForExistence(timeout: 6))
        XCTAssertFalse(heading.exists)
    }

    func testReadingProfileDoesNotPresentSetup() {
        let app = launch(language: "en")
        defer { app.terminate() }
        createProfile(in: app, name: "Reading", contentKind: "Manga and books")
        XCTAssertTrue(app.buttons["harbor.tab.home"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["harbor.profiles.title"].exists)
        XCTAssertFalse(app.alerts["Your profile is ready!"].exists)
        XCTAssertFalse(app.buttons["harbor.quickSetup.recommended"].exists)
    }

    func testReturningFromBackgroundKeepsTabAndColdLaunchShowsProfilePicker() {
        let app = launch(language: "en")
        defer { app.terminate() }
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "harbor.profiles.tile.")).firstMatch
        guard tile.waitForExistence(timeout: 8) else { XCTFail("Cold launch should show the picker"); return }
        tile.tap()

        let library = app.buttons["harbor.tab.library"]
        guard library.waitForExistence(timeout: 8) else { XCTFail("Tab bar missing"); return }
        library.tap()
        XCTAssertTrue(library.isSelected)

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        XCTAssertTrue(library.isSelected)
        XCTAssertFalse(tile.exists)

        app.terminate()
        app.launch()
        XCTAssertTrue(tile.waitForExistence(timeout: 8))
        XCTAssertFalse(library.exists)
    }

    func testProfileMenuEditsInPlaceAndCancelKeepsProfile() {
        let app = launch(language: "en")
        defer { app.terminate() }
        createProfile(in: app, name: "Original", contentKind: "Manga and books")
        let profileButton = app.buttons["harbor.profiles.open"].firstMatch
        guard profileButton.waitForExistence(timeout: 8) else { XCTFail("Profile menu unavailable"); return }
        profileButton.tap()
        let tile = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "harbor.profiles.tile.", "Original"
        )).firstMatch
        guard tile.waitForExistence(timeout: 6) else { XCTFail("Original profile missing"); return }
        let profileID = tile.identifier
        tile.press(forDuration: 1)
        let edit = app.buttons["Edit profile"].firstMatch
        let delete = app.buttons["Delete profile"].firstMatch
        guard edit.waitForExistence(timeout: 6) else { XCTFail("Edit action missing"); return }
        XCTAssertTrue(delete.exists)
        XCTAssertFalse(app.buttons["Open quick setup"].exists)
        edit.tap()
        let name = app.textFields["harbor.profiles.name"]
        guard name.waitForExistence(timeout: 5) else { XCTFail("Editor missing"); return }
        XCTAssertFalse(app.buttons["harbor.profiles.contentKind"].exists)
        name.tap()
        name.typeText(" renamed")
        app.buttons["harbor.profiles.save"].tap()
        let renamed = app.buttons[profileID]
        guard renamed.waitForExistence(timeout: 6) else { XCTFail("Edited profile changed identity"); return }
        XCTAssertTrue(renamed.label.contains("renamed"))
        let deletionTitle = "Delete \(renamed.label)?"
        renamed.press(forDuration: 1)
        guard delete.waitForExistence(timeout: 6) else { XCTFail("Delete action missing"); return }
        delete.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        guard cancel.waitForExistence(timeout: 6) else { XCTFail("Delete confirmation missing"); return }
        XCTAssertTrue(app.staticTexts[deletionTitle].exists)
        cancel.tap()
        XCTAssertTrue(renamed.waitForExistence(timeout: 5))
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
        for index in 2...5 {
            if index > 2 {
                let profileButton = app.buttons["harbor.profiles.open"].firstMatch
                guard profileButton.waitForExistence(timeout: 6) else { XCTFail("Profile picker entry missing"); return }
                profileButton.tap()
            }
            createProfile(in: app, name: "Reading \(index)", contentKind: "Manga and books")
        }
        let profileButton = app.buttons["harbor.profiles.open"].firstMatch
        guard profileButton.waitForExistence(timeout: 6) else { XCTFail("Profile picker entry missing"); return }
        profileButton.tap()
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