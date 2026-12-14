import ImageIO
import SwiftUI
import UIKit

actor ArtworkLoader {
    static let shared = ArtworkLoader()

    private struct Key: Hashable {
        let url: URL
        let pixels: Int
        let avatar: Bool
    }

    private struct Request {
        let task: Task<UIImage, Error>
        var waiters: Set<UUID>
    }

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession

    struct Statistics: Sendable {
        let cachedItems: Int
        let cachedBytes: Int
        let inFlight: Int
    }

    private var cachedItems = 0
    private var cachedBytes = 0
    private var requests: [Key: Request] = [:]

    /// Approximate cache occupancy for the diagnostics screen. `NSCache` can
    /// evict at any moment, so the numbers are reported as approximate.
    func statistics() -> Statistics {
        Statistics(
            cachedItems: cachedItems,
            cachedBytes: cachedBytes,
            inFlight: requests.values.reduce(0) { $0 + $1.waiters.count }
        )
    }

    func purgeMemory() {
        cache.removeAllObjects()
        cachedItems = 0
        cachedBytes = 0
    }

    init(session: URLSession? = nil) {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 4 * 1024 * 1024, diskCapacity: 48 * 1024 * 1024)
        config.timeoutIntervalForRequest = 20
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpMaximumConnectionsPerHost = 4
        self.session = session ?? URLSession(configuration: config)
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 100
    }

    func image(at url: URL, pixels: Int, avatar: Bool = false) async throws -> UIImage {
        try Task.checkCancellation()
        let key = Key(url: url, pixels: min(max(pixels, 32), 1600), avatar: avatar)
        let cacheKey = "\(avatar)|\(key.pixels)|\(url.absoluteString)" as NSString
        if let image = cache.object(forKey: cacheKey) { return image }

        let waiter = UUID()
        let task: Task<UIImage, Error>
        if var request = requests[key] {
            request.waiters.insert(waiter)
            requests[key] = request
            task = request.task
        } else {
            task = Task { [session] in
                let data: Data
                #if DEBUG
                if url.isFileURL && HarborFixture.usesGalleryData {
                    data = try Data(contentsOf: url)
                } else {
                    data = try await HarborNetworkActivity.shared.perform {
                        try await Self.download(url, using: session, avatar: avatar)
                    }
                }
                #else
                data = try await HarborNetworkActivity.shared.perform {
                    try await Self.download(url, using: session, avatar: avatar)
                }
                #endif
                try Task.checkCancellation()
                guard data.count <= 16 * 1024 * 1024,
                      let source = CGImageSourceCreateWithData(data as CFData, [
                          kCGImageSourceShouldCache: false
                      ] as CFDictionary),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceCreateThumbnailWithTransform: true,
                          kCGImageSourceShouldCacheImmediately: true,
                          kCGImageSourceThumbnailMaxPixelSize: key.pixels
                      ] as CFDictionary) else { throw URLError(.cannotDecodeContentData) }
                return UIImage(cgImage: image)
            }
            requests[key] = Request(task: task, waiters: [waiter])
        }

        return try await withTaskCancellationHandler {
            defer { release(waiter, for: key) }
            let image = try await task.value
            try Task.checkCancellation()
            if let bitmap = image.cgImage {
                if cache.object(forKey: cacheKey) == nil {
                    cachedItems += 1
                    cachedBytes += bitmap.bytesPerRow * bitmap.height
                }
                cache.setObject(image, forKey: cacheKey, cost: bitmap.bytesPerRow * bitmap.height)
            }
            return image
        } onCancel: {
            Task { await self.release(waiter, for: key) }
        }
    }

    private final class AvatarRedirectPolicy: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            let allowed = request.url.flatMap { HarborProfile.avatarURL(from: $0.absoluteString) } != nil
            completionHandler(allowed ? request : nil)
        }
    }

    private static func download(_ url: URL, using session: URLSession, avatar: Bool) async throws -> Data {
        if avatar {
            guard HarborProfile.avatarURL(from: url.absoluteString) != nil else { throw URLError(.badURL) }
            let (bytes, response) = try await session.bytes(for: URLRequest(url: url), delegate: AvatarRedirectPolicy())
            try HTTPResponse.validate(response)
            let limit = 4 * 1024 * 1024
            guard let finalURL = response.url, HarborProfile.avatarURL(from: finalURL.absoluteString) != nil,
                  response.expectedContentLength <= Int64(limit),
                  response.mimeType?.hasPrefix("image/") == true else { throw URLError(.cannotDecodeContentData) }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
                data.append(byte)
            }
            return data
        }
        let (data, response) = try await session.data(from: url)
        try HTTPResponse.validate(response)
        return data
    }

    private func release(_ waiter: UUID, for key: Key) {
        guard var request = requests[key], request.waiters.remove(waiter) != nil else { return }
        if request.waiters.isEmpty {
            requests[key] = nil
            request.task.cancel()
        } else {
            requests[key] = request
        }
    }
}

struct HarborArtwork<Content: View>: View {
    let url: URL?
    let fallbackURLs: [URL]
    var pointLimit: CGFloat = 320
    @ViewBuilder var content: (AsyncImagePhase) -> Content

    init(url: URL?, fallbackURLs: [URL] = [], pointLimit: CGFloat = 320, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.fallbackURLs = fallbackURLs
        self.pointLimit = pointLimit
        self.content = content
    }

    @Environment(\.displayScale) private var displayScale
    @Environment(\.harborTabActive) private var active
    @State private var loaded: (key: RequestKey, phase: AsyncImagePhase)?

    private struct RequestKey: Equatable {
        let urls: [URL]
        let pixels: Int
    }

    var body: some View {
        let key = RequestKey(urls: [url].compactMap { $0 } + fallbackURLs, pixels: Int(pointLimit * displayScale))
        content(loaded?.key == key ? loaded?.phase ?? .empty : .empty)
            .task(id: active ? key : nil) {
                guard active else { return }
                if loaded?.key == key, loaded?.phase.image != nil { return }
                for (index, url) in key.urls.enumerated() {
                    do {
                        let bitmap = try await ArtworkLoader.shared.image(at: url, pixels: key.pixels)
                        try Task.checkCancellation()
                        loaded = (key, .success(Image(uiImage: bitmap)))
                        return
                    } catch {
                        guard !Task.isCancelled else { return }
                        if index == key.urls.count - 1 { loaded = (key, .failure(error)) }
                    }
                }
            }
    }
}
