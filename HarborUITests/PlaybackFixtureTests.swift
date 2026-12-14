import UIKit
import XCTest

final class PlaybackFixtureTests: XCTestCase {
    func testDirectSignedRedirectedAndAdaptiveVideoDisplaysAFrame() throws {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        defer { if app.state != .notRunning { app.terminate() } }

        for format in ["mp4", "mkv", "hls", "dash"] {
            if app.state != .notRunning { app.terminate() }
            app.launchArguments = ["-HarborFixture", format, "-HarborFixtureHeadlessAudio", "-AppleLanguages", "(en)"]
            app.launch()

            let ready = app.descendants(matching: .any)["harbor.fixture.playback-ready"].firstMatch
            let diagnosticsElement = app.descendants(matching: .any)["harbor.fixture.diagnostics"].firstMatch
            let failureElement = app.descendants(matching: .any)["harbor.fixture.failure"].firstMatch

            let readyOrExited = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                app.state != .runningForeground || ready.exists
            }, object: nil)
            let result = XCTWaiter.wait(for: [readyOrExited], timeout: 28)
            guard app.state == .runningForeground, result == .completed, ready.exists else {
                recordPlaybackFailure(app: app, format: format, stage: "waiting for playback readiness",
                                      diagnosticsElement: diagnosticsElement, failureElement: failureElement)
                continue
            }

            var finalScreenshot: XCUIScreenshot?
            var finalPixel = [UInt8](repeating: 0, count: 4)
            var finalRendered = false
            var passedGreenFrame = false

            let frameDeadline = ProcessInfo.processInfo.systemUptime + 8
            while ProcessInfo.processInfo.systemUptime < frameDeadline, app.state == .runningForeground {
                // Device capture remains valid if the app dies between the state check and capture.
                let shot = XCUIScreen.main.screenshot()
                guard app.state == .runningForeground else { break }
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

            guard app.state == .runningForeground else {
                recordPlaybackFailure(app: app, format: format, stage: "sampling the rendered frame",
                                      diagnosticsElement: diagnosticsElement, failureElement: failureElement)
                continue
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
        let screenshotImage = screenshot.image
        let upright = screenshotImage.imageOrientation == .up ? screenshotImage :
            UIGraphicsImageRenderer(size: screenshotImage.size).image { _ in
                screenshotImage.draw(in: CGRect(origin: .zero, size: screenshotImage.size))
            }
        let image = try XCTUnwrap(upright.cgImage)
        let shortSide = min(image.width, image.height)
        let videoPatch = CGRect(x: CGFloat(image.width / 2 - 10),
                                y: CGFloat(image.height / 2 - shortSide / 7),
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

    private func recordPlaybackFailure(
        app: XCUIApplication,
        format: String,
        stage: String,
        diagnosticsElement: XCUIElement,
        failureElement: XCUIElement
    ) {
        let appState = app.state
        let diagnostics = appState == .runningForeground
            ? diagnosticsText(diagnosticsElement: diagnosticsElement, failureElement: failureElement, format: format)
            : "format=\(format) | engine=MobileVLCKit | appState=\(appState.rawValue)"
        let details = "\(diagnostics) | failed during \(stage)"
        NSLog("HarborPlaybackTest: %@", details)
        let screenshot = appState == .runningForeground ? XCUIScreen.main.screenshot() : nil
        attachDiagnosticArtifacts(format: format, screenshot: screenshot, diagnostics: details)
        XCTFail("Playback check failed. \(details)")
    }

    private func attachDiagnosticArtifacts(format: String, screenshot: XCUIScreenshot?, diagnostics: String) {
        if let screenshot {
            let imageAttachment = XCTAttachment(screenshot: screenshot)
            imageAttachment.name = "Playback-\(format.uppercased())"
            imageAttachment.lifetime = .keepAlways
            add(imageAttachment)
        }

        let logAttachment = XCTAttachment(string: diagnostics)
        logAttachment.name = "Playback-\(format.uppercased())-Diagnostics"
        logAttachment.lifetime = .keepAlways
        add(logAttachment)
    }
}