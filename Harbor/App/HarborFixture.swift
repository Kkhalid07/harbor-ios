#if DEBUG
import Foundation
import AVFoundation
import SwiftUI
import UIKit

enum HarborFixture {
    static var route: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-HarborFixture"), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }

    static let id = "harbor-local-fixture"

    static var usesGalleryData: Bool {
        ProcessInfo.processInfo.arguments.contains("-HarborDesignGallery")
    }

    static var usesNavigationData: Bool {
        ProcessInfo.processInfo.arguments.contains("-HarborNavigationData")
    }

    static func navigationRails(anime: Bool) -> [Rail] {
        guard !ProcessInfo.processInfo.arguments.contains("-HarborNavigationEmpty") else { return [] }
        let shortCatalog = ProcessInfo.processInfo.arguments.contains("-HarborNavigationShort")
        let railCount = shortCatalog ? 2 : 10
        let titlesPerRail = shortCatalog ? 15 : 24
        return (0..<railCount).map { rail in
            let type = rail.isMultiple(of: 2) ? "movie" : "series"
            let items = (0..<titlesPerRail).map { index in
                let id = "navigation-\(rail)-\(index)"
                return Meta(id: id, type: type, name: "Harbor \(anime ? "Anime" : "Cinema") \(rail + 1).\(index + 1)",
                            poster: nil, background: nil, logo: nil, description: nil, releaseInfo: nil,
                            imdbRating: nil, genres: anime ? ["Anime"] : ["Drama"], runtime: nil, country: nil,
                            network: nil, videos: type == "series" ? [MetaVideo(id: "\(id):1:1", title: "Harbor Episode", season: 1, episode: 1)] : nil)
            }
            return Rail(id: "navigation-\(rail)", title: "Harbor \(rail + 1)", type: type, metas: items,
                        base: "https://example.invalid", catalogId: "navigation-\(rail)", extras: nil,
                        identifiesAnime: anime)
        }
    }

    @MainActor
    static func galleryRails() -> [Rail] {
        let items = [false, true].compactMap { series -> Meta? in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(series ? "harbor-gallery-series.png" : "harbor-gallery-film.png")
            if !FileManager.default.fileExists(atPath: url.path) {
                let size = CGSize(width: 720, height: 480)
                let data = UIGraphicsImageRenderer(size: size).pngData { ctx in
                    let colors = [
                        UIColor(red: 0.09, green: 0.15, blue: 0.26, alpha: 1).cgColor,
                        UIColor(red: series ? 0.53 : 0.32, green: 0.24, blue: 0.17, alpha: 1).cgColor
                    ] as CFArray
                    guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) else { return }
                    ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 720, y: 480), options: [])
                    ctx.cgContext.setFillColor(UIColor.white.withAlphaComponent(0.14).cgColor)
                    ctx.cgContext.fillEllipse(in: CGRect(x: series ? 300 : 420, y: 42, width: 190, height: 190))
                }
                try? data.write(to: url, options: .atomic)
            }
            let sample = meta(series: series)
            return Meta(
                id: series ? "\(id)-series" : id, type: sample.type, name: sample.name,
                poster: url.absoluteString, background: url.absoluteString, logo: nil,
                description: sample.description, releaseInfo: sample.releaseInfo,
                imdbRating: nil, genres: nil, runtime: nil, country: nil, network: nil,
                videos: sample.videos
            )
        }
        return [Rail(id: "gallery", title: "Trending This Week", type: "movie",
                     metas: items, base: AddonClient.cinemetaBase, catalogId: "gallery", extras: nil)]
    }

    static func meta(series: Bool) -> Meta {
        let title = series ? "Harbor · Chapter One" : "Harbor · A Quiet Coast"
        let episodes = series ? (1...3).map {
            MetaVideo(id: "\(id):1:\($0)", title: "Chapter \($0)", season: 1, episode: $0)
        } : nil
        return Meta(id: id, type: series ? "series" : "movie", name: title, poster: nil,
                    background: nil, logo: nil, description: "A short original sample for Harbor interface tests.",
                    releaseInfo: "2026", imdbRating: nil, genres: nil, runtime: nil,
                    country: nil, network: nil, videos: episodes)
    }

    static var target: StreamTarget {
        let movie = meta(series: false)
        return StreamTarget(metaId: movie.id, type: movie.type, title: movie.name, videoId: nil,
                            base: nil, metaName: movie.name, poster: nil, background: nil)
    }

    static func playbackRequest(format: String) async throws -> StreamPlaybackRequest {
        let manifest = "http://127.0.0.1:18765/test-addon/manifest.json?token=a%2Fb%3D&mode=x%26y"
        let url = try AddonClient.streamURL(base: manifest, type: "movie", id: format)
        let response: StreamResponse = try await AddonClient.shared.fetchJSON(url)
        guard let stream = response.streams.first else { throw StreamPlaybackIssue.missingDirectURL }
        return try StreamPlaybackRequest.resolve(stream).get()
    }

    static func subtitleFiles() throws -> [AddonSubtitle] {
        let directory = FileManager.default.temporaryDirectory
        return try [("ar", "ترجمة عربية · Harbor"), ("en", "English subtitles · Harbor")].map { code, text in
            let url = directory.appendingPathComponent("harbor-fixture-\(code).srt")
            try Data("1\n00:00:00,000 --> 00:00:30,000\n\(text)\n".utf8).write(to: url, options: .atomic)
            let raw = RawSubtitle(id: code, url: url.absoluteString, lang: code, subtitleFileName: nil, movieReleaseName: nil)
            return AddonSubtitle(id: code, raw: raw, addonId: id, addonName: "Harbor")
        }
    }

    static func video() async throws -> URL {
        let render = Task.detached(priority: .userInitiated) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("harbor-fixture-\(UUID()).mp4")
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let width = 320, height = 180
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
            ])
            let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
            ])
            guard writer.canAdd(input) else { throw CocoaError(.fileWriteUnknown) }
            writer.add(input)
            guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            defer { if writer.status == .writing { writer.cancelWriting() } }
            writer.startSession(atSourceTime: .zero)
            guard let pool = adapter.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
            for frame in 0..<144 {
                var attempts = 0
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing, attempts < 150 else {
                        throw writer.error ?? CocoaError(.fileWriteUnknown)
                    }
                    attempts += 1
                    try await Task.sleep(nanoseconds: 10_000_000)
                }
                try Task.checkCancellation()
                var buffer: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                      let buffer else { throw CocoaError(.fileWriteUnknown) }
                CVPixelBufferLockBaseAddress(buffer, [])
                if let base = CVPixelBufferGetBaseAddress(buffer) {
                    let stride = CVPixelBufferGetBytesPerRow(buffer)
                    for row in 0..<height {
                        let pixels = base.advanced(by: stride * row).assumingMemoryBound(to: UInt8.self)
                        for column in 0..<width {
                            let offset = column * 4
                            pixels[offset] = 255
                            pixels[offset + 1] = UInt8(20 + column * 90 / width)
                            pixels[offset + 2] = UInt8(30 + row * 100 / height)
                            pixels[offset + 3] = UInt8(70 + (frame % 180))
                        }
                    }
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                guard adapter.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 4)) else {
                    throw writer.error ?? CocoaError(.fileWriteUnknown)
                }
            }
            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            return url
        }
        return try await withTaskCancellationHandler {
            try await render.value
        } onCancel: {
            render.cancel()
        }
    }
}

struct HarborFixtureView: View {
    let route: String
    @State private var clip: URL?
    @State private var previewPresented = false
    @State private var request: StreamPlaybackRequest?
    @State private var failure: String?

    var body: some View {
        switch route {
        case "splash":
            HarborLaunchArtwork()
        case "movie", "series":
            NavigationStack { DetailView(nav: MetaNavigation(meta: HarborFixture.meta(series: route == "series"), base: nil)) }
        case "streams":
            NavigationStack { StreamsSheet(target: HarborFixture.target) }
        case "player":
            Group {
                if clip != nil {
                    Button(HarborLocalization.text("Play")) { previewPresented = true }
                        .accessibilityIdentifier("harbor.fixture.openPlayer")
                } else if let failure {
                    Text(failure)
                } else {
                    ProgressView()
                }
            }
            .task {
                guard clip == nil else { return }
                do {
                    let rendered = try await HarborFixture.video()
                    guard !Task.isCancelled else { return }
                    clip = rendered
                    previewPresented = true
                } catch {
                    if !Task.isCancelled { failure = error.localizedDescription }
                }
            }
            .fullScreenCover(isPresented: $previewPresented) {
                if let clip {
                    harborPlayerScreen(streamURL: clip, title: HarborFixture.target.title, target: HarborFixture.target)
                }
            }
        case "mp4", "mkv", "hls", "dash":
            Group {
                if let request {
                    harborPlayerScreen(streamURL: request.url, title: HarborFixture.target.title,
                                 target: HarborFixture.target, userAgent: request.userAgent)
                } else if let failure {
                    Text(failure).accessibilityIdentifier("harbor.fixture.failure")
                } else {
                    ProgressView()
                }
            }
            .task {
                do { request = try await HarborFixture.playbackRequest(format: route) }
                catch { if !Task.isCancelled { failure = error.localizedDescription } }
            }
        default:
            RootView()
        }
    }
}
#endif
