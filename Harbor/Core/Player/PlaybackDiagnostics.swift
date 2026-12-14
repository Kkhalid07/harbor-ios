import Combine
import Foundation

@MainActor
final class PlaybackDiagnostics: ObservableObject {
    static let shared = PlaybackDiagnostics()
    @Published private(set) var metrics: [String: Int] = [:]
    @Published private(set) var failure: String?
    @Published private(set) var engine: String?
    @Published private(set) var codecs: [String: String] = [:]
    @Published private(set) var discoveryMetrics: [String: Int] = [:]
    private var discovery = UUID()
    private var session: Session?

    private struct Session {
        let start: TimeInterval
        let initialHangEvents: Int
        var bufferingStarted: TimeInterval?
        var bufferingCount = 0
        var bufferingMilliseconds = 0
        var peakMemory: UInt64?
        var lastMemorySample: TimeInterval
    }

    func beginDiscovery() -> UUID {
        discovery = UUID()
        discoveryMetrics = [:]
        return discovery
    }

    func discoveryTime(_ key: String, milliseconds: Int, token: UUID) {
        guard discovery == token else { return }
        discoveryMetrics[key] = milliseconds
    }

    func beginPlayback(engine: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        self.engine = engine
        codecs = [:]
        metrics = ["Reconnection attempts": 0]
        failure = nil
        let footprint = HarborMemory.footprint()
        session = Session(start: now, initialHangEvents: PerformanceDiagnostics.shared.hangEvents,
                          peakMemory: footprint, lastMemorySample: now)
        if let footprint { metrics["Memory before playback (bytes)"] = Int(clamping: footprint) }
    }

    func observe(state: PlaybackState, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard var session else { return }
        if state == .buffering {
            if session.bufferingStarted == nil {
                session.bufferingStarted = now
                session.bufferingCount += 1
            }
        } else if let started = session.bufferingStarted {
            session.bufferingMilliseconds += milliseconds(now - started)
            session.bufferingStarted = nil
        }
        self.session = session
    }

    func sample(droppedVideoFrames: Int?, videoWidth: Int, videoHeight: Int,
                now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard var session else { return }
        if let droppedVideoFrames { set("Reported dropped video frames", droppedVideoFrames) }
        if videoWidth > 0, videoHeight > 0 {
            set("Video width", videoWidth)
            set("Video height", videoHeight)
        }
        if now - session.lastMemorySample >= 5 {
            session.lastMemorySample = now
            if let footprint = HarborMemory.footprint() {
                session.peakMemory = max(footprint, session.peakMemory ?? 0)
            }
            self.session = session
        }
    }

    func endPlayback(playerClosed: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        observe(state: .stopped, now: now)
        guard let session else { return }
        self.session = nil
        set("Session duration (ms)", milliseconds(now - session.start))
        set("Buffering count (including startup)", session.bufferingCount)
        set("Total buffering (ms)", session.bufferingMilliseconds)
        set("Main-thread stalls during session", max(0, PerformanceDiagnostics.shared.hangEvents - session.initialHangEvents))
        if let peak = session.peakMemory { set("Peak sampled playback memory (bytes)", Int(clamping: peak)) }
        if playerClosed, let footprint = HarborMemory.footprint() {
            set("Memory after player close (bytes)", Int(clamping: footprint))
        }
    }

    private func milliseconds(_ elapsed: TimeInterval) -> Int { max(0, Int(elapsed * 1_000)) }

    func set(_ key: String, _ value: Int) {
        if metrics[key] != value { metrics[key] = value }
    }

    func reportedCodecs(_ values: [String: String]) { if codecs != values { codecs = values } }

    func retry() { metrics["Reconnection attempts", default: 0] += 1 }
    func failed(_ category: String) { failure = category }

    var report: String {
        var lines = ["Harbor playback diagnostics"]
        if let engine { lines.append("Engine: \(engine)") }
        let entries = metrics.merging(discoveryMetrics) { current, _ in current }
        for (key, value) in entries.sorted(by: { $0.key < $1.key }) { lines.append("\(key): \(value)") }
        for (key, value) in codecs.sorted(by: { $0.key < $1.key }) { lines.append("\(key): \(value)") }
        if let failure { lines.append("Last error category: \(failure)") }
        return lines.joined(separator: "\n")
    }
}
