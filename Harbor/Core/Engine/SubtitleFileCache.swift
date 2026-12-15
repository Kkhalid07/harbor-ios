import Foundation

final class SubtitleUse: @unchecked Sendable {
    let id = UUID()
    private let lock = NSLock()
    private var active = true

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    func close() {
        lock.lock()
        active = false
        lock.unlock()
    }
}

actor SubtitleFileCache {
    static let shared = SubtitleFileCache()

    private struct Download {
        let task: Task<URL, Error>
        var waiters: Set<UUID>
    }

    private let session: URLSession
    private let directory: URL
    private let capacity: Int
    private var files: [URL: URL] = [:]
    private var downloads: [URL: Download] = [:]
    private var pins: [URL: [UUID: SubtitleUse]] = [:]

    init(session: URLSession = .shared, directory: URL? = nil, capacity: Int = 48 * 1024 * 1024) {
        self.session = session
        self.capacity = capacity
        self.directory = directory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("HarborSubtitles", isDirectory: true)
    }

    func file(for remote: URL, use: SubtitleUse? = nil) async throws -> URL {
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let file = files[remote], FileManager.default.fileExists(atPath: file.path) {
            try retain(file, for: use)
            return file
        }

        let waiter = UUID()
        let task: Task<URL, Error>
        if var download = downloads[remote] {
            download.waiters.insert(waiter)
            downloads[remote] = download
            task = download.task
        } else {
            task = Task { [session] in
                let (temporary, response) = try await session.download(from: remote)
                defer { try? FileManager.default.removeItem(at: temporary) }
                try Task.checkCancellation()
                try HTTPResponse.validate(response)
                let size = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard (1...(8 * 1024 * 1024)).contains(size) else { throw StremioAPIError.decoding }
                try makeRoom(for: size)
                let ext = remote.pathExtension.lowercased()
                let supported = ["srt", "vtt", "ass", "ssa", "sub"]
                let file = directory.appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(supported.contains(ext) ? ext : "srt")
                try FileManager.default.moveItem(at: temporary, to: file)
                files[remote] = file
                return file
            }
            downloads[remote] = Download(task: task, waiters: [waiter])
        }

        return try await withTaskCancellationHandler {
            defer { release(waiter, for: remote) }
            let file = try await task.value
            try Task.checkCancellation()
            try retain(file, for: use)
            return file
        } onCancel: {
            Task { await self.release(waiter, for: remote) }
        }
    }

    func importFile(_ source: URL, use: SubtitleUse) throws -> URL {
        try Task.checkCancellation()
        let format = source.pathExtension.lowercased()
        guard source.isFileURL, SubtitleCue.formats.contains(format), use.isActive else {
            throw CocoaError(.fileReadUnknown)
        }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var data: Data?
        var readError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            do {
                let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard metadata.isRegularFile == true, let size = metadata.fileSize,
                      (1...SubtitleCue.maximumBytes).contains(size) else {
                    throw CocoaError(.fileReadTooLarge)
                }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                data = try handle.read(upToCount: SubtitleCue.maximumBytes + 1)
            } catch {
                readError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let readError { throw readError }
        try Task.checkCancellation()
        guard let data, (1...SubtitleCue.maximumBytes).contains(data.count), use.isActive else {
            throw CocoaError(.fileReadUnknown)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try makeRoom(for: data.count)
        let local = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(format)
        try data.write(to: local, options: .atomic)
        do {
            try retain(local, for: use)
        } catch {
            try? FileManager.default.removeItem(at: local)
            throw error
        }
        return local
    }

    private func retain(_ file: URL, for use: SubtitleUse?) throws {
        if let use {
            guard use.isActive else { throw CancellationError() }
            pins[file, default: [:]][use.id] = use
        }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
    }

    private func release(_ waiter: UUID, for remote: URL) {
        guard var download = downloads[remote], download.waiters.remove(waiter) != nil else { return }
        if download.waiters.isEmpty {
            downloads[remote] = nil
            download.task.cancel()
        } else {
            downloads[remote] = download
        }
    }

    func storedBytes() -> Int {
        cachedEntries().reduce(0) { $0 + $1.size }
    }

    func clearUnused() {
        pins = pins.mapValues { $0.filter { $0.value.isActive } }.filter { !$0.value.isEmpty }
        let pending = Set(downloads.keys.compactMap { files[$0] })
        for entry in cachedEntries() where pins[entry.url] == nil && !pending.contains(entry.url) {
            if (try? FileManager.default.removeItem(at: entry.url)) != nil {
                files = files.filter { $0.value != entry.url }
            }
        }
    }

    private func cachedEntries() -> [(url: URL, size: Int)] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            return (url, values.fileSize ?? 0)
        }
    }

    private func makeRoom(for incoming: Int) throws {
        pins = pins.mapValues { $0.filter { $0.value.isActive } }.filter { !$0.value.isEmpty }
        let pendingFiles = Set(downloads.keys.compactMap { files[$0] })
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let entries = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys)
        ).compactMap { url -> (url: URL, size: Int, date: Date)? in
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }.sorted { $0.date < $1.date }
        let deadline = Date().addingTimeInterval(-48 * 60 * 60)
        var total = entries.reduce(incoming) { $0 + $1.size }
        for entry in entries where entry.date < deadline || total > capacity {
            guard pins[entry.url] == nil, !pendingFiles.contains(entry.url) else { continue }
            do {
                try FileManager.default.removeItem(at: entry.url)
                files = files.filter { $0.value != entry.url }
                total -= entry.size
            } catch {
                continue
            }
        }
        guard total <= capacity else { throw CocoaError(.fileWriteOutOfSpace) }
    }
}
