import UIKit
import XCTest
@testable import Harbor

final class ExperienceUpgradeTests: XCTestCase {
    func testPlaybackPreferencesPersist() throws {
        let suite = "HarborPlaybackTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }

        XCTAssertEqual(PlayerPreferences.load(from: storage), .defaults)
        let desired = PlayerPreferences(
            rate: 1.5, subtitleScale: 125, subtitlePosition: 42, subtitleDelay: -0.75,
            preferredSubtitleLanguage: "ar", aspectRatio: .widescreen, subtitleColor: .yellow
        )
        desired.save(to: storage)
        let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(PlayerPreferences.load(from: reopened), desired)
    }

    func testPlaybackPreferencesClampOutOfRangeValues() throws {
        let suite = "HarborPlaybackTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let malformed = PlayerPreferences(
            rate: 50, subtitleScale: 1, subtitlePosition: -50, subtitleDelay: 500,
            preferredSubtitleLanguage: "unknown"
        )
        malformed.save(to: storage)
        let read = PlayerPreferences.load(from: storage)
        XCTAssertEqual(read.rate, 4)
        XCTAssertEqual(read.subtitleScale, 50)
        XCTAssertEqual(read.subtitlePosition, 0)
        XCTAssertEqual(read.subtitleDelay, 10)
        XCTAssertEqual(read.preferredSubtitleLanguage, "")
    }

    @MainActor
    func testReplacingSurfaceDoesNotDetachCurrentDrawable() {
        let player = VLCPlayerController.shared
        let original = UIView()
        let replacement = UIView()
        defer { player.detach(drawable: replacement) }

        player.attach(drawable: original)
        player.attach(drawable: replacement)
        player.detach(drawable: original)
        XCTAssertTrue((player.mediaPlayer.drawable as? UIView) === replacement)
        player.detach(drawable: replacement)
        XCTAssertNil(player.mediaPlayer.drawable)
    }

    func testSubtitleFileCacheReusesDownloadAndPreservesUTF8Bytes() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ArtworkTestProtocol.self]
        let session = URLSession(configuration: configuration)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HarborSubtitleTests-\(UUID())", isDirectory: true)
        defer {
            session.invalidateAndCancel()
            try? FileManager.default.removeItem(at: directory)
        }
        let cache = SubtitleFileCache(session: session, directory: directory)
        let url = try XCTUnwrap(URL(string: "https://subtitles.invalid/sample.srt"))

        let first = try await cache.file(for: url)
        let second = try await cache.file(for: url)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.pathExtension, "srt")
        XCTAssertEqual(try Data(contentsOf: first), ArtworkTestProtocol.subtitleBytes)
    }

    func testConcurrentArtworkRequestsShareDownloadAndCache() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ArtworkTestProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let loader = ArtworkLoader(session: session)
        let url = try XCTUnwrap(URL(string: "https://artwork.invalid/\(UUID()).png"))

        async let first = loader.image(at: url, pixels: 100)
        async let second = loader.image(at: url, pixels: 100)
        let (a, b) = try await (first, second)
        let cached = try await loader.image(at: url, pixels: 100)
        XCTAssertTrue(a === b)
        XCTAssertTrue(a === cached)
    }
}

private final class ArtworkTestProtocol: URLProtocol {
    static let subtitleBytes = Data("1\n00:00:00,000 --> 00:00:02,000\nترجمة مكتوبة — test\n".utf8)
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/png"]
              ),
              let data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=")
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: url.pathExtension == "srt" ? Self.subtitleBytes : data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
