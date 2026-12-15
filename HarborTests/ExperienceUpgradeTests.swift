import Foundation
import SwiftUI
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
        XCTAssertEqual(read.subtitleDelay, SubtitleCue.maximumOffset)
        XCTAssertEqual(read.preferredSubtitleLanguage, "")
    }

    func testCustomizationRemainsIndependentAndKeepsLegacyPreferences() throws {
        let suite = "HarborPlaybackTests.\(UUID().uuidString)"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let anime = UUID()
        let cinema = UUID()
        let legacy = HarborProfiles.scoped("harbor.playback.preferences", for: cinema)
        storage.set(["rate": 1.5, "language": "ar", "scale": 120.0], forKey: legacy)

        var customized = PlayerCustomization.defaults
        customized.style = .modern
        customized.orientation = .portrait
        customized.buttons = [.forward, .play, .forward]
        customized.hiddenButtons = [.back, .play]
        customized.skipSeconds = 25
        customized.save(for: cinema, storage: storage)
        let read = PlayerCustomization.load(for: cinema, storage: storage)
        XCTAssertEqual(read.buttons, [.forward, .play, .back])
        XCTAssertEqual(read.visibleButtons, [.forward, .play])
        XCTAssertEqual(read.orientation, .portrait)
        XCTAssertEqual(read.skipSeconds, 25)
        XCTAssertEqual(PlayerCustomization.load(for: anime, storage: storage), .defaults)

        var playback = PlayerPreferences.load(from: storage, profileID: cinema)
        XCTAssertEqual(playback.rate, 1.5)
        XCTAssertEqual(playback.subtitleScale, 120)
        XCTAssertEqual(playback.preferredSubtitleLanguage, "ar")
        XCTAssertEqual(playback.subtitleStyle, .defaults)
        playback.preferredSubtitleLanguage = "en"
        playback.subtitleStyle.backgroundOpacity = 0.5
        playback.subtitleStyle.background = .white
        playback.subtitleStyle.outlineEnabled = false
        playback.save(to: storage, profileID: cinema)
        XCTAssertEqual(PlayerPreferences.load(from: storage, profileID: cinema), playback)
        XCTAssertEqual(PlayerPreferences.load(from: storage, profileID: anime), .defaults)
        XCTAssertTrue(playback.subtitleStyle.textRendererOptions.contains(":freetype-background-opacity=128"))
        XCTAssertTrue(playback.subtitleStyle.textRendererOptions.contains(":freetype-outline-opacity=0"))
    }

    func testPlayerLayoutMigratesLegacyOrderAndStoresGroupsPerProfile() throws {
        let suite = "HarborPlayerLayout.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profile = UUID()
        let otherProfile = UUID()
        var previous = PlayerCustomization.defaults
        previous.buttons = [.forward, .play, .back]
        previous.hiddenButtons = [.back]
        previous.save(for: profile, storage: defaults)

        var restored = PlayerCustomization.load(for: profile, storage: defaults)
        XCTAssertEqual(restored.toolOrder.filter { $0.legacy != nil }, [.forward, .play, .back])
        XCTAssertFalse(restored.shows(.back))
        XCTAssertEqual(restored.layout.progressColor, .amber)
        restored.setShown(true, tool: .back)
        restored.setShown(false, tool: .play)
        restored.layout.placements[.audio] = .left
        restored.layout.order = [.audio, .audio, .play]
        restored.layout.showsRemaining = true
        restored.save(for: profile, storage: defaults)

        let saved = PlayerCustomization.load(for: profile, storage: defaults)
        XCTAssertTrue(saved.shows(.play))
        XCTAssertTrue(saved.shows(.back))
        XCTAssertTrue(saved.layout.showsRemaining)
        XCTAssertEqual(saved.group(for: .audio), .left)
        XCTAssertEqual(saved.toolOrder.filter { $0 == .audio }.count, 1)
        XCTAssertEqual(saved.toolOrder.count, PlayerCustomization.Tool.allCases.count)
        XCTAssertEqual(PlayerCustomization.load(for: otherProfile, storage: defaults).group(for: .audio), .right)
    }

    @MainActor
    func testColorModeUsesDarkByDefaultAndRestoresExplicitChoices() throws {
        let suite = "HarborAppearanceTests.\(UUID())"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let preference = AppStorage(wrappedValue: HarborColorMode.dark, HarborColorMode.key, store: storage)
        XCTAssertEqual(preference.wrappedValue, .dark)
        for mode in HarborColorMode.allCases {
            preference.wrappedValue = mode
            let restored = AppStorage(wrappedValue: HarborColorMode.dark, HarborColorMode.key, store: storage)
            XCTAssertEqual(restored.wrappedValue, mode)
        }
        XCTAssertNil(HarborColorMode.system.scheme)
        XCTAssertEqual(HarborColorMode.light.scheme, .light)
        XCTAssertEqual(HarborColorMode.dark.scheme, .dark)
    }

    func testInterfaceAppearanceBoundsSavedValuesAndDefaultsToIconsOnly() {
        var settings = HarborAppearance()
        XCTAssertFalse(settings.showsLabels)
        XCTAssertEqual(settings.activeTint, .white)
        settings.barOpacity = 0
        settings.speed = 99
        settings.showsLabels = true
        let restored = HarborAppearance(data: settings.data)
        XCTAssertEqual(restored.barOpacity, 0.45)
        XCTAssertEqual(restored.speed, 1.5)
        XCTAssertTrue(restored.showsLabels)
        XCTAssertNil(restored.animation(.settings, enabled: false))
    }

    func testSubtitleSyncReadsSubRipWebVTTAndASSWithoutChangingTheFile() throws {
        let srt = Data("1\r\n00:00:03,250 --> 00:00:04,500\r\nمرحبا <i>Harbor</i>\r\n".utf8)
        let vtt = Data("WEBVTT\n\n00:05.100 --> 00:06.900 align:start\nKeep watching\n".utf8)
        let ass = Data("[Events]\nFormat: Layer, Start, End, Text\nDialogue: 0,0:00:07.50,0:00:09.00,{\\b1}Arabic, English\\NSecond line".utf8)
        let subRip = try XCTUnwrap(SubtitleCue.parse(srt, format: "srt").first)
        XCTAssertEqual(subRip.start, 3.25, accuracy: 0.001)
        XCTAssertEqual(subRip.text, "مرحبا Harbor")
        let web = try XCTUnwrap(SubtitleCue.parse(vtt, format: "vtt").first)
        XCTAssertEqual(web.start, 5.1, accuracy: 0.001)
        XCTAssertEqual(SubtitleCue.parse(ass, format: "ass").first?.text, "Arabic, English Second line")
        XCTAssertEqual(SubtitleCue.parse(ass, format: "ssa").first?.start, 7.5)
        XCTAssertEqual(SubtitleCue.offset(playbackPosition: 4.5, cueStart: subRip.start), 1.25)
        XCTAssertEqual(SubtitleCue.offset(playbackPosition: 1.25, cueStart: subRip.start), -2)
        XCTAssertNil(SubtitleCue.offset(playbackPosition: 1000, cueStart: subRip.start))
        XCTAssertTrue(SubtitleCue.parse(srt, format: "zip").isEmpty)
    }

    func testLocalSubtitleImportChecksFormatAndKeepsOriginalBytes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("HarborImport-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("sample.srt")
        let original = Data("1\n00:00:01,000 --> 00:00:02,000\nترجمة".utf8)
        try original.write(to: source)
        let cache = SubtitleFileCache(directory: root.appendingPathComponent("cache", isDirectory: true))
        let session = SubtitleUse()
        let local = try await cache.importFile(source, use: session)
        XCTAssertNotEqual(local, source)
        XCTAssertEqual(try Data(contentsOf: local), original)
        await cache.clearUnused()
        XCTAssertTrue(FileManager.default.fileExists(atPath: local.path))
        session.close()
        await cache.clearUnused()
        XCTAssertFalse(FileManager.default.fileExists(atPath: local.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))

        let invalid = root.appendingPathComponent("unsupported.txt")
        try original.write(to: invalid)
        do {
            _ = try await cache.importFile(invalid, use: SubtitleUse())
            XCTFail("Unsupported extension was imported")
        } catch {
            XCTAssertEqual((error as? CocoaError)?.code, .fileReadUnknown)
        }
    }

    @MainActor
    func testTimelineKeepsConfirmedPositionSeparateFromPendingSeek() {
        let timeline = PlaybackTimelineState()
        timeline.update(time: 20, duration: 120, pending: 47)
        XCTAssertEqual(timeline.sample.confirmedTime, 20)
        XCTAssertEqual(timeline.sample.visibleTime, 47)
        timeline.update(time: 21, duration: 120, pending: 47)
        XCTAssertEqual(timeline.sample.visibleTime, 47)
        timeline.update(time: 46.9, duration: 120, pending: nil)
        XCTAssertEqual(timeline.sample.visibleTime, 46.9)
    }

    @MainActor
    func testPlaybackOwnershipDoesNotLetASecondScreenStopActivePlayback() {
        let activity = HarborPlaybackActivity.shared
        let first = UUID()
        let second = UUID()
        defer { activity.end(owner: first); activity.end(owner: second) }

        XCTAssertTrue(activity.begin(owner: first))
        XCTAssertTrue(activity.begin(owner: first))
        XCTAssertTrue(activity.owns(first))
        XCTAssertFalse(activity.owns(second))
        XCTAssertFalse(activity.begin(owner: second))
        activity.end(owner: second)
        XCTAssertTrue(activity.isPlaying)
        activity.end(owner: first)
        XCTAssertFalse(activity.isPlaying)
        XCTAssertTrue(activity.begin(owner: second))
        XCTAssertFalse(activity.owns(first))
        XCTAssertTrue(activity.owns(second))
        activity.end(owner: first)
        XCTAssertTrue(activity.isPlaying)
        activity.end(owner: second)
        activity.end(owner: second)
        XCTAssertFalse(activity.isPlaying)
    }

    @MainActor
    func testPlaybackDiagnosticsKeepBufferingAcrossEpisodeDiscovery() {
        let diagnostics = PlaybackDiagnostics()
        diagnostics.beginPlayback(engine: "Test engine", now: 100)
        diagnostics.observe(state: .buffering, now: 100)
        diagnostics.observe(state: .buffering, now: 101)
        diagnostics.observe(state: .playing, now: 102)
        let discovery = diagnostics.beginDiscovery()
        diagnostics.discoveryTime("First playable source (ms)", milliseconds: 14, token: discovery)
        diagnostics.observe(state: .buffering, now: 108)
        diagnostics.observe(state: .paused, now: 109)
        diagnostics.endPlayback(playerClosed: false, now: 112)

        XCTAssertEqual(diagnostics.metrics["Session duration (ms)"], 12_000)
        XCTAssertEqual(diagnostics.metrics["Buffering count (including startup)"], 2)
        XCTAssertEqual(diagnostics.metrics["Total buffering (ms)"], 3_000)
        XCTAssertTrue(diagnostics.report.contains("Engine: Test engine"))
        XCTAssertTrue(diagnostics.report.contains("First playable source (ms): 14"))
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
