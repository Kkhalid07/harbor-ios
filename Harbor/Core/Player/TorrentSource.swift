import Foundation

/// Validates Stremio torrent descriptors without starting a session or contacting a peer.
struct TorrentSource: Equatable, Sendable {
    let magnet: URL
    let fileIndex: Int?

    static func resolve(_ stream: RawStream) -> Self? {
        guard stream.fileIdx.map({ $0 >= 0 && $0 <= Int32.max }) ?? true else { return nil }
        if let raw = stream.url, !raw.isEmpty {
            guard raw.count <= 8192, !raw.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
                  let components = URLComponents(string: raw), components.scheme?.lowercased() == "magnet",
                  components.host == nil, components.path.isEmpty, components.fragment == nil,
                  components.queryItems?.contains(where: {
                      guard $0.name == "xt", let topic = $0.value else { return false }
                      return topic.lowercased().hasPrefix("urn:btih:") && validHash(String(topic.dropFirst(9)))
                  }) == true, let url = components.url else { return nil }
            return Self(magnet: url, fileIndex: stream.fileIdx)
        }
        guard let hash = stream.infoHash, validHash(hash) else { return nil }
        var components = URLComponents()
        components.scheme = "magnet"
        components.queryItems = [URLQueryItem(name: "xt", value: "urn:btih:\(hash)")]
        guard let url = components.url else { return nil }
        return Self(magnet: url, fileIndex: stream.fileIdx)
    }

    private static func validHash(_ hash: String) -> Bool {
        hash.range(of: "^(?:[0-9A-Fa-f]{40}|[A-Za-z2-7]{32})$", options: .regularExpression) != nil
    }
}

/// A single HTTP byte range. Empty, malformed, or multipart requests are rejected.
struct TorrentByteRange: Equatable {
    let first: Int64
    let last: Int64

    static func parse(_ header: String?, size: Int64) -> Self? {
        guard size > 0 else { return nil }
        guard let header else { return Self(first: 0, last: size - 1) }
        guard header.hasPrefix("bytes="), header.count <= 48 else { return nil }
        let ends = header.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
        guard ends.count == 2,
              ends.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        if ends[0].isEmpty {
            guard let suffix = Int64(ends[1]), suffix > 0 else { return nil }
            return Self(first: size - min(suffix, size), last: size - 1)
        }
        guard let first = Int64(ends[0]), first < size else { return nil }
        if ends[1].isEmpty { return Self(first: first, last: size - 1) }
        guard let last = Int64(ends[1]), last >= first else { return nil }
        return Self(first: first, last: min(last, size - 1))
    }
}