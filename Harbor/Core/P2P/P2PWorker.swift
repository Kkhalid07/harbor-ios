import Foundation

enum TorrentStorage {
    static var root: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HarborP2P", isDirectory: true)
    }

    static func usage(_ directory: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            if let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true {
                total += Int64(values.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }

    static func prune(keeping: URL?, target: Int64, root: URL = TorrentStorage.root) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        let dirs = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
        let old = dirs.filter { UUID(uuidString: $0.lastPathComponent) != nil && $0.lastPathComponent != keeping?.lastPathComponent }
        func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        var total = usage(root)
        for dir in old.sorted(by: { date($0) < date($1) }) where target == 0 || total > target {
            let bytes = usage(dir)
            try manager.removeItem(at: dir)
            total -= bytes
        }
    }

    static func check(_ directory: URL, required: Int64) throws {
        let values = try directory.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        guard Int64(values.volumeAvailableCapacity ?? 0) >= required + 128 * P2PLimits.mib else { throw P2PFailure.space }
    }
}

private final class NoTorrentRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct TorrentMetrics {
    var native = HPStats()
    var disk: Int64 = 0
    var requests = 0
    var waits = 0
    var waitSeconds: Double = 0
    var seekMs: Int?
    var time: Double { ProcessInfo.processInfo.systemUptime }
}

// Only this actor touches the native handle. Disk reads return immediately when a piece is pending.
actor P2PWorker {
    private let directory: URL
    private let cacheRoot: URL
    private let limits: P2PLimits
    private var handle: UnsafeMutableRawPointer?
    private var fetch: URLSession?
    private var selected: TorrentVideo?
    private var closed = false
    private var metrics = TorrentMetrics()
    private var lastDiskCheck: Double = -10
    private var nextWindow: Int64 = 0
    private var position: Int64 = 0
    private var demand = 0.0
    private var constrained = false
    private var paused = false
    private var pauseLimit: Int64 = 0
    private var refreshWindow = true
    private var lastConnectionLimit: Int32 = 0
    private var failure: P2PFailure?
    private var activeRequest: UUID?

    init(limits: P2PLimits, cacheRoot: URL = TorrentStorage.root) {
        self.limits = limits
        self.cacheRoot = cacheRoot
        directory = cacheRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private func metadata(_ url: URL) async throws -> String {
        if url.scheme?.lowercased() == "magnet" {
            return "magnet:" + String(url.absoluteString.dropFirst(7))
        }
        let maxBytes = 8 * 1024 * 1024
        var data = Data()
        if url.isFileURL {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            data = try file.read(upToCount: maxBytes + 1) ?? Data()
        } else {
            guard url.scheme?.lowercased() == "https" else { throw P2PFailure.invalid }
            let config = URLSessionConfiguration.ephemeral
            config.allowsCellularAccess = limits.cellular
            config.httpShouldSetCookies = false
            config.urlCredentialStorage = nil
            config.timeoutIntervalForResource = Double(limits.metadataSeconds)
            let session = URLSession(configuration: config, delegate: NoTorrentRedirects(), delegateQueue: nil)
            fetch = session
            defer { session.invalidateAndCancel(); fetch = nil }
            let (bytes, response) = try await session.bytes(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, response.expectedContentLength <= Int64(maxBytes) else { throw P2PFailure.invalid }
            for try await byte in bytes {
                if data.count >= maxBytes { throw P2PFailure.invalid }
                data.append(byte)
            }
        }
        try Task.checkCancellation()
        guard !closed, data.first == 100, data.count <= maxBytes else { throw P2PFailure.invalid }
        let destination = directory.appendingPathComponent("input.torrent")
        try data.write(to: destination, options: .atomic)
        return destination.path
    }

    func start(_ url: URL, interface: String) async throws {
        guard !closed, handle == nil else { throw P2PFailure.busy }
        try TorrentStorage.prune(keeping: nil, target: limits.clean ? 0 : limits.quota, root: cacheRoot)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try TorrentStorage.check(directory, required: 16 * P2PLimits.mib)
        let source = try await metadata(url)
        try Task.checkCancellation()
        guard !closed else { throw CancellationError() }
        var cfg = HPConfig()
        cfg.connections = Int32(max(8, min(limits.connections, 120)))
        cfg.downKiB = Int32(max(0, min(limits.down, 65536)))
        cfg.upKiB = Int32(max(0, min(limits.up, 65536)))
        cfg.dht = limits.dht ? 1 : 0
        cfg.pex = limits.pex ? 1 : 0
        cfg.lsd = limits.local ? 1 : 0
        handle = hp_open(source, directory.path, interface, cfg)
        // Only remove our private staging copy, never the imported document.
        if url.scheme?.lowercased() != "magnet" {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent("input.torrent"))
        }
        if handle == nil { throw P2PFailure.invalid }
    }

    func sample(constrained: Bool) throws -> TorrentMetrics {
        if let failure { throw failure }
        guard let handle, hp_status(handle, &metrics.native) == 0 else { throw P2PFailure.engine }
        if self.constrained != constrained { refreshWindow = true }
        self.constrained = constrained
        let count = Int32(min(constrained ? 12 : 120, max(8, limits.connections)))
        if count != lastConnectionLimit { hp_limit(handle, count); lastConnectionLimit = count }
        if metrics.time - lastDiskCheck >= 3 {
            try TorrentStorage.check(directory, required: 32 * P2PLimits.mib)
            metrics.disk = TorrentStorage.usage(directory)
            guard metrics.disk <= limits.quota else { throw P2PFailure.space }
            lastDiskCheck = metrics.time
        }
        if refreshWindow, let selected, position < selected.size {
            _ = try updateWindow(position, prime: false)
        }
        return metrics
    }

    func videos() throws -> [TorrentVideo] {
        guard let handle else { throw CancellationError() }
        var result: [TorrentVideo] = []
        var name = [CChar](repeating: 0, count: 2048)
        for index in 0..<metrics.native.files {
            let size = hp_file(handle, index, &name, 2048)
            if size <= 0 { continue }
            let file = TorrentVideo(id: Int(index), name: String(cString: name), size: size)
            if file.mime != nil { result.append(file) }
        }
        if result.isEmpty { throw P2PFailure.video }
        return result
    }

    func select(_ file: TorrentVideo) throws -> Int64 {
        guard let handle, selected == nil else { throw CancellationError() }
        guard file.size > 0, file.size <= limits.quota else { throw P2PFailure.space }
        let reserve = file.size + 2 * Int64(metrics.native.pieceBytes) + 12 * P2PLimits.mib
        guard reserve <= limits.quota else { throw P2PFailure.space }
        try TorrentStorage.prune(keeping: directory, target: limits.quota - reserve, root: cacheRoot)
        try TorrentStorage.check(directory, required: reserve)
        guard hp_select(handle, Int32(file.id)) == 0 else { throw P2PFailure.video }
        selected = file
        // Limit the startup gate even when a large read-ahead was selected.
        return min(file.size, min(Int64(metrics.native.pieceBytes) * 512, min(window, 2 * P2PLimits.mib)))
    }

    private var window: Int64 {
        limits.window(rate: Int(metrics.native.down), bytesPerSecond: demand, constrained: constrained || paused)
    }

    func transport(paused: Bool, duration: Double) {
        if paused != self.paused {
            refreshWindow = true
            if paused { pauseLimit = position + 2 * P2PLimits.mib }
        }
        self.paused = paused
        if duration.isFinite, duration > 0, let selected { demand = Double(selected.size) / duration }
    }

    func updateWindow(_ offset: Int64, prime: Bool) throws -> Int64 {
        guard let handle else { throw CancellationError() }
        let length = min(window, Int64(metrics.native.pieceBytes) * 512)
        let ready = hp_window(handle, offset, length, prime ? 1 : 0)
        if ready < 0 { throw P2PFailure.unavailable }
        refreshWindow = false
        nextWindow = offset + max(1, length / 3)
        return ready
    }

    func request(id: UUID, head: Bool) {
        metrics.requests += 1
        if !head { activeRequest = id; refreshWindow = true }
    }

    func read(id: UUID, offset: Int64, count: Int) async throws -> Data {
        var start = metrics.time
        let jumped = offset != position
        var buffer = Data(count: min(count, 128 * 1024))
        let capacity = Int32(buffer.count)
        var waiting = false
        while !Task.isCancelled, let handle, activeRequest == id {
            if paused && offset >= pauseLimit && offset == position {
                try await Task.sleep(nanoseconds: 100_000_000)
                start = metrics.time
                continue
            }
            if refreshWindow || offset != position || offset >= nextWindow {
                _ = try updateWindow(offset, prime: false)
            }
            if offset != position && paused { pauseLimit = offset + 2 * P2PLimits.mib }
            position = offset
            let n = buffer.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
                hp_read(handle, offset, bytes.bindMemory(to: UInt8.self).baseAddress, capacity)
            }
            if n < 0 { failure = .unavailable; throw P2PFailure.unavailable }
            let elapsed = metrics.time - start
            if n > 0 {
                position += Int64(n)
                if jumped { metrics.seekMs = Int(elapsed * 1000) }
                if waiting { metrics.waitSeconds += elapsed }
                buffer.count = Int(n)
                return buffer
            }
            if elapsed > 0.25, !waiting { waiting = true; metrics.waits += 1 }
            if elapsed >= Double(limits.waitSeconds) { failure = .slow; throw P2PFailure.slow }
            try await Task.sleep(nanoseconds: elapsed < 0.1 ? 10_000_000 : 100_000_000)
        }
        throw CancellationError()
    }

    func close() {
        closed = true
        fetch?.invalidateAndCancel()
        fetch = nil
        if let handle { hp_close(handle); self.handle = nil }
        if limits.clean { try? FileManager.default.removeItem(at: directory) }
    }
}
