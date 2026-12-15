import Foundation

struct SubtitleCue: Identifiable, Equatable, Sendable {
    let id: Int
    let start: TimeInterval
    let text: String

    static let formats = ["srt", "vtt", "ass", "ssa"]
    static let maximumBytes = 8 * 1024 * 1024
    static let maximumOffset: TimeInterval = 300

    static func offset(playbackPosition: TimeInterval, cueStart: TimeInterval) -> TimeInterval? {
        let offset = playbackPosition - cueStart
        return offset.isFinite && abs(offset) <= maximumOffset ? offset : nil
    }

    static func read(from url: URL) throws -> [Self] {
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }
        guard let data = try reader.read(upToCount: maximumBytes + 1),
              !data.isEmpty, data.count <= maximumBytes else { return [] }
        try Task.checkCancellation()
        return parse(data, format: url.pathExtension)
    }

    static func parse(_ data: Data, format: String) -> [Self] {
        guard data.count <= maximumBytes, formats.contains(format.lowercased()) else { return [] }
        let utf16BOM = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
        guard let text = String(data: data, encoding: utf16BOM ? .utf16 : .utf8) else { return [] }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var result: [Self] = []
        if format.lowercased() == "ass" || format.lowercased() == "ssa" {
            var fields: [String] = []
            var inEvents = false
            for line in lines {
                if Task.isCancelled || result.count >= 20_000 { break }
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = trimmed.lowercased()
                if lower.hasPrefix("[") {
                    inEvents = lower == "[events]"
                    fields = []
                } else if inEvents, lower.hasPrefix("format:") {
                    fields = lower.dropFirst(7).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                } else if inEvents, lower.hasPrefix("dialogue:"), let start = fields.firstIndex(of: "start"),
                          fields.last == "text" {
                    let values = trimmed.dropFirst(9).split(separator: ",", maxSplits: fields.count - 1, omittingEmptySubsequences: false)
                    if values.count == fields.count, let timestamp = seconds(String(values[start])), let rawText = values.last {
                        append(timestamp, String(rawText), to: &result)
                    }
                }
            }
        } else {
            var index = 0
            while index < lines.count, result.count < 20_000, !Task.isCancelled {
                let timing = lines[index].components(separatedBy: "-->")
                index += 1
                guard timing.count == 2, let timestamp = seconds(timing[0]),
                      let end = timing[1].split(whereSeparator: \.isWhitespace).first.flatMap({ seconds(String($0)) }),
                      end >= timestamp else { continue }
                var text: [String] = []
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).isEmpty,
                      !lines[index].contains("-->") {
                    if text.count < 4 { text.append(String(lines[index].prefix(220))) }
                    index += 1
                }
                append(timestamp, text.joined(separator: " "), to: &result)
            }
        }
        return result.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    private static func append(_ timestamp: TimeInterval, _ raw: String, to result: inout [Self]) {
        let text = String(raw.prefix(880)).replacingOccurrences(of: "\\N", with: " ")
            .replacingOccurrences(of: "\\n", with: " ")
            .replacingOccurrences(of: "<[^>]*>|\\{[^}]*\\}", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { result.append(Self(id: result.count, start: timestamp, text: text)) }
    }

    private static func seconds(_ value: String) -> TimeInterval? {
        let pieces = value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            .split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(pieces.count), let rawSeconds = pieces.last,
              let seconds = Double(rawSeconds), seconds.isFinite, (0..<60).contains(seconds),
              let minutes = Int(pieces[pieces.count - 2]), (0..<60).contains(minutes) else { return nil }
        let hours = pieces.count == 3 ? Int(pieces[0]) : 0
        guard let hours, (0...1000).contains(hours) else { return nil }
        return Double(hours * 3600 + minutes * 60) + seconds
    }
}
