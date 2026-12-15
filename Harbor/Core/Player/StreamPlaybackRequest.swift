import Foundation

enum StreamPlaybackIssue: Error, Equatable {
    case missingDirectURL
    case torrentEngineRequired
    case unsupportedSource
    case invalidURL
    case unsupportedHeaders

    var title: String {
        switch self {
        case .missingDirectURL: return HarborLocalization.text("This source has no direct video link.")
        case .torrentEngineRequired: return HarborLocalization.text("Enable the P2P engine in Settings to play torrents.")
        case .unsupportedSource: return HarborLocalization.text("This source requires a different player or app.")
        case .invalidURL: return HarborLocalization.text("The source returned an invalid video link.")
        case .unsupportedHeaders: return HarborLocalization.text("This source requires request headers Harbor cannot send safely.")
        }
    }
}

struct StreamPlaybackRequest: Equatable {
    let url: URL
    let userAgent: String?

    var vlcOptions: [String] { userAgent.map { [":http-user-agent=\($0)"] } ?? [] }

    static func resolve(_ stream: RawStream) -> Result<Self, StreamPlaybackIssue> {
        if stream.ytId != nil || stream.externalUrl != nil || stream.playerFrameUrl != nil {
            if stream.url == nil { return .failure(.unsupportedSource) }
        }
        guard let raw = stream.url, !raw.isEmpty else {
                        if stream.infoHash?.isEmpty == false {
                return .failure(TorrentSource.resolve(stream) == nil ? .invalidURL : .torrentEngineRequired)
            }
            return .failure(.missingDirectURL)
        }
        if raw.lowercased().hasPrefix("magnet:") || URL(string: raw)?.pathExtension.lowercased() == "torrent" {
            return .failure(TorrentSource.resolve(stream) == nil ? .invalidURL : .torrentEngineRequired)
        }
        guard !raw.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              raw.range(of: "%(?![0-9A-Fa-f]{2})", options: .regularExpression) == nil,
              let url = URL(string: raw.replacingOccurrences(of: " ", with: "%20")),
              let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil else { return .failure(.invalidURL) }
        guard scheme == "http" || scheme == "https" else { return .failure(.unsupportedSource) }
        let unsupportedHosts = ["youtube.com", "youtu.be"]
        guard !unsupportedHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else {
            return .failure(.unsupportedSource)
        }

        // VLC manages media redirects and segment requests. It cannot enforce an origin
        // boundary for arbitrary per-media headers, so only public client identifiers pass.
        var userAgent: String?
        for (name, value) in stream.behaviorHints?.proxyHeaders?.request ?? [:] {
            guard name.caseInsensitiveCompare("User-Agent") == .orderedSame, userAgent == nil,
                  value.range(of: "^(Stremio|VLC|Harbor)(/[0-9]{1,4}(\\.[0-9]{1,4}){0,3})?$",
                              options: .regularExpression) != nil,
                  !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                return .failure(.unsupportedHeaders)
            }
            userAgent = value
        }
        return .success(Self(url: url, userAgent: userAgent))
    }
}

enum PlaybackFailure: String {
    case startupTimeout, stalled, unavailable

    var message: String {
        switch self {
        case .startupTimeout: return HarborLocalization.text("This source took too long to start. Retry or choose a fresh source.")
        case .stalled: return HarborLocalization.text("Playback stopped receiving data. Check your connection or choose another source.")
        case .unavailable: return HarborLocalization.text("This source could not be opened. Its link may have expired or the format may be unsupported.")
        }
    }

    var canRetryAutomatically: Bool { self == .startupTimeout || self == .stalled }
}

struct PlaybackWatchdog {
    private(set) var started = false
    private var lastActivity: TimeInterval

    init(now: TimeInterval) { lastActivity = now }

    mutating func progressed(at now: TimeInterval) {
        started = true
        lastActivity = now
    }

    mutating func paused(at now: TimeInterval) { lastActivity = now }

    func failure(at now: TimeInterval, buffering: Bool) -> PlaybackFailure? {
        if !started, now - lastActivity >= 24 { return .startupTimeout }
        if started, buffering, now - lastActivity >= 30 { return .stalled }
        return nil
    }
}
