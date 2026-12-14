import Combine
import Foundation

@MainActor
final class PlaybackDiagnostics: ObservableObject {
    static let shared = PlaybackDiagnostics()
    @Published private(set) var metrics: [String: Int] = [:]
    @Published private(set) var failure: String?
    private var discovery = UUID()

    func beginDiscovery() -> UUID {
        discovery = UUID()
        metrics = [:]
        failure = nil
        return discovery
    }

    func discoveryTime(_ key: String, milliseconds: Int, token: UUID) {
        guard discovery == token else { return }
        metrics[key] = milliseconds
    }

    func beginPlayback() {
        metrics["Reconnection attempts"] = 0
        metrics["Selection to first frame (ms)"] = nil
        metrics["VLC to first frame (ms)"] = nil
        metrics["VLC initialization (ms)"] = nil
        failure = nil
    }

    func set(_ key: String, _ value: Int) { metrics[key] = value }
    func retry() { metrics["Reconnection attempts", default: 0] += 1 }
    func failed(_ category: String) { failure = category }

    var report: String {
        (["Harbor playback diagnostics"] + metrics.keys.sorted().compactMap { key in
            metrics[key].map { "\(key): \($0)" }
        } + (failure.map { ["Error category: \($0)"] } ?? [])).joined(separator: "\n")
    }
}