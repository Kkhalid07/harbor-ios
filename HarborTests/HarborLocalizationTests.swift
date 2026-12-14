import SwiftUI
import XCTest
@testable import Harbor

final class HarborLocalizationTests: XCTestCase {
    func testSystemSelectionUsesPreferredLanguageWithEnglishFallback() {
        XCTAssertEqual(HarborLanguage.system.resolved(preferredLanguages: ["ar-SA"]), .arabic)
        XCTAssertEqual(HarborLanguage.system.resolved(preferredLanguages: ["fr-FR", "ar"]), .arabic)
        XCTAssertEqual(HarborLanguage.system.resolved(preferredLanguages: []), .english)
        XCTAssertEqual(HarborLanguage.english.resolved(preferredLanguages: ["ar"]), .english)
    }

    func testLanguagePreferencePersistsAndHandlesUnknownValues() throws {
        let suite = "HarborLocalizationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(HarborLanguage.stored(in: defaults), .system)
        defaults.set(HarborLanguage.arabic.rawValue, forKey: HarborLanguage.preferenceKey)
        let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(HarborLanguage.stored(in: reopened), .arabic)
        reopened.set("unsupported", forKey: HarborLanguage.preferenceKey)
        XCTAssertEqual(HarborLanguage.stored(in: reopened), .system)
    }

    func testExplicitLanguageControlsDirectionAndTMDBLanguage() {
        XCTAssertEqual(HarborLanguage.arabic.layoutDirection, .rightToLeft)
        XCTAssertEqual(HarborLanguage.english.layoutDirection, .leftToRight)
        XCTAssertEqual(HarborLanguage.arabic.tmdbLanguage, "ar-SA")
        XCTAssertEqual(HarborLanguage.english.tmdbLanguage, "en-US")
    }

    func testArabicStringsAreBundledWithEnglishFallback() {
        XCTAssertEqual(HarborLocalization.translation("Settings", language: .arabic), "الإعدادات")
        XCTAssertEqual(HarborLocalization.translation("Sign In", language: .arabic), "تسجيل الدخول")
        XCTAssertEqual(HarborLocalization.translation("Playback failed", language: .arabic), "تعذّر التشغيل")
        XCTAssertEqual(HarborLocalization.translation("Settings", language: .english), "Settings")
        XCTAssertEqual(HarborLocalization.translation("Unlisted title", language: .arabic), "Unlisted title")
    }

    func testPerformanceDiagnosticsAndAnimeStringsAreLocalized() {
        XCTAssertEqual(
            HarborLocalization.translation("Performance diagnostics", language: .arabic),
            "تشخيص الأداء"
        )
        XCTAssertEqual(
            HarborLocalization.translation("Low Power Mode", language: .arabic),
            "وضع الطاقة المنخفضة"
        )
        XCTAssertEqual(
            HarborLocalization.translation("Anime streaming services", language: .arabic),
            "خدمات بث الأنمي"
        )
        XCTAssertEqual(
            HarborLocalization.translation("Performance diagnostics", language: .english),
            "Performance diagnostics"
        )
    }

    func testCatalogKeepsOriginalTitleAndFillsMissingDescription() throws {
        let decoder = JSONDecoder()
        let arabic = try decoder.decode(
            TMDBCatalogItem.self,
            from: JSONSerialization.data(withJSONObject: ["id": 42, "title": "", "original_title": "Original title", "overview": " "])
        )
        let fallback = try decoder.decode(
            TMDBCatalogItem.self,
            from: JSONSerialization.data(withJSONObject: ["id": 42, "title": "English title", "overview": "Original description"])
        )
        let meta = try XCTUnwrap(arabic.meta(kind: .movie, fallback: fallback))
        XCTAssertEqual(meta.id, "tmdb:movie:42")
        XCTAssertEqual(meta.name, "Original title")
        XCTAssertEqual(meta.description, "Original description")
    }
}
