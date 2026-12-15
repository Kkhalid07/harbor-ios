import Combine
import OSLog
import Darwin
import Foundation
import MobileVLCKit
import UIKit

@MainActor
final class VLCPlayerController: NSObject, PlaybackEngine {
    let diagnosticName = "MobileVLCKit"

    private enum StartSeekBehavior: Equatable {
        case resume
        case preserveTimestamp
    }

    private struct PendingStart {
        let time: TimeInterval
        let behavior: StartSeekBehavior
    }

    @Published var state: PlaybackState = .idle
    @Published private(set) var failure: PlaybackFailure?
    @Published private(set) var trackNotice: String?
    let timelineState = PlaybackTimelineState()
    var currentTime: TimeInterval { timelineState.sample.confirmedTime }
    var duration: TimeInterval { timelineState.sample.duration }
    @Published var rate: Float = 1.0
    @Published private(set) var audioTracks: [PlayerMediaTrack] = []
    @Published private(set) var subtitleTracks: [PlayerMediaTrack] = []
    @Published private(set) var selectedAudioTrackId: Int32 = -1
    @Published private(set) var selectedSubtitleTrackId: Int32 = -1
    @Published private(set) var selectedExternalSubtitleLabel: String?
    @Published private(set) var videoSize = CGSize.zero
    @Published private(set) var chapterIndex: Int32 = -1
    @Published private(set) var hasVideoOutput = false
    @Published private(set) var isVideoSurfaceReady = false
    @Published private(set) var hasRenderedVideoFrame = false
    @Published private(set) var subtitleColor: SubtitleTextColor = .white
    @Published private(set) var aspectRatio: VideoAspectRatio = .original
    @Published private(set) var subtitleDelay: TimeInterval = 0
    @Published private(set) var subtitleScale: Double = 100
    @Published private(set) var subtitleVerticalPosition: Double = 0
    @Published private(set) var subtitleError: String?

    let mediaPlayer: VLCMediaPlayer = {
        #if DEBUG && targetEnvironment(simulator)
        if HarborFixture.route != nil,
           ProcessInfo.processInfo.arguments.contains("-HarborFixtureHeadlessAudio") {
            // Keep decoding and track discovery active without opening the simulator's RemoteIO device.
            VLCPlayerController.diagnostics.info("Playback fixture using VLC dummy audio output")
            return VLCMediaPlayer(options: ["--aout=dummy", "--stats"])
        }
        #endif
        return VLCMediaPlayer(options: ["--stats"])
    }()
    private weak var drawableView: UIView?
    private var pendingStart: PendingStart?
    private struct SeekIntent {
        let target: TimeInterval
        let requestedAt: TimeInterval
        var issuedAt: TimeInterval? = nil
    }
    private var seekIntent: SeekIntent?
    private var seekTask: Task<Void, Never>?
    private var transportIntent: (state: PlaybackState, started: TimeInterval)?
    private var currentMediaURL: URL?
    private var currentUserAgent: String?
    private var watchdog = PlaybackWatchdog(now: 0)
    private var retriesRemaining = 0
    private var didAutoRetry = false
    private var automaticRetryTask: Task<Void, Never>?
    private var preferencesProfileID = HarborProfile.primaryID
    private var appliedSubtitleStyle = SubtitleStyle.defaults
    private static let diagnostics = Logger(subsystem: "site.harbor.ios", category: "playback")
    private var mediaGeneration = UUID()
    private var pendingStop: TimeInterval?
    private var externalSubtitleURL: URL?
    private var externalSubtitleAppliedGeneration: UUID?
    private var desiredAudioTrackName: String?
    private var desiredEmbeddedSubtitleName: String?
    private var subtitlesDisabled = false
    private var pauseAfterReload = false
    private var lastProgressAt: Date?
    private var lastTrackRefresh = Date.distantPast
    private(set) var subtitleSelectionRevision = UUID()
    private(set) var allowsAutomaticSubtitle = true

    override private init() {
        super.init()
        let preferences = PlayerPreferences.load(profileID: preferencesProfileID)
        rate = preferences.rate
        aspectRatio = preferences.aspectRatio
        subtitleColor = preferences.subtitleColor
        subtitleDelay = preferences.subtitleDelay
        subtitleScale = preferences.subtitleScale
        subtitleVerticalPosition = preferences.subtitlePosition
        mediaPlayer.delegate = self
    }

    static let shared = VLCPlayerController()

    var isPlaying: Bool {
        state == .playing || (state == .buffering && transportIntent?.state != .paused && mediaPlayer.isPlaying)
    }

    var isBuffering: Bool {
        state == .buffering && !mediaPlayer.isPlaying
    }

    func attach(drawable view: UIView) {
        drawableView = view
        mediaPlayer.drawable = view
        refreshSurfaceState()
    }

    func detach(drawable view: UIView) {
        if (mediaPlayer.drawable as? UIView) === view {
            mediaPlayer.drawable = nil
        }
        if drawableView === view {
            drawableView = nil
        }
        refreshSurfaceState()
    }

    var surfaceDiagnosticSummary: String {
        guard let view = drawableView else { return "detached" }
        let attachedToWindow = view.window != nil
        let hasRenderedSubview = view.subviews.contains {
            !$0.isHidden && $0.alpha > 0 && $0.bounds.width > 0 && $0.bounds.height > 0
        }
        return "window=\(attachedToWindow) bounds=\(Int(view.bounds.width))x\(Int(view.bounds.height)) subviews=\(view.subviews.count) subviewReady=\(hasRenderedSubview)"
    }

    func refreshSurfaceState() {
        let vout = mediaPlayer.hasVideoOut
        if vout != hasVideoOutput {
            hasVideoOutput = vout
            Self.diagnostics.info("Video output active: \(vout, privacy: .public)")
        }

        let surfaceReady: Bool
        if let view = drawableView,
           view.window != nil,
           view.bounds.width > 0,
           view.bounds.height > 0 {
            let hasVisibleSubview = view.subviews.contains { subview in
                !subview.isHidden && subview.alpha > 0
                    && subview.bounds.width > 0 && subview.bounds.height > 0
            }
            let hasSublayer = view.layer.sublayers?.contains { !$0.isHidden && $0.opacity > 0 && $0.bounds.width > 0 && $0.bounds.height > 0 } ?? false
            surfaceReady = hasVisibleSubview || hasSublayer
        } else {
            surfaceReady = false
        }
        if surfaceReady != isVideoSurfaceReady {
            isVideoSurfaceReady = surfaceReady
            Self.diagnostics.info("Video surface ready: \(surfaceReady, privacy: .public) (\(self.surfaceDiagnosticSummary, privacy: .public))")
        }
        updateFirstVideoFrameState()
    }

    private func updateFirstVideoFrameState() {
        guard state == .playing,
              videoSize.width > 0,
              videoSize.height > 0,
              hasVideoOutput,
              isVideoSurfaceReady else {
            return
        }
        guard !hasRenderedVideoFrame, watchdog.started,
              let stats = mediaPlayer.media?.statistics, stats.decodedVideo > 0,
              stats.displayedPictures > 0 else { return }
        hasRenderedVideoFrame = true
        Self.diagnostics.info("Video output has displayed a frame")
    }

    var droppedVideoFrames: Int? {
        guard hasRenderedVideoFrame, let stats = mediaPlayer.media?.statistics, stats.displayedPictures > 0 else { return nil }
        return max(0, Int(stats.lostPictures))
    }

    var codecDiagnostics: [String: String] {
        guard let tracks = mediaPlayer.media?.tracksInformation as? [[String: Any]] else { return [:] }
        var result: [String: String] = [:]
        for track in tracks {
            guard let type = track[VLCMediaTracksInformationType] as? String,
                  let codec = (track[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value else { continue }
            let label: String
            switch type {
            case VLCMediaTracksInformationTypeVideo: label = "Reported video codec(s)"
            case VLCMediaTracksInformationTypeAudio: label = "Reported audio codec(s)"
            default: continue
            }
            let bytes = (0..<4).map { UInt8(truncatingIfNeeded: codec >> ($0 * 8)) }
            guard bytes.allSatisfy({ (32...126).contains($0) }) else { continue }
            let fourCC = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            guard !fourCC.isEmpty else { continue }
            let available = result[label]?.components(separatedBy: ", ") ?? []
            if !available.contains(fourCC) { result[label] = (available + [fourCC]).joined(separator: ", ") }
        }
        return result
    }

    func beginManualSubtitleSelection() {
        subtitleSelectionRevision = UUID()
        allowsAutomaticSubtitle = false
    }

    func load(url: URL, startAt seconds: TimeInterval, userAgent: String? = nil) {
        automaticRetryTask?.cancel()
        automaticRetryTask = nil
        preferencesProfileID = HarborProfiles.shared.activeID
        if currentMediaURL != nil { mediaPlayer.stop() }
        currentUserAgent = userAgent
        retriesRemaining = 2
        didAutoRetry = false
        subtitleSelectionRevision = UUID()
        allowsAutomaticSubtitle = true
        let preferences = PlayerPreferences.load(profileID: preferencesProfileID)
        rate = preferences.rate
        subtitleDelay = preferences.subtitleDelay
        aspectRatio = preferences.aspectRatio
        subtitleScale = preferences.subtitleScale
        subtitleVerticalPosition = preferences.subtitlePosition
        subtitleColor = preferences.subtitleColor
        externalSubtitleURL = nil
        externalSubtitleAppliedGeneration = nil
        selectedExternalSubtitleLabel = nil
        desiredAudioTrackName = nil
        desiredEmbeddedSubtitleName = nil
        subtitlesDisabled = false
        subtitleError = nil
        pauseAfterReload = false
        startPlayback(url: url, startAt: seconds)
    }

    private func startPlayback(
        url: URL,
        startAt seconds: TimeInterval,
        seekBehavior: StartSeekBehavior = .resume
    ) {
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=2000")
        #if targetEnvironment(simulator)
        // VideoToolbox hardware decoding can stall or present a delayed first frame on the iOS Simulator.
        media.addOption(":avcodec-hw=none")
        #endif
        for option in StreamPlaybackRequest(url: url, userAgent: currentUserAgent).vlcOptions {
            media.addOption(option)
        }
        failure = nil
        trackNotice = nil
        watchdog = PlaybackWatchdog(now: ProcessInfo.processInfo.systemUptime)
        let preferences = PlayerPreferences.load(profileID: preferencesProfileID)
        appliedSubtitleStyle = preferences.subtitleStyle
        for option in appliedSubtitleStyle.textRendererOptions { media.addOption(option) }
        switch preferences.preferredSubtitleLanguage {
        case "ar": media.addOption(":sub-language=ara,ar")
        case "en": media.addOption(":sub-language=eng,en")
        default: break
        }
        // MobileVLCKit 3.x uses VLC 3's inverse relative-font-size scale
        // (16 is approximately 100%; smaller values render larger text).
        let relativeFontSize = Int((1600 / subtitleScale).rounded())
        media.addOption(":freetype-rel-fontsize=\(relativeFontSize)")
        media.addOption(":sub-margin=\(Int(subtitleVerticalPosition.rounded()))")
        if subtitleColor != .white {
            media.addOption(":freetype-color=\(subtitleColor.rgb)")
        }
        pendingStop = nil
        currentMediaURL = url
        mediaGeneration = UUID()
        externalSubtitleAppliedGeneration = nil
        mediaPlayer.media = media
        mediaPlayer.currentVideoSubTitleDelay = Int(subtitleDelay * 1_000_000)
        let shouldSeek = seekBehavior == .preserveTimestamp ? seconds > 0 : seconds > 0.25
        pendingStart = shouldSeek ? PendingStart(time: seconds, behavior: seekBehavior) : nil
        lastProgressAt = nil
        lastTrackRefresh = .distantPast
        hasVideoOutput = false
        isVideoSurfaceReady = false
        hasRenderedVideoFrame = false
        if let drawableView, (mediaPlayer.drawable as? UIView) !== drawableView {
            mediaPlayer.drawable = drawableView
        }
        videoSize = .zero
        chapterIndex = -1
        cancelSeek()
        transportIntent = nil
        timelineState.update(time: 0, duration: 0, pending: nil)
        audioTracks = []
        subtitleTracks = []
        selectedAudioTrackId = -1
        selectedSubtitleTrackId = -1
        state = .buffering
        mediaPlayer.play()
    }

    func togglePlayPause() {
        switch state {
        case .playing: pause()
        case .paused: play()
        case .buffering:
            mediaPlayer.isPlaying ? pause() : play()
        case .idle, .stopped: play()
        case .ended, .errored: break
        }
    }

    func play() {
        guard currentMediaURL != nil, state != .errored, state != .ended else { return }
        let now = ProcessInfo.processInfo.systemUptime
        transportIntent = (.playing, now)
        mediaPlayer.play()
        PerformanceDiagnostics.shared.recordInteraction("Play command call", since: now)
        watchdog.paused(at: now)
        state = .playing
    }

    func pause() {
        guard currentMediaURL != nil, state != .errored, state != .ended else { return }
        let now = ProcessInfo.processInfo.systemUptime
        transportIntent = (.paused, now)
        mediaPlayer.pause()
        PerformanceDiagnostics.shared.recordInteraction("Pause command call", since: now)
        watchdog.paused(at: now)
        state = .paused
    }

    var canRetry: Bool { retriesRemaining > 0 && currentMediaURL != nil }

    func retry() {
        guard canRetry, let url = currentMediaURL, state == .errored else { return }
        automaticRetryTask?.cancel()
        automaticRetryTask = nil
        retriesRemaining -= 1
        PlaybackDiagnostics.shared.retry()
        let position = pendingStart?.time ?? currentTime
        startPlayback(url: url, startAt: position, seekBehavior: .preserveTimestamp)
    }

    private func fail(_ reason: PlaybackFailure) {
        guard state != .errored else { return }
        Self.diagnostics.error("Playback category: \(reason.rawValue, privacy: .public)")
        failure = reason
        PlaybackDiagnostics.shared.failed(reason.rawValue)
        state = .errored
        transportIntent = nil
        cancelSeek()
        hasVideoOutput = false
        isVideoSurfaceReady = false
        hasRenderedVideoFrame = false
        mediaPlayer.stop()
        if reason.canRetryAutomatically, !didAutoRetry, currentMediaURL?.isFileURL == false {
            didAutoRetry = true
            let generation = mediaGeneration
            automaticRetryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self, self.mediaGeneration == generation,
                      UIApplication.shared.applicationState == .active else { return }
                self.retry()
            }
        }
    }

    func stop() {
        let hadMedia = currentMediaURL != nil
        currentMediaURL = nil
        mediaGeneration = UUID()
        subtitleSelectionRevision = UUID()
        allowsAutomaticSubtitle = false
        pauseAfterReload = false
        if hadMedia {
            let started = ProcessInfo.processInfo.systemUptime
            pendingStop = started
            mediaPlayer.stop()
            PerformanceDiagnostics.shared.recordInteraction("Stop command call", since: started)
            confirmStopIfReady()
        }
        automaticRetryTask?.cancel()
        automaticRetryTask = nil
        pendingStart = nil
        transportIntent = nil
        cancelSeek()
        lastProgressAt = nil
        currentUserAgent = nil
        failure = nil
        trackNotice = nil
        retriesRemaining = 0
        externalSubtitleURL = nil
        externalSubtitleAppliedGeneration = nil
        hasVideoOutput = false
        isVideoSurfaceReady = false
        hasRenderedVideoFrame = false
        mediaPlayer.media = nil
        mediaPlayer.drawable = nil
        state = .stopped
    }

    private func confirmStopIfReady() {
        guard let started = pendingStop, currentMediaURL == nil, mediaPlayer.state == .stopped else { return }
        pendingStop = nil
        PerformanceDiagnostics.shared.recordInteraction("VLC stopped state observed", since: started)
    }

    func moveChapter(forward: Bool) {
        guard chapterIndex >= 0 else { return }
        if forward { mediaPlayer.nextChapter() }
        else { mediaPlayer.previousChapter() }
    }

    func seek(to seconds: TimeInterval) {
        prepareSeek(seconds, coalescing: false)
    }

    func seek(by delta: TimeInterval) {
        prepareSeek(timelineState.sample.visibleTime + delta, coalescing: true)
    }

    private func prepareSeek(_ seconds: TimeInterval, coalescing: Bool) {
        guard currentMediaURL != nil, duration > 0, seconds.isFinite, mediaPlayer.isSeekable else { return }
        let clamped = max(0, min(seconds, duration - 1, Double(Int32.max) / 1000))
        seekTask?.cancel()
        seekIntent = SeekIntent(target: clamped, requestedAt: ProcessInfo.processInfo.systemUptime)
        timelineState.update(time: currentTime, duration: duration, pending: clamped)
        if !coalescing {
            issueSeek()
            return
        }
        let generation = mediaGeneration
        seekTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 95_000_000)
            guard !Task.isCancelled, let self, self.mediaGeneration == generation else { return }
            self.issueSeek()
        }
    }

    private func issueSeek() {
        guard var intent = seekIntent else { return }
        intent.issuedAt = ProcessInfo.processInfo.systemUptime
        seekIntent = intent
        mediaPlayer.time = VLCTime(int: Int32(intent.target * 1000))
    }

    private func cancelSeek() {
        seekTask?.cancel()
        seekTask = nil
        seekIntent = nil
        timelineState.update(time: currentTime, duration: duration, pending: nil)
    }

    func setRate(_ newRate: Float) {
        let clamped = max(0.25, min(newRate, 4.0))
        rate = clamped
        mediaPlayer.rate = clamped
        var preferences = PlayerPreferences.load(profileID: preferencesProfileID)
        preferences.rate = clamped
        preferences.save(profileID: preferencesProfileID)
    }

    func setAspectRatio(_ ratio: VideoAspectRatio) {
        aspectRatio = ratio
        var preferences = PlayerPreferences.load(profileID: preferencesProfileID)
        preferences.aspectRatio = ratio
        preferences.save(profileID: preferencesProfileID)
        applyAspectRatio()
    }

    private func applyAspectRatio() {
        if aspectRatio == .original {
            mediaPlayer.videoAspectRatio = nil
        } else if let value = strdup(aspectRatio.rawValue) {
            defer { free(value) }
            mediaPlayer.videoAspectRatio = value
        }
    }

    func poll() {
        refreshFromPlayer()
    }

    func selectAudioTrack(_ track: PlayerMediaTrack) {
        guard currentMediaURL != nil else { return }
        desiredAudioTrackName = track.name
        let started = ProcessInfo.processInfo.systemUptime
        mediaPlayer.currentAudioTrackIndex = track.id
        PerformanceDiagnostics.shared.recordInteraction("Audio track command call", since: started)
        selectedAudioTrackId = track.id
    }

    func selectEmbeddedSubtitle(_ track: PlayerMediaTrack) {
        guard currentMediaURL != nil else { return }
        beginManualSubtitleSelection()
        externalSubtitleURL = nil
        externalSubtitleAppliedGeneration = nil
        selectedExternalSubtitleLabel = nil
        desiredEmbeddedSubtitleName = track.name
        subtitlesDisabled = false
        let started = ProcessInfo.processInfo.systemUptime
        mediaPlayer.currentVideoSubTitleIndex = track.id
        PerformanceDiagnostics.shared.recordInteraction("Embedded subtitle command call", since: started)
        selectedSubtitleTrackId = track.id
        subtitleError = nil
    }

    var activeExternalSubtitleFile: URL? {
        externalSubtitleAppliedGeneration == mediaGeneration ? externalSubtitleURL : nil
    }

    func selectExternalSubtitle(url: URL, label: String) {
        guard currentMediaURL != nil else { return }
        beginManualSubtitleSelection()
        let ready = state == .playing || state == .paused
        if ready, !attachSubtitle(url) { return }
        externalSubtitleURL = url
        externalSubtitleAppliedGeneration = ready ? mediaGeneration : nil
        selectedExternalSubtitleLabel = label
        desiredEmbeddedSubtitleName = nil
        subtitlesDisabled = false
        subtitleError = nil
    }

    private func attachSubtitle(_ url: URL) -> Bool {
        let started = ProcessInfo.processInfo.systemUptime
        guard mediaPlayer.addPlaybackSlave(url, type: .subtitle, enforce: true) == 0 else {
            subtitleError = HarborLocalization.text("VLC could not load this subtitle file. Try another result.")
            return false
        }
        mediaPlayer.currentVideoSubTitleDelay = Int(subtitleDelay * 1_000_000)
        PerformanceDiagnostics.shared.recordInteraction("Subtitle attachment accepted", since: started)
        return true
    }

    func disableSubtitles() {
        guard currentMediaURL != nil else { return }
        beginManualSubtitleSelection()
        externalSubtitleURL = nil
        externalSubtitleAppliedGeneration = nil
        selectedExternalSubtitleLabel = nil
        desiredEmbeddedSubtitleName = nil
        subtitlesDisabled = true
        mediaPlayer.currentVideoSubTitleIndex = -1
        selectedSubtitleTrackId = -1
        subtitleError = nil
    }

    func setSubtitleDelay(_ seconds: TimeInterval) {
        let clamped = PlayerPreferences.bounded(seconds, to: -SubtitleCue.maximumOffset...SubtitleCue.maximumOffset, fallback: 0)
        subtitleDelay = clamped
        mediaPlayer.currentVideoSubTitleDelay = Int(clamped * 1_000_000)
        var preferences = PlayerPreferences.load(profileID: preferencesProfileID)
        preferences.subtitleDelay = clamped
        preferences.save(profileID: preferencesProfileID)
    }

    func applySubtitleAppearance(scale: Double, verticalPosition: Double, textColor: SubtitleTextColor, style: SubtitleStyle) {
        let newScale = max(50, min(scale, 200))
        let newPosition = max(0, min(verticalPosition, 300))
        guard abs(newScale - subtitleScale) > 0.1
                || abs(newPosition - subtitleVerticalPosition) > 0.1
                || textColor != subtitleColor || style != appliedSubtitleStyle else { return }

        subtitleScale = newScale
        subtitleVerticalPosition = newPosition
        subtitleColor = textColor
        saveSubtitleAppearance(scale: newScale, verticalPosition: newPosition, textColor: textColor, style: style)
        guard let currentMediaURL else { return }
        let resumeTime = currentTime
        pauseAfterReload = state == .paused
        startPlayback(
            url: currentMediaURL,
            startAt: resumeTime,
            seekBehavior: .preserveTimestamp
        )
    }

    func saveSubtitleAppearance(scale: Double, verticalPosition: Double, textColor: SubtitleTextColor, style: SubtitleStyle) {
        var preferences = PlayerPreferences.load(profileID: preferencesProfileID)
        preferences.subtitleScale = PlayerPreferences.bounded(scale, to: 50...200, fallback: 100)
        preferences.subtitlePosition = PlayerPreferences.bounded(verticalPosition, to: 0...300, fallback: 0)
        preferences.subtitleColor = textColor
        preferences.subtitleStyle = style
        preferences.save(profileID: preferencesProfileID)
    }

    private func refreshFromPlayer() {
        guard currentMediaURL != nil else {
            confirmStopIfReady()
            return
        }
        guard state != .errored else { return }
        if mediaPlayer.state == .error {
            fail(.unavailable)
            return
        }
        let mediaLength = mediaPlayer.media?.length.intValue ?? 0
        let previousTime = currentTime
        let updatedDuration = max(TimeInterval(mediaLength) / 1000, 0)
        let updatedTime = max(TimeInterval(mediaPlayer.time.intValue) / 1000, 0)
        let now = ProcessInfo.processInfo.systemUptime
        if let seek = seekIntent, let issued = seek.issuedAt {
            if abs(updatedTime - seek.target) <= 0.45 {
                PerformanceDiagnostics.shared.recordInteraction("Seek confirmation", since: seek.requestedAt)
                seekIntent = nil
            } else if now - issued > 1.5 {
                seekIntent = nil
            }
        }
        timelineState.update(time: updatedTime, duration: updatedDuration, pending: seekIntent?.target)
        let timeAdvanced = updatedTime > previousTime + 0.02
        if timeAdvanced {
            lastProgressAt = Date()
            watchdog.progressed(at: now)
        }
        if mediaPlayer.state == .paused { watchdog.paused(at: now) }
        else if mediaPlayer.state != .ended,
                let reason = watchdog.failure(at: now, buffering: mediaPlayer.state == .buffering || mediaPlayer.state == .stopped) {
            fail(reason)
            return
        }
        let recentlyAdvanced = lastProgressAt.map { Date().timeIntervalSince($0) < 1.5 } ?? false

        if let pendingStart, duration > 0, mediaPlayer.isSeekable {
            self.pendingStart = nil
            switch pendingStart.behavior {
            case .resume:
                seek(to: min(pendingStart.time, max(duration - 15, 0)))
            case .preserveTimestamp:
                seek(to: pendingStart.time)
            }
        }

        let newState: PlaybackState
        switch mediaPlayer.state {
        case .playing: newState = .playing
        case .paused: newState = .paused
        case .buffering:
            newState = mediaPlayer.isPlaying || recentlyAdvanced ? .playing : .buffering
        case .ended: newState = .ended
        case .error: newState = .errored
        case .stopped: newState = watchdog.started ? .stopped : .buffering
        default:
            if mediaPlayer.isPlaying || timeAdvanced {
                newState = .playing
            } else {
                newState = state == .buffering ? .buffering : state
            }
        }
        if let intent = transportIntent {
            if mediaPlayer.state == .playing && intent.state == .playing
                || mediaPlayer.state == .paused && intent.state == .paused {
                let label = intent.state == .paused ? "VLC paused state observed" : "VLC playing state observed"
                PerformanceDiagnostics.shared.recordInteraction(label, since: intent.started)
                transportIntent = nil
            } else if now - intent.started < 0.5, newState != .ended, newState != .stopped {
                refreshSurfaceState()
                return
            } else {
                transportIntent = nil
            }
        }

        let stateChanged = state != newState
        if stateChanged {
            state = newState
            if newState == .playing {
                applyAspectRatio()
                mediaPlayer.currentVideoSubTitleDelay = Int(subtitleDelay * 1_000_000)
            }
            if newState == .playing && abs(mediaPlayer.rate - rate) > 0.01 {
                mediaPlayer.rate = rate
            }
        }

        if newState == .playing || newState == .paused {
            if stateChanged || Date().timeIntervalSince(lastTrackRefresh) >= 1 {
                lastTrackRefresh = Date()
                let currentChapter = mediaPlayer.currentChapterIndex
                if currentChapter != chapterIndex { chapterIndex = currentChapter }
                let dimensions = mediaPlayer.videoSize
                if dimensions.width > 0, dimensions.height > 0, dimensions != videoSize {
                    videoSize = dimensions
                }
                refreshTracks()
                applyDesiredAccessories()
                if currentTime >= 8, state == .playing {
                    updateTrackNotice()
                }
            }
        }
        refreshSurfaceState()

        if pauseAfterReload, pendingStart == nil, newState == .playing {
            pauseAfterReload = false
            pause()
        }
    }

    private func updateTrackNotice() {
        let notice: String?
        if videoSize == .zero, audioTracks.contains(where: { $0.id >= 0 }) {
            notice = HarborLocalization.text("Audio is playing, but no video track is visible.")
        } else if videoSize.width > 0, !audioTracks.contains(where: { $0.id >= 0 }) {
            notice = HarborLocalization.text("No selectable audio track was detected.")
        } else {
            notice = nil
        }
        if notice != trackNotice { trackNotice = notice }
    }

    private func refreshTracks() {
        let newAudioTracks = Self.tracks(
            names: mediaPlayer.audioTrackNames,
            indexes: mediaPlayer.audioTrackIndexes
        )
        let newSubtitleTracks = Self.tracks(
            names: mediaPlayer.videoSubTitlesNames,
            indexes: mediaPlayer.videoSubTitlesIndexes
        )
        if newAudioTracks != audioTracks { audioTracks = newAudioTracks }
        if newSubtitleTracks != subtitleTracks { subtitleTracks = newSubtitleTracks }

        let audioID = mediaPlayer.currentAudioTrackIndex
        let subtitleID = mediaPlayer.currentVideoSubTitleIndex
        if audioID != selectedAudioTrackId { selectedAudioTrackId = audioID }
        if externalSubtitleURL == nil, subtitleID != selectedSubtitleTrackId {
            selectedSubtitleTrackId = subtitleID
        }
    }

    private func applyDesiredAccessories() {
        if let name = desiredAudioTrackName,
           let track = audioTracks.first(where: { $0.name == name }),
           mediaPlayer.currentAudioTrackIndex != track.id {
            mediaPlayer.currentAudioTrackIndex = track.id
            selectedAudioTrackId = track.id
        }

        if let name = desiredEmbeddedSubtitleName,
           let track = subtitleTracks.first(where: { $0.name == name }),
           mediaPlayer.currentVideoSubTitleIndex != track.id {
            mediaPlayer.currentVideoSubTitleIndex = track.id
            selectedSubtitleTrackId = track.id
        }

        if subtitlesDisabled, mediaPlayer.currentVideoSubTitleIndex != -1 {
            mediaPlayer.currentVideoSubTitleIndex = -1
            selectedSubtitleTrackId = -1
        }

        if let externalSubtitleURL,
           externalSubtitleAppliedGeneration != mediaGeneration,
           state == .playing || state == .paused {
            externalSubtitleAppliedGeneration = mediaGeneration
            if !attachSubtitle(externalSubtitleURL) {
                self.externalSubtitleURL = nil
                selectedExternalSubtitleLabel = nil
            }
        }
    }

    private static func tracks(names: [Any], indexes: [Any]) -> [PlayerMediaTrack] {
        let count = min(names.count, indexes.count)
        return (0..<count).compactMap { index in
            guard let number = indexes[index] as? NSNumber else { return nil }
            return PlayerMediaTrack(
                id: number.int32Value,
                name: String(describing: names[index])
            )
        }
    }
}

extension VLCPlayerController: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            self?.refreshFromPlayer()
        }
    }

    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            self?.refreshFromPlayer()
        }
    }
}
