import Combine
import Foundation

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

    private var owner: UUID?

    private init() {}

    func begin(owner: UUID) -> Bool {
        if let current = self.owner { return current == owner }
        self.owner = owner
        isPlaying = true
        return true
    }

    func owns(_ id: UUID) -> Bool { owner == id }

    func end(owner: UUID) {
        guard self.owner == owner else { return }
        self.owner = nil
        isPlaying = false
    }
}
