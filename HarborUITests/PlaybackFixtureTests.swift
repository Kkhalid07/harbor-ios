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
            let diagnosticsElement = app.descendants(matching: .any)["harbor.fixture.diagnostics"].firstMatch
            let failureElement = app.descendants(matching: .any)["harbor.fixture.failure"].firstMatch

            guard ready.waitForExistence(timeout: 28) else {
                let diag = diagnosticsText(diagnosticsElement: diagnosticsElement, failureElement: failureElement, format: format)
                let screenshot = app.screenshot()
                attachDiagnosticArtifacts(format: format, screenshot: screenshot, diagnostics: "\(diag) | firstFrameCheck=not-ready")
                XCTFail("VLC did not report a progressing \(format) video with the expected tracks. \(diag)")
                continue
            }

            var finalScreenshot = app.screenshot()
            var finalPixel = [UInt8](repeating: 0, count: 4)
            var finalRendered = false
            var passedGreenFrame = false

            let frameDeadline = Date().addingTimeInterval(8)
            while Date() < frameDeadline {
                let shot = app.screenshot()
                finalScreenshot = shot
                let sampled = try sampleGreenPatch(in: shot)
                finalRendered = sampled.rendered
                finalPixel = sampled.pixel
                if sampled.rendered,
                   Int(sampled.pixel[1]) > max(Int(sampled.pixel[0]), Int(sampled.pixel[2])) + 25 {
                    passedGreenFrame = true
                    break
                }
                Thread.sleep(forTimeInterval: 0.4)
            }

            let diag = diagnosticsText(diagnosticsElement: diagnosticsElement, failureElement: failureElement, format: format)
            let rgbSummary = "rgb=(\(finalPixel[0]),\(finalPixel[1]),\(finalPixel[2]))"
            let fullDiagnostics = "\(diag) | pixelCheck=\(passedGreenFrame ? "pass" : "fail") \(rgbSummary)"
            NSLog("HarborPlaybackTest: %@", fullDiagnostics)
            attachDiagnosticArtifacts(format: format, screenshot: finalScreenshot, diagnostics: fullDiagnostics)

            XCTAssertTrue(finalRendered, "Failed to render video patch for \(format). \(fullDiagnostics)")
            XCTAssertGreaterThan(Int(finalPixel[1]), max(Int(finalPixel[0]), Int(finalPixel[2])) + 25,
                                 "Expected the synthetic green frame for \(format). \(fullDiagnostics)")
        }
    }

    private func sampleGreenPatch(in screenshot: XCUIScreenshot) throws -> (rendered: Bool, pixel: [UInt8]) {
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
        return (rendered, pixel)
    }

    private func diagnosticsText(
        diagnosticsElement: XCUIElement,
        failureElement: XCUIElement,
        format: String
    ) -> String {
        if diagnosticsElement.exists {
            let label = diagnosticsElement.label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty { return label }
        }
        if failureElement.exists {
            return "format=\(format) | engine=MobileVLCKit | state=fixture-error | error=\(failureElement.label)"
        }
        return "format=\(format) | engine=MobileVLCKit | state=unavailable | error=diagnostics-missing"
    }

    private func attachDiagnosticArtifacts(format: String, screenshot: XCUIScreenshot, diagnostics: String) {
        let imageAttachment = XCTAttachment(screenshot: screenshot)
        imageAttachment.name = "Playback-\(format.uppercased())"
        imageAttachment.lifetime = .keepAlways
        add(imageAttachment)

        let logAttachment = XCTAttachment(string: diagnostics)
        logAttachment.name = "Playback-\(format.uppercased())-Diagnostics"
        logAttachment.lifetime = .keepAlways
        add(logAttachment)
    }
}