import Combine
import Foundation
import Network
import UIKit

@MainActor
final class P2PEngine: ObservableObject {
    static let shared = P2PEngine()
    static let interrupted = Notification.Name("Harbor.P2P.interrupted")
    @Published private(set) var owner: UUID?
    @Published private(set) var phase = "Idle"
    @Published private(set) var files: [TorrentVideo] = []
    @Published private(set) var stats = TorrentMetrics()
    @Published private(set) var lastFailure: P2PFailure?
    @Published private(set) var clearing = false
    private var choice: TorrentVideo?
    private var worker: P2PWorker?
    private var server: TorrentHTTPServer?
    private var network: NWPathMonitor?
    private var setupTask: Task<Void, Error>?
    private var interface: String?
    private var polling: Task<Void, Never>?
    private var cleanup: Task<Void, Never>?
    private var profile: UUID?
    private var generation: UUID?
    private var started = 0.0
    private var durations: [String: Int] = [:]
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var observers = Set<AnyCancellable>()

    private init() {
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.interrupt(.interrupted) }
            .store(in: &observers)
        HarborProfiles.shared.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, let profile = self.profile, profile != HarborProfiles.shared.activeID else { return }
            self.interrupt(.interrupted)
        }.store(in: &observers)
    }

    private func check(_ id: UUID) throws {
        try Task.checkCancellation()
        guard owner == id else { throw lastFailure ?? .interrupted }
        guard let profile, profile == HarborProfiles.shared.activeID, P2PPreferences.load(profile).enabled,
              generation == AuthStore.shared.generation,
              UIApplication.shared.applicationState != .background,
              ProcessInfo.processInfo.thermalState != .critical else { throw P2PFailure.interrupted }
    }

    private var constrained: Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled || ProcessInfo.processInfo.thermalState == .serious
    }

    private func connect(_ id: UUID, cellular: Bool) async throws -> String {
        let monitor = NWPathMonitor()
        network = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let allowed = path.availableInterfaces.first { item in
                (item.type == .wifi || (cellular && item.type == .cellular)) && path.usesInterfaceType(item.type)
            }
            let name = path.status == .satisfied ? allowed?.name : nil
            Task { @MainActor in
                guard let self, self.owner == id else { return }
                if let old = self.interface, old != name { self.interrupt(.offline) }
                else { self.interface = name }
            }
        }
        monitor.start(queue: DispatchQueue(label: "site.harbor.p2p.path"))
        for _ in 0..<30 {
            try check(id)
            if let interface { return interface }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw P2PFailure.offline
    }

    func select(_ video: TorrentVideo) {
        if files.contains(video) { choice = video }
    }

    private func sample(_ client: P2PWorker, id: UUID) async throws {
        try check(id)
        let snapshot = try await client.sample(constrained: constrained)
        try check(id)
        stats = snapshot
    }

    func prepare(_ input: TorrentSource, target: StreamTarget, filename: String?) async throws -> (URL, String) {
        let id = target.playbackSessionId
        let current = HarborProfiles.shared.activeID
        guard P2PPreferences.load(current).enabled, owner == nil, !clearing else { throw P2PFailure.busy }
        owner = id
        profile = current
        generation = AuthStore.shared.generation
        started = now
        phase = "Connecting to peers"
        durations = [:]
        lastFailure = nil
        stats = TorrentMetrics()
        let limits = P2PLimits.load()
        do {
            await cleanup?.value
            try check(id)
            let device = try await connect(id, cellular: limits.cellular)
            try check(id)
            let client = P2PWorker(limits: limits)
            worker = client
            phase = "Fetching torrent metadata"
            let began = now
            let setup = Task { try await client.start(input.magnet, interface: device) }
            setupTask = setup
            try await setup.value
            try check(id)
            setupTask = nil
            while true {
                try await sample(client, id: id)
                if stats.native.files > 0 { break }
                if now - began >= Double(limits.metadataSeconds) {
                    throw stats.native.peers == 0 ? P2PFailure.peers : P2PFailure.metadata
                }
                try await Task.sleep(nanoseconds: 500_000_000)
            }
            durations["metadata"] = Int((now - began) * 1000)
            phase = "Choose video file"
            let videos = try await client.videos()
            try check(id)
            let match = await Task.detached(priority: .userInitiated) {
                TorrentVideo.preferred(videos, index: input.fileIndex, filename: filename, target: target)
            }.value
            try check(id)
            choice = match
            if choice == nil { files = videos }
            let decisionStart = now
            while choice == nil {
                try await Task.sleep(nanoseconds: 300_000_000)
                try check(id)
                if now - decisionStart > 300 { throw P2PFailure.selectionTimeout }
            }
            guard let video = choice else { throw P2PFailure.video }
            files = []
            phase = "Preparing video buffer"
            let needed = try await client.select(video)
            let buffering = now
            while true {
                try check(id)
                let ready = try await client.updateWindow(0, prime: true)
                try await sample(client, id: id)
                if ready >= needed { break }
                if now - buffering >= Double(limits.waitSeconds) {
                    throw stats.native.peers == 0 && ready == 0 ? P2PFailure.peers : P2PFailure.slow
                }
                try await Task.sleep(nanoseconds: 400_000_000)
            }
            durations["playable data"] = Int((now - started) * 1000)
            phase = "Starting playback"
            let http = TorrentHTTPServer(worker: client, file: video)
            server = http
            let url: URL
            do { url = try await http.start() }
            catch { throw P2PFailure.server }
            try check(id)
            polling = Task { [weak self] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: 1_000_000_000)
                        try await self?.sample(client, id: id)
                    } catch {
                        if self?.owner == id { self?.interrupt(error as? P2PFailure ?? .engine) }
                        return
                    }
                }
            }
            return (url, video.name)
        } catch {
            let fallback: P2PFailure = error is URLError ? .offline : .engine
            let reason: P2PFailure = (error as? P2PFailure) ?? lastFailure ?? fallback
            if owner == id { stop(id, error: reason) }
            throw reason
        }
    }

    func transport(_ id: UUID, paused: Bool, duration: Double) {
        guard owner == id, let worker else { return }
        Task { await worker.transport(paused: paused, duration: duration) }
    }

    func firstFrame(_ id: UUID) {
        guard owner == id else { return }
        durations["first frame"] = Int((now - started) * 1000)
        phase = "Streaming"
    }

    private func interrupt(_ error: P2PFailure) {
        guard let owner else { return }
        stop(owner, error: error)
        NotificationCenter.default.post(name: Self.interrupted, object: owner)
    }

    func stop(_ id: UUID, error: P2PFailure? = nil) {
        guard owner == id else { return }
        setupTask?.cancel()
        setupTask = nil
        polling?.cancel()
        polling = nil
        network?.cancel()
        network = nil
        interface = nil
        let http = server
        let native = worker
        server = nil
        worker = nil
        profile = nil
        generation = nil
        choice = nil
        files = []
        owner = nil
        lastFailure = error
        phase = error?.rawValue ?? "Idle"
        let pending = cleanup
        let closing = now
        cleanup = Task {
            await pending?.value
            await http?.stop()
            await native?.close()
            if self.owner == nil {
                self.durations["cleanup"] = Int((self.now - closing) * 1000)
                PerformanceDiagnostics.shared.recordPlaybackClosedMemory()
            }
        }
    }

    func clear() async throws {
        guard owner == nil, !clearing else { throw P2PFailure.busy }
        clearing = true
        defer { clearing = false }
        await cleanup?.value
        try await Task.detached(priority: .utility) { try TorrentStorage.prune(keeping: nil, target: 0) }.value
    }

    var report: String {
        let n = stats.native
        let times = durations.keys.sorted().map { "\($0)=\(durations[$0] ?? 0)ms" }.joined(separator: " ")
        return [
            "P2P: \(phase), active=\(owner == nil ? 0 : 1) \(times)",
            "Last sample: peers=\(n.peers) connected seeds=\(n.seeds) down/up B/s=\(n.down)/\(n.up) payload B=\(n.received)/\(n.sent)",
            "HTTP requests=\(stats.requests) disk B=\(stats.disk) bridge buffer B=\(n.memory) contiguous B=\(n.ready)",
            "Read waits >250ms=\(stats.waits) completed waits s=\(stats.waitSeconds) piece read ms=\(n.pieceMs >= 0 ? String(n.pieceMs) : "-") range seek ms=\(stats.seekMs.map(String.init) ?? "-")"
        ].joined(separator: "\n")
    }
}
