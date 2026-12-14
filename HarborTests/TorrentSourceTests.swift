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

    private func stream(url: String? = nil, hash: String? = nil, index: Int? = nil) -> RawStream {
        RawStream(title: nil, description: nil, url: url, infoHash: hash, fileIdx: index,
                  behaviorHints: nil, sources: nil, addonName: nil)
    }
}