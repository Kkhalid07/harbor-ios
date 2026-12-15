import Foundation
import Network

struct TorrentHTTPResponse {
    let status: Int
    let head: Bool
    let range: TorrentByteRange?

    static func parse(_ text: String, path: String, size: Int64) -> Self {
        let reject = Self(status: 404, head: true, range: nil)
        guard text.utf8.count <= 8192, text.hasSuffix("\r\n\r\n") else { return reject }
        let lines = text.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ")
        guard parts.count == 3, parts[1] == path, parts[2] == "HTTP/1.1" || parts[2] == "HTTP/1.0",
              parts[0] == "GET" || parts[0] == "HEAD" else { return reject }
        var value: String?
        for line in lines.dropFirst() where !line.isEmpty {
            let pair = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { return reject }
            let key = pair[0].lowercased()
            if key == "range" {
                guard value == nil else { return reject }
                value = pair[1].trimmingCharacters(in: .whitespaces)
            } else if key == "transfer-encoding" || key == "content-length" && pair[1].trimmingCharacters(in: .whitespaces) != "0" {
                return reject
            }
        }
        guard let range = TorrentByteRange.parse(value, size: size) else {
            return Self(status: 416, head: true, range: nil)
        }
        return Self(status: value == nil ? 200 : 206, head: parts[0] == "HEAD", range: range)
    }

    func header(file: TorrentVideo) -> Data {
        let reason = [200:"OK", 206:"Partial Content", 404:"Not Found", 416:"Range Not Satisfiable"][status] ?? "Error"
        var fields = ["HTTP/1.1 \(status) \(reason)", "Connection: close", "Cache-Control: no-store", "Accept-Ranges: bytes"]
        if let range {
            fields.append("Content-Type: " + (file.mime ?? "application/octet-stream"))
            fields.append("Content-Length: \(range.last - range.first + 1)")
            if status == 206 { fields.append("Content-Range: bytes \(range.first)-\(range.last)/\(file.size)") }
        } else {
            fields.append("Content-Length: 0")
            if status == 416 { fields.append("Content-Range: bytes */\(file.size)") }
        }
        return Data((fields.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }
}

actor TorrentHTTPServer {
    private let queue = DispatchQueue(label: "site.harbor.p2p.http", qos: .userInitiated)
    private let worker: P2PWorker
    private let file: TorrentVideo
    private let path: String
    private var listener: NWListener?
    private var clients: [UUID: NWConnection] = [:]
    private var reads: [UUID: Task<Void, Never>] = [:]
    private var current: UUID?
    private var port: UInt16?
    private var failed = false

    init(worker: P2PWorker, file: TorrentVideo) {
        self.worker = worker
        self.file = file
        path = "/\(UUID().uuidString)/video." + file.ext
    }

    func start() async throws -> URL {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        parameters.requiredInterfaceType = .loopback
        let server = try NWListener(using: parameters)
        listener = server
        server.newConnectionHandler = { [weak self] connection in
            Task {
                guard let self else { connection.cancel(); return }
                await self.accept(connection)
            }
        }
        server.stateUpdateHandler = { [weak self] state in
            Task { await self?.changed(state) }
        }
        server.start(queue: queue)
        for _ in 0..<100 {
            if failed || listener == nil { break }
            if let port, let url = URL(string: "http://127.0.0.1:\(port)" + path) { return url }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        throw P2PFailure.server
    }

    private func changed(_ state: NWListener.State) {
        switch state {
        case .ready: port = listener?.port?.rawValue
        case .failed: failed = true
        default: break
        }
    }

    private func accept(_ socket: NWConnection) {
        guard listener != nil, clients.count < 6,
              case let .hostPort(.ipv4(address), _) = socket.endpoint, address.rawValue == Data([127, 0, 0, 1]) else {
            socket.cancel()
            return
        }
        let id = UUID()
        clients[id] = socket
        socket.start(queue: queue)
        reads[id] = Task<Void, Never> { [weak self] in
            guard let self else { socket.cancel(); return }
            await self.serve(id, socket: socket)
        }
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in
            Task { await self?.expireHeader(id) }
        }
    }

    private func expireHeader(_ id: UUID) {
        if current != id { drop(id) }
    }

    private func receive(_ socket: NWConnection) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            socket.receive(minimumIncompleteLength: 1, maximumLength: 8192) { bytes, _, _, error in
                if error == nil, let bytes, !bytes.isEmpty { continuation.resume(returning: bytes) }
                else { continuation.resume(throwing: P2PFailure.server) }
            }
        }
    }

    private func send(_ bytes: Data, to socket: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            socket.send(content: bytes, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            })
        }
    }

    private func serve(_ id: UUID, socket: NWConnection) async {
        defer { drop(id) }
        do {
            var data = Data()
            let end = Data("\r\n\r\n".utf8)
            while data.range(of: end) == nil {
                try Task.checkCancellation()
                data.append(try await receive(socket))
                guard data.count <= 8192 else { return }
            }
            try Task.checkCancellation()
            let response = TorrentHTTPResponse.parse(String(decoding: data, as: UTF8.self), path: path, size: file.size)
            if !response.head {
                if let current { drop(current) }
                current = id
            }
            await worker.request(id: id, head: response.head)
            try await send(response.header(file: file), to: socket)
            guard let range = response.range, !response.head else { return }
            var offset = range.first
            while current == id, offset <= range.last {
                try Task.checkCancellation()
                let count = Int(min(131072, range.last - offset + 1))
                let chunk = try await worker.read(id: id, offset: offset, count: count)
                try await send(chunk, to: socket)
                offset += Int64(chunk.count)
            }
        } catch { return } // VLC may abandon a request at any time when seeking.
    }

    private func drop(_ id: UUID) {
        clients.removeValue(forKey: id)?.cancel()
        reads.removeValue(forKey: id)?.cancel()
        if current == id { current = nil }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for id in Array(clients.keys) { drop(id) }
    }
}
