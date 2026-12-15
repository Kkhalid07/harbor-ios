import Combine
import Foundation
import UIKit

enum PlaybackState: Equatable {
    case idle, buffering, playing, paused, stopped, ended, errored
}

struct PlayerMediaTrack: Identifiable, Equatable, Hashable {
    let id: Int32
    let name: String
}

@MainActor
final class PlaybackTimelineState: ObservableObject {
    struct Sample: Equatable {
        var confirmedTime: TimeInterval = 0
        var duration: TimeInterval = 0
        var pendingTime: TimeInterval?
        var visibleTime: TimeInterval { pendingTime ?? confirmedTime }
    }

    @Published private(set) var sample = Sample()

    func update(time: TimeInterval, duration: TimeInterval, pending: TimeInterval?) {
        let next = Sample(confirmedTime: time, duration: duration, pendingTime: pending)
        if next != sample { sample = next }
    }
}

/// Player UI and playback analytics consume this contract rather than a decoder's types.
@MainActor
protocol PlaybackEngine: ObservableObject {
    var diagnosticName: String { get }
    var state: PlaybackState { get }
    var failure: PlaybackFailure? { get }
    var trackNotice: String? { get }
    var timelineState: PlaybackTimelineState { get }
    var currentTime: TimeInterval { get }
    var duration: TimeInterval { get }
    var rate: Float { get }
    var audioTracks: [PlayerMediaTrack] { get }
    var subtitleTracks: [PlayerMediaTrack] { get }
    var selectedAudioTrackId: Int32 { get }
    var selectedSubtitleTrackId: Int32 { get }
    var selectedExternalSubtitleLabel: String? { get }
    var activeExternalSubtitleFile: URL? { get }
    var videoSize: CGSize { get }
    var chapterIndex: Int32 { get }
    var hasVideoOutput: Bool { get }
    var isVideoSurfaceReady: Bool { get }
    var hasRenderedVideoFrame: Bool { get }
    var droppedVideoFrames: Int? { get }
    var codecDiagnostics: [String: String] { get }
    var surfaceDiagnosticSummary: String { get }
    var isPlaying: Bool { get }
    var isBuffering: Bool { get }
    var canRetry: Bool { get }
    var aspectRatio: VideoAspectRatio { get }
    var subtitleColor: SubtitleTextColor { get }
    var subtitleDelay: TimeInterval { get }
    var subtitleScale: Double { get }
    var subtitleVerticalPosition: Double { get }
    var subtitleError: String? { get }
    var subtitleSelectionRevision: UUID { get }
    var allowsAutomaticSubtitle: Bool { get }

    func attach(drawable view: UIView)
    func detach(drawable view: UIView)
    func refreshSurfaceState()
    func load(url: URL, startAt seconds: TimeInterval, userAgent: String?)
    func play()
    func pause()
    func togglePlayPause()
    func retry()
    func stop()
    func poll()
    func moveChapter(forward: Bool)
    func seek(to seconds: TimeInterval)
    func seek(by delta: TimeInterval)
    func setRate(_ newRate: Float)
    func setAspectRatio(_ ratio: VideoAspectRatio)
    func selectAudioTrack(_ track: PlayerMediaTrack)
    func selectEmbeddedSubtitle(_ track: PlayerMediaTrack)
    func selectExternalSubtitle(url: URL, label: String)
    func disableSubtitles()
    func beginManualSubtitleSelection()
    func setSubtitleDelay(_ seconds: TimeInterval)
    func applySubtitleAppearance(scale: Double, verticalPosition: Double, textColor: SubtitleTextColor, style: SubtitleStyle)
    func saveSubtitleAppearance(scale: Double, verticalPosition: Double, textColor: SubtitleTextColor, style: SubtitleStyle)
}
