import XCTest

final class PerformanceNavigationUITests: XCTestCase {
    func testTabVisibilityWithEmptyAndPopulatedCatalogs() {
        var measurements: [String] = []
        for anime in [false, true] {
            for empty in [true, false] {
                let app = XCUIApplication()
                app.launchArguments = ["-HarborUITestSignedIn", "-HarborNavigationData", "-harbor.language", "en"]
                if anime { app.launchArguments.append("-HarborUITestAnimeProfile") }
                if empty { app.launchArguments.append("-HarborNavigationEmpty") }
                app.launch()
                let home = app.descendants(matching: .any)[anime ? "harbor.home.anime" : "harbor.home.cinema"].firstMatch
                XCTAssertTrue(home.waitForExistence(timeout: 12))
                if !empty {
                    let title = anime ? "Harbor Anime 1.1" : "Harbor Cinema 1.1"
                    XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 5))
                }
                let movies = navigationButton("movies", app: app)
                let back = navigationButton("home", app: app)
                for _ in 0..<3 {
                    let start = ProcessInfo.processInfo.systemUptime
                    movies.tap()
                    XCTAssertTrue(app.descendants(matching: .any)["harbor.browser.movie"].firstMatch.waitForExistence(timeout: 5))
                    measurements.append("anime=\(anime) empty=\(empty) movie tab visible: \(ProcessInfo.processInfo.systemUptime - start) s")
                    back.tap()
                    XCTAssertTrue(home.waitForExistence(timeout: 5))
                }
                app.terminate()
            }
        }
        let attachment = XCTAttachment(string: measurements.joined(separator: "\n"))
        attachment.name = "Navigation visibility (includes XCTest input and accessibility observation)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSettingsReturnControlRestoresHomeAndTabBar() {
        let app = XCUIApplication()
        app.launchArguments = ["-HarborUITestSignedIn"]
        app.launch()

        let settingsTab = navigationButton("settings", app: app)
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 12))
        settingsTab.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["harbor.settings.header"].waitForExistence(timeout: 5)
        )
        // The floating tab bar is replaced by the glass return control on
        // compact layouts; the pad sidebar stays visible and selected.
        if !app.buttons["harbor.sidebar.home"].exists {
            let tabGone = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"),
                object: app.buttons["harbor.tab.home"]
            )
            XCTAssertEqual(XCTWaiter.wait(for: [tabGone], timeout: 5), .completed)
        }

        let back = app.buttons["harbor.settings.return.home"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(back.isHittable)
        capture("Settings-Glass-Return", app: app)

        back.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["harbor.home.wordmark"].waitForExistence(timeout: 5)
        )
        let restoredHome = navigationButton("home", app: app)
        XCTAssertTrue(restoredHome.waitForExistence(timeout: 5))
        XCTAssertTrue(restoredHome.isSelected)
        XCTAssertTrue(navigationButton("settings", app: app).exists)
    }

    func testPerformanceDiagnosticsScreenIsReachableFromSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", "ar"]
        app.launch()

        let settingsTab = navigationButton("settings", app: app)
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 12))
        settingsTab.tap()

        openSection("diagnostics", app: app)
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
        let title = app.staticTexts["harbor.profiles.title"]
        XCTAssertTrue(title.exists)
        XCTAssertEqual(title.label, "Who is watching?")
        XCTAssertTrue(app.buttons["harbor.profiles.manage"].exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "harbor.profiles.tile.")).firstMatch.exists)
        XCTAssertFalse(app.textFields["Email"].exists)
        XCTAssertFalse(app.secureTextFields["Password"].exists)
        capture("Profile-Picker", app: app)
    }

    func testPopulatedAnimeShowsTitlesInAllBrowsingTabs() {
        for language in ["ar", "en"] {
            let app = XCUIApplication()
            app.launchArguments = ["-HarborUITestSignedIn", "-HarborUITestAnimeProfile",
                                   "-HarborNavigationData", "-harbor.language", language]
            app.launch()
            defer { app.terminate() }
            guard app.staticTexts["Harbor Anime 1.1"].firstMatch.waitForExistence(timeout: 12) else {
                XCTFail("Anime home is missing its featured title (\(language))")
                return
            }
            capture("\(language)-Anime-Home-Populated", app: app)
            for (tab, cardID) in [("discover", nil), ("movies", "harbor.browser.card.movie.navigation-0-0"),
                                  ("series", "harbor.browser.card.series.navigation-1-0")] {
                let tabButton = navigationButton(tab, app: app)
                guard tabButton.isHittable else {
                    XCTFail("Missing navigation button for \(tab) (\(language))")
                    return
                }
                tabButton.tap()
                let card = cardID.map { app.buttons[$0].firstMatch }
                    ?? app.staticTexts["Harbor Anime 1.1"].firstMatch
                guard card.waitForExistence(timeout: 6) else {
                    XCTFail("Anime title is not visible in \(tab) (\(language))")
                    return
                }
                capture("\(language)-Anime-\(tab)", app: app)
                if tab == "series" {
                    guard card.isHittable else {
                        XCTFail("The series card could not be opened (\(language))")
                        return
                    }
                    card.tap()
                    let detail = app.descendants(matching: .any)["harbor.detail.content"].firstMatch
                    XCTAssertTrue(detail.waitForExistence(timeout: 6))
                    let episode = app.buttons["harbor.detail.episode.navigation-1-0:1:1"]
                    for _ in 0..<5 where !episode.isHittable { app.swipeUp() }
                    XCTAssertTrue(episode.isHittable)
                    if episode.isHittable { capture("\(language)-Anime-Details-Episodes", app: app) }
                }
            }
        }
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

    func testAnimeCatalogRegionPersistsWhenInterfaceLanguageChanges() throws {
        func openRegion(in app: XCUIApplication, language: String) -> XCUIElement {
            app.launchArguments = ["-HarborUITestSignedIn", "-HarborUITestAnimeProfile",
                                   "-HarborNavigationData", "-harbor.language", language]
            app.launch()
            let settings = navigationButton("settings", app: app)
            XCTAssertTrue(settings.waitForExistence(timeout: 12))
            settings.tap()
            openSection("metadata", app: app)
            let picker = app.descendants(matching: .any)["harbor.settings.catalogRegion"].firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            return picker
        }

        let app = XCUIApplication()
        let englishPicker = openRegion(in: app, language: "en")
        let original = try XCTUnwrap(englishPicker.value as? String)
        let selected = original == "JP" ? "CA" : "JP"
        englishPicker.tap()
        let option = app.buttons[selected].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 4))
        option.tap()
        XCTAssertEqual(englishPicker.value as? String, selected)
        app.terminate()

        let arabicPicker = openRegion(in: app, language: "ar")
        XCTAssertEqual(arabicPicker.value as? String, selected)
        arabicPicker.tap()
        let previousOption = app.buttons[original].firstMatch
        XCTAssertTrue(previousOption.waitForExistence(timeout: 4))
        previousOption.tap()
    }

    func testMetadataProvidersAndPlaybackDiagnosticsScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", "en"]
        app.launch()

        let settingsTab = navigationButton("settings", app: app)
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
        let settings = navigationButton("settings", app: diagnosticsApp)
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()

        openSection("diagnostics", app: diagnosticsApp)
        let playback = diagnosticsApp.descendants(matching: .any)["harbor.settings.playbackDiagnostics"]
        for _ in 0..<10 where !playback.exists { diagnosticsApp.swipeUp() }
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        playback.tap()
        capture("Playback-Diagnostics", app: diagnosticsApp)
    }

    /// Resolves a tab control for the current idiom: the compact floating bar
    /// on iPhone or the sidebar on iPad.
    func testSettingsSectionsGallery() {
        for language in ["ar", "en"] {
            let app = XCUIApplication()
            app.launchArguments = ["-HarborUITestSignedIn", "-harbor.language", language]
            app.launch()
            let settings = navigationButton("settings", app: app)
            XCTAssertTrue(settings.waitForExistence(timeout: 12))
            settings.tap()
            XCTAssertTrue(app.descendants(matching: .any)["harbor.settings.header"].waitForExistence(timeout: 5))
            capture("\(language)-Settings-Index", app: app)
            for category in ["account", "addons", "player", "subtitles", "appearance", "metadata",
                             "debrid", "storage", "privacy", "diagnostics", "about"] {
                openSection(category, app: app)
                let nav = app.navigationBars.firstMatch
                XCTAssertTrue(nav.waitForExistence(timeout: 5), category)
                capture("\(language)-Settings-\(category)", app: app)
                let back = nav.buttons.firstMatch
                XCTAssertTrue(back.exists, category)
                back.tap()
                XCTAssertTrue(app.descendants(matching: .any)["harbor.settings.header"].waitForExistence(timeout: 5))
            }
            app.terminate()
        }
    }

    private func openSection(_ id: String, app: XCUIApplication) {
        let identifier = id == "metadata" ? "harbor.settings.metadataProviders" : "harbor.settings.section." + id
        let link = app.descendants(matching: .any)[identifier].firstMatch
        for _ in 0..<8 where !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.isHittable, identifier)
        if link.isHittable { link.tap() }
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
