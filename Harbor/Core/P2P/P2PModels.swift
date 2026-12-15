import Foundation

enum StreamRoute: String, CaseIterable {
    case all = "All sources", direct = "Direct", debrid = "Debrid", cached = "Cached Debrid", p2p = "P2P"

    case unsupported = "Unavailable source"

    static func classify(_ raw: RawStream) -> Self {
        if TorrentSource.resolve(raw) != nil { return .p2p }
        guard case .success = StreamPlaybackRequest.resolve(raw) else { return .unsupported }
        let host = URL(string: raw.url ?? "")?.host?.lowercased() ?? ""
        let providers = ["real-debrid.com", "alldebrid.com", "torbox.app", "premiumize.me", "debrid-link.com"]
        let label = [raw.addonName, raw.name, raw.title, raw.description].compactMap { $0 }.joined(separator: " ").lowercased()
        let marked = label.range(of: "\\[(rd|ad|tb|pm|dl)\\+?\\]|\\b(real[- ]?debrid|alldebrid|torbox|premiumize|debrid-link)\\b", options: .regularExpression) != nil
        if marked || providers.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
            if raw.behaviorHints?.cached == true { return .cached }
            return .debrid
        }
        return .direct
    }

    func accepts(_ route: Self) -> Bool {
        self == .all || self == route || (self == .debrid && route == .cached)
    }
}

struct TorrentVideo: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let size: Int64

    var ext: String { (name as NSString).pathExtension.lowercased() }
    var mime: String? {
        ["mp4":"video/mp4", "m4v":"video/mp4", "mkv":"video/x-matroska", "mov":"video/quicktime",
         "avi":"video/x-msvideo", "webm":"video/webm", "ts":"video/mp2t", "m2ts":"video/mp2t"][ext]
    }
    var sample: Bool {
        name.range(of: "(?i)(^|[\\W_])(sample|trailer|preview)([\\W_]|$)", options: .regularExpression) != nil
    }

    static func preferred(_ videos: [Self], index: Int?, filename: String?, target: StreamTarget) -> Self? {
        let usable = videos.filter { !$0.sample && $0.size > 0 && $0.mime != nil }
        if let index, let file = usable.first(where: { $0.id == index }) { return file }
        if let filename {
            let matches = usable.filter { ($0.name as NSString).lastPathComponent == (filename as NSString).lastPathComponent }
            if matches.count == 1 { return matches[0] }
        }
        if let s = target.seasonNumber, let e = target.episodeNumber {
            let pattern = "(?i)(?<![a-z0-9])(?:s0*\(s)[ ._-]*e0*\(e)|0*\(s)x0*\(e))(?!\\d)"
            let matches = usable.filter { $0.name.range(of: pattern, options: .regularExpression) != nil }
            if matches.count == 1 { return matches[0] }
            if usable.contains(where: { $0.name.range(of: "(?i)s\\d+[\\W_]*e\\d+|\\d+x\\d+", options: .regularExpression) != nil }) { return nil }
        }
        return usable.count == 1 ? usable[0] : nil
    }
}

struct P2PPreferences: Codable, Equatable, Sendable {
    var enabled = false
    var prefer = false
    var automatic = false
    var showStats = true
    static func key(_ id: UUID) -> String { HarborProfiles.scoped("harbor.p2p.profile", for: id) }
    static func load(_ id: UUID) -> Self {
        guard let data = UserDefaults.standard.data(forKey: key(id)) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }
}

struct P2PLimits: Codable, Equatable, Sendable {
    static let key = "harbor.p2p.device"
    var cellular = false
    var dht = true
    var pex = true
    var local = false
    var connections = 40
    var down = 0
    var up = 128
    var metadataSeconds = 60
    var waitSeconds = 30
    var diskGiB = 8
    var prefetchMiB = 4
    var adaptive = true
    var clean = true

    static func load() -> Self {
        guard let bytes = UserDefaults.standard.data(forKey: key) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: bytes)) ?? Self()
    }
    static let mib: Int64 = 1 << 20
    var quota: Int64 { Int64(min(128, max(1, diskGiB))) * 1024 * Self.mib }
    func window(rate: Int, bytesPerSecond: Double, constrained: Bool) -> Int64 {
        let base = Int64(max(1, min(32, prefetchMiB))) * Self.mib
        if constrained { return min(2 * Self.mib, base) }
        guard adaptive else { return base }
        let demand = bytesPerSecond.isFinite && bytesPerSecond > 0 ? bytesPerSecond : Double(base) / 8
        let seconds: Double = Double(rate) < demand ? 16 : 8
        return Int64(min(Double(32 * Self.mib), max(Double(base), seconds * demand)))
    }
}

enum P2PFailure: String, Error {
    case offline = "P2P needs an allowed network. Check Wi-Fi and cellular settings."
    case peers = "No peers connected before the timeout."
    case metadata = "Could not retrieve torrent metadata in time."
    case invalid = "Invalid magnet or damaged torrent."
    case video = "No supported video file was found."
    case space = "Not enough free space or P2P cache capacity."
    case slow = "The requested video pieces did not arrive in time."
    case unavailable = "The verified video data could not be read."
    case server = "Local streaming could not start."
    case engine = "The P2P engine stopped unexpectedly."
    case interrupted = "P2P stopped after a network, background or temperature change."
    case selectionTimeout = "File selection timed out. Choose the torrent again."
    case busy = "Another torrent is already active."
}
