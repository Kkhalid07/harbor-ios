import UIKit
import XCTest

final class PlaybackFixtureTests: XCTestCase {
    func testDirectSignedRedirectedAndAdaptiveVideoDisplaysAFrame() throws {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        defer { app.terminate() }

        for format in ["mp4", "mkv", "hls", "dash"] {
            app.terminate()
            app.launchArguments = ["-HarborFixture", format, "-AppleLanguages", "(en)"]
            app.launch()

            let ready = app.descendants(matching: .any)["harbor.fixture.playback-ready"].firstMatch
            guard ready.waitForExistence(timeout: 28) else {
                XCTFail("VLC did not report a progressing (format) video with the expected tracks.")
                continue
            }
            let screenshot = app.screenshot()
            let image = try XCTUnwrap(screenshot.image.cgImage)
            let videoPatch = CGRect(x: CGFloat(image.width / 2 - 10),
                                    y: CGFloat(image.height / 2 - image.width / 7),
                                    width: 20, height: 20)
            let patch = try XCTUnwrap(image.cropping(to: videoPatch))
            var pixel = [UInt8](repeating: 0, count: 4)
            let rendered = pixel.withUnsafeMutableBytes { bytes in
                guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                              bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                    return false
                }
                context.draw(patch, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                return true
            }
            XCTAssertTrue(rendered)
            XCTAssertGreaterThan(Int(pixel[1]), max(Int(pixel[0]), Int(pixel[2])) + 25,
                                 "Expected the synthetic green frame for (format).")
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = "Playback-(format.uppercased())"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}