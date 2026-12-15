import Foundation
import XCTest
@testable import Harbor

final class TorrentSourceTests: XCTestCase {
    func testStremioInfoHashPreservesFileIndex() throws {
        let source = try XCTUnwrap(TorrentSource.resolve(stream(hash: String(repeating: "a", count: 40), index: 2)))
        XCTAssertEqual(source.fileIndex, 2)
        XCTAssertEqual(source.magnet.scheme, "magnet")
        XCTAssertNil(TorrentSource.resolve(stream(hash: "short", index: 0)))
        XCTAssertNil(TorrentSource.resolve(stream(hash: String(repeating: "a", count: 40), index: -1)))
    }

    func testMagnetAndByteRanges() throws {
        let magnet = "magnet:?xt=urn:btih:\(String(repeating: "B", count: 32))"
        XCTAssertNotNil(TorrentSource.resolve(stream(url: magnet)))
        XCTAssertNil(TorrentSource.resolve(stream(url: "magnet:?xt=invalid")))
        XCTAssertEqual(TorrentByteRange.parse("bytes=7-", size: 10), .init(first: 7, last: 9))
        XCTAssertEqual(TorrentByteRange.parse("bytes=-3", size: 10), .init(first: 7, last: 9))
        XCTAssertEqual(TorrentByteRange.parse("bytes=2-50", size: 10), .init(first: 2, last: 9))
        XCTAssertNil(TorrentByteRange.parse("bytes=10-", size: 10))
        XCTAssertNil(TorrentByteRange.parse("bytes=1-2,4-7", size: 10))
        XCTAssertNil(TorrentByteRange.parse("bytes=2-1", size: 10))
    }

    func testV2HybridAndFileRouting() throws {
        let hash = String(repeating: "1", count: 64)
        let url = try XCTUnwrap(TorrentSource.resolve(stream(hash: hash))?.magnet)
        XCTAssertTrue(url.absoluteString.contains("btmh:1220" + hash))
        let hybrid = url.absoluteString + "&xt=urn:btih:" + String(repeating: "a", count: 40)
        XCTAssertNotNil(TorrentSource.resolve(stream(url: hybrid)))
        XCTAssertNil(TorrentSource.resolve(stream(url: "magnet:?xt=urn:btmh:1220aa")))
        let remote = stream(url: "https://example.invalid/demo.torrent")
        XCTAssertEqual(StreamRoute.classify(remote), .p2p)
        XCTAssertThrowsError(try StreamPlaybackRequest.resolve(remote).get())
        XCTAssertEqual(StreamRoute.classify(stream(url: "https://example.invalid/movie.mp4")), .direct)
        XCTAssertTrue(StreamRoute.debrid.accepts(.cached))
        XCTAssertFalse(StreamRoute.p2p.accepts(.debrid))
    }

    func testFileSelectionAvoidsSamplesAndAmbiguousEpisodes() {
        let target = StreamTarget(metaId: "demo", type: "series", title: "Demo", videoId: "demo:2:3",
                                  base: nil, metaName: "Demo", poster: nil, background: nil,
                                  analyticsSeasonNumber: 2, analyticsEpisodeNumber: 3)
        let files = ["Sample.mp4", "Show.S02E03.mkv", "Show.S02E30.mkv", "cover.jpg"].enumerated().map {
            TorrentVideo(id: $0.offset, name: $0.element, size: 123)
        }
        func pick(_ list: [TorrentVideo], _ index: Int?) -> Int? {
            TorrentVideo.preferred(list, index: index, filename: nil, target: target)?.id
        }
        XCTAssertEqual(pick(files, 0), 1)
        XCTAssertEqual(pick(files, 99), 1)
        XCTAssertEqual(pick(files, 2), 2)
        XCTAssertNil(pick([files[2]], nil))
        XCTAssertNil(pick(files + [TorrentVideo(id: 4, name: "Alt.2x03.webm", size: 42)], nil))
    }

    func testLoopbackHTTPContract() {
        let video = TorrentVideo(id: 1, name: "test.mkv", size: 5000000000)
        func parse(_ request: String) -> TorrentHTTPResponse {
            .parse(request + "\r\n\r\n", path: "/ticket/video.mkv", size: video.size)
        }
        let head = parse("HEAD /ticket/video.mkv HTTP/1.1")
        XCTAssertTrue(head.head)
        XCTAssertTrue(String(decoding: head.header(file: video), as: UTF8.self).contains("Content-Length: 5000000000"))
        let partial = parse("GET /ticket/video.mkv HTTP/1.1\r\nrange: bytes=-10")
        XCTAssertEqual(partial.status, 206)
        let fields = String(decoding: partial.header(file: video), as: UTF8.self)
        XCTAssertTrue(fields.contains("Content-Range: bytes 4999999990-4999999999/5000000000"))
        XCTAssertTrue(fields.contains("Content-Length: 10\r\n"))
        XCTAssertTrue(fields.contains("video/x-matroska"))
        XCTAssertEqual(parse("GET /ticket/video.mkv HTTP/1.1\r\nRange: bytes=5000000000-").status, 416)
        XCTAssertEqual(parse("GET /ticket/video.mkv HTTP/1.1\r\nRange: bytes=0-1,5-6").status, 416)
        XCTAssertEqual(parse("GET /ticket/../secret HTTP/1.1").status, 404)
        XCTAssertEqual(parse("GET /wrong/video.mkv HTTP/1.1").status, 404)
        XCTAssertEqual(parse("POST /ticket/video.mkv HTTP/1.1").status, 404)
    }

    func testConsentIsOffByDefaultAndPrefetchIsBounded() throws {
        let prefs = P2PPreferences()
        XCTAssertFalse(prefs.enabled)
        XCTAssertFalse(prefs.automatic)
        XCTAssertNotEqual(P2PPreferences.key(UUID()), P2PPreferences.key(UUID()))
        let limits = P2PLimits()
        XCTAssertFalse(limits.cellular)
        XCTAssertEqual(limits.window(rate: 1, bytesPerSecond: 100000000, constrained: false), 32 * P2PLimits.mib)
        XCTAssertLessThanOrEqual(limits.window(rate: 1, bytesPerSecond: 4000000, constrained: true), 2 * P2PLimits.mib)
        XCTAssertEqual(try JSONDecoder().decode(P2PLimits.self, from: JSONEncoder().encode(limits)), limits)
    }

    func testLoopbackListenerServesHeadAndRejectsWrongTicket() async throws {
        let worker = P2PWorker(limits: P2PLimits())
        let video = TorrentVideo(id: 0, name: "demo.mp4", size: 1024)
        let server = TorrentHTTPServer(worker: worker, file: video)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let url = try await server.start()
            XCTAssertEqual(url.host, "127.0.0.1")
            var head = URLRequest(url: url, timeoutInterval: 5)
            head.httpMethod = "HEAD"
            let (body, response) = try await session.data(for: head)
            XCTAssertTrue(body.isEmpty)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            XCTAssertEqual((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Length"), "1024")
            let wrong = url.deletingLastPathComponent().appendingPathComponent("other.mp4")
            let (_, rejected) = try await session.data(for: URLRequest(url: wrong, timeoutInterval: 5))
            XCTAssertEqual((rejected as? HTTPURLResponse)?.statusCode, 404)
            await server.stop()
        } catch {
            await server.stop()
            throw error
        }
    }

    func testNativeMetadataAndCleanupWithNoPublicPeers() async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let source = folder.appendingPathComponent("test.torrent")
        let fixture = "d4:infod6:lengthi1024e4:name8:demo.mp412:piece lengthi16384e6:pieces20:aaaaaaaaaaaaaaaaaaaaee"
        try Data(fixture.utf8).write(to: source)
        let cache = folder.appendingPathComponent("cache", isDirectory: true)
        var limits = P2PLimits()
        limits.dht = false
        limits.pex = false
        limits.local = false
        let client = P2PWorker(limits: limits, cacheRoot: cache)
        do {
            try await client.start(source, interface: "lo0")
            var found: [TorrentVideo] = []
            for _ in 0..<40 {
                _ = try await client.sample(constrained: false)
                let availableFiles = try? await client.videos()
                if let videos = availableFiles {
                    found = videos
                    break
                }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            let video = try XCTUnwrap(found.first)
            XCTAssertEqual(video.name, "demo.mp4")
            XCTAssertEqual(video.size, 1024)
            _ = try await client.select(video)
            let available = try await client.updateWindow(0, prime: true)
            XCTAssertEqual(available, 0)
            await client.close()
            await client.close()
            XCTAssertTrue(try manager.contentsOfDirectory(atPath: cache.path).isEmpty)
            XCTAssertTrue(manager.fileExists(atPath: source.path))
        } catch {
            await client.close()
            throw error
        }
    }

    private func stream(url: String? = nil, hash: String? = nil, index: Int? = nil) -> RawStream {
        RawStream(title: nil, description: nil, url: url, infoHash: hash, fileIdx: index,
                  behaviorHints: nil, sources: nil, addonName: nil)
    }
}