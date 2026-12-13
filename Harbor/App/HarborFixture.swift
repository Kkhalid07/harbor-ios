#if DEBUG
import AVFoundation
import SwiftUI

enum HarborFixture {
    static var route: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-HarborFixture"), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }

    static let id = "harbor-local-fixture"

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
            for frame in 0..<72 {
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
                            pixels[offset + 3] = UInt8(70 + frame)
                        }
                    }
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                guard adapter.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 6)) else {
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
    @State private var failure: String?

    var body: some View {
        switch route {
        case "movie", "series":
            NavigationStack { DetailView(nav: MetaNavigation(meta: HarborFixture.meta(series: route == "series"), base: nil)) }
        case "streams":
            NavigationStack { StreamsSheet(target: HarborFixture.target) }
        case "player":
            Group {
                if let clip {
                    PlayerScreen(streamURL: clip, title: HarborFixture.target.title, target: HarborFixture.target)
                } else if let failure {
                    Text(failure)
                } else {
                    ProgressView()
                }
            }
            .task {
                guard clip == nil else { return }
                do { clip = try await HarborFixture.video() }
                catch { if !Task.isCancelled { failure = error.localizedDescription } }
            }
        default:
            RootView()
        }
    }
}
#endif
