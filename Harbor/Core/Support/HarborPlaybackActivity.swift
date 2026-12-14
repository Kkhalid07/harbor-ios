import Combine

/// Tracks whether a full-screen player is on top of the app.
///
/// SwiftUI keeps the presenting screens alive under a `fullScreenCover`, so
/// the scene stays active and their timers and continuous animations would
/// otherwise keep running behind the video. Background screens read this flag
/// to pause that work without losing navigation or scroll state.
@MainActor
final class HarborPlaybackActivity: ObservableObject {
    static let shared = HarborPlaybackActivity()

    @Published private(set) var isPlaying = false

    private init() {}

    func begin() {
        guard !isPlaying else { return }
        isPlaying = true
    }

    func end() {
        guard isPlaying else { return }
        isPlaying = false
    }
}
