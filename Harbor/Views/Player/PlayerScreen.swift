import Foundation
import AVFAudio
import OSLog
import SwiftUI
import UIKit

private struct HarborEpisodeSources: EnvironmentKey {
    static let defaultValue: ((StreamTarget) -> Void)? = nil
}

extension EnvironmentValues {
    var harborEpisodeSources: ((StreamTarget) -> Void)? {
        get { self[HarborEpisodeSources.self] }
        set { self[HarborEpisodeSources.self] = newValue }
    }
}

@MainActor
func harborPlayerScreen(
    streamURL: URL, title: String, target: StreamTarget, playbackRequestedAt: Date = Date(),
    userAgent: String? = nil, releaseName: String? = nil, onReloadSources: (() -> Void)? = nil,
    onClosePlayback: (() -> Void)? = nil
) -> some View {
    let engine = VLCPlayerController.shared
    return PlayerScreen(streamURL: streamURL, title: title, target: target,
                        playbackRequestedAt: playbackRequestedAt, userAgent: userAgent, releaseName: releaseName,
                        onReloadSources: onReloadSources, onClosePlayback: onClosePlayback, player: engine)
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
}

private let playbackStartupLog = Logger(subsystem: "site.harbor.ios", category: "playback-startup")

@MainActor
private struct PlayerScreen<Engine: PlaybackEngine>: View {
    @State private var sourceSelectedAt: Date
    @State private var startupClock: TimeInterval?
    @State private var playbackGeneration: UUID?
    @State private var playbackProfileID = HarborProfile.primaryID
    let streamURL: URL
    let userAgent: String?
    let onReloadSources: (() -> Void)?
    let onClosePlayback: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.harborEpisodeSources) private var episodeSources
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.harborAppearance) private var interfaceAppearance
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var player: Engine
    @StateObject private var subtitleEngine = SubtitleEngine()

    @State private var customization = PlayerCustomization.defaults
    @State private var preferredSubtitleLanguage = ""
    @State private var ownsPlayback = false
    @State private var closing = false
    @State private var playbackOwner = UUID()
    @State private var resumeAfterBackground = false
    @State private var resumeAfterInterruption = false
    @State private var audioInterrupted = false
    @State private var previousVideo: MetaVideo?
    @State private var activeTitle: String
    @State private var activeTarget: StreamTarget
    @State private var activeReleaseName: String?
    @State private var analyticsSession: PlaybackAnalyticsSession
    @State private var showControls = true
    @State private var subtitleUse = SubtitleUse()
    @State private var controlsLocked = false
    @State private var nextPlaybackTask: Task<Void, Never>?
    @State private var controlsHideTask: Task<Void, Never>?
    @State private var syncCounter = 0
    @State private var lastProgressQueued: TimeInterval?
    @State private var didDismissNextPrompt = false
    @State private var markedWatched = false
    @State private var resumeApplied = false
    @State private var playbackAuthKey: String?
    @State private var nextVideo: MetaVideo?
    @State private var showNextPrompt = false
    @State private var persistenceTask: Task<Void, Never>?
    @State private var showPlaybackOptions = false
    @State private var showSubtitles = false
    @State private var subtitlesAfterOptions = false
    @State private var importedSubtitles: [ImportedPlayerSubtitle] = []
    @State private var pausedForSubtitles = false
    @State private var subtitlePanelStarted: TimeInterval?

    private let uiTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(
        streamURL: URL,
        title: String,
        target: StreamTarget,
        playbackRequestedAt: Date = Date(),
        userAgent: String? = nil,
        releaseName: String? = nil,
        onReloadSources: (() -> Void)? = nil,
        onClosePlayback: (() -> Void)? = nil,
        player: Engine
    ) {
        self.player = player
        self.streamURL = streamURL
        _sourceSelectedAt = State(initialValue: playbackRequestedAt)
        self.userAgent = userAgent
        self.onReloadSources = onReloadSources
        self.onClosePlayback = onClosePlayback
        _activeTitle = State(initialValue: title)
        _activeTarget = State(initialValue: target)
        _activeReleaseName = State(initialValue: releaseName)
        _analyticsSession = State(initialValue: PlaybackAnalyticsSession(
            target: target,
            requestedAt: playbackRequestedAt
        ))
    }

    private var controlAnimation: Animation? {
        guard customization.animations, customization.layout.visibilityMotion != .instant else { return nil }
        var appearance = interfaceAppearance
        appearance.speed *= customization.layout.motionSpeed
        return appearance.animation(.controls, enabled: !reduceMotion)
    }

    private var controlTransition: AnyTransition {
        guard controlAnimation != nil else { return .identity }
        if customization.layout.visibilityMotion == .scale {
            return .scale(scale: 0.97, anchor: .bottom).combined(with: .opacity)
        }
        return .offset(y: 14).combined(with: .opacity)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if ownsPlayback {
                PlayerHostView(controller: player, onSurfaceAttached: begin)
                    .ignoresSafeArea()
            }

            if !player.hasRenderedVideoFrame || !ownsPlayback {
                openingArtwork
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            if ownsPlayback {
                playbackTapSurface.accessibilityHidden(showSubtitles)
            }

            if ownsPlayback, player.isBuffering {
                ProgressView()
                    .scaleEffect(1.4)
                    .tint(.white)
            }

            if ownsPlayback, player.state == .errored {
                errorOverlay
            }

            if ownsPlayback, showControls, !controlsLocked, player.state != .errored {
                controlsOverlay.transition(controlTransition).accessibilityHidden(showSubtitles)
                if let notice = player.trackNotice {
                    VStack {
                        Text(notice)
                            .font(.caption.weight(.medium))
                            .multilineTextAlignment(.center)
                            .padding(8)
                            .background(.black.opacity(0.7), in: Capsule())
                            .padding(.top, 62)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .allowsHitTesting(false)
                }
            }

            if ownsPlayback, (showControls || controlsLocked), player.state != .errored {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            withAnimation(controlAnimation) { controlsLocked.toggle() }
                            if controlsLocked { controlsHideTask?.cancel() }
                            else { scheduleControlsHide() }
                        } label: {
                            Image(systemName: controlsLocked ? "lock.fill" : "lock.open")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(HarborLocalization.text(controlsLocked ? "Unlock playback controls" : "Lock playback controls"))
                    }
                    Spacer()
                }
                .padding(.trailing, 12)
                .environment(\.layoutDirection, .leftToRight)
                .transition(controlTransition)
            }

            #if DEBUG
            if let route = HarborFixture.route, ["mp4", "mkv", "hls", "dash"].contains(route) {
                Text(fixtureDiagnosticsSummary(route: route))
                    .font(.system(size: 1))
                    .foregroundStyle(.clear)
                    .accessibilityIdentifier("harbor.fixture.diagnostics")
                    .allowsHitTesting(false)

                if player.state == .playing,
                   player.videoSize.width > 0,
                   player.hasVideoOutput,
                   player.isVideoSurfaceReady,
                   player.hasRenderedVideoFrame,
                   player.currentTime > 0.8,
                   player.audioTracks.contains(where: { $0.id >= 0 }),
                   route != "mkv" || player.subtitleTracks.contains(where: { $0.id >= 0 }) {
                    Text("Playback ready")
                        .font(.system(size: 1))
                        .foregroundStyle(.clear)
                        .accessibilityIdentifier("harbor.fixture.playback-ready")
                        .allowsHitTesting(false)
                }
            }
            #endif

            if ownsPlayback, showNextPrompt, let _ = nextVideo, !showSubtitles {
                nextEpisodePrompt
            }

            if ownsPlayback, showSubtitles {
                Color.clear.contentShape(Rectangle()).onTapGesture { closeSubtitlePanel() }.accessibilityHidden(true)
                PlayerSubtitlePanel(player: player, engine: subtitleEngine, imported: $importedSubtitles,
                                    target: activeTarget, releaseName: activeReleaseName, use: subtitleUse, profileID: playbackProfileID,
                                    onClose: closeSubtitlePanel)
                    .id(activeTarget)
                    .transition(controlAnimation == nil ? .identity : .offset(x: 44).combined(with: .scale(scale: 0.98, anchor: .trailing)).combined(with: .opacity))
                    .onAppear {
                        if let subtitlePanelStarted {
                            PerformanceDiagnostics.shared.recordInteraction("Subtitle panel layout", since: subtitlePanelStarted)
                        }
                    }
            }
        }
        .animation(interfaceAppearance.animation(.controls, enabled: !reduceMotion), value: player.hasRenderedVideoFrame)
        .task(id: ownsPlayback ? activeTarget : nil) {
            guard ownsPlayback else { return }
            await subtitleEngine.load(target: activeTarget)
        }
        .task(id: ownsPlayback ? activeTarget : nil) {
            guard ownsPlayback else { return }
            await loadNextEpisodeCandidate()
        }
        .task(id: automaticSubtitleTrigger) { await preferSubtitleIfAvailable() }
        .background {
            HarborVideoOrientation(active: (ownsPlayback || closing) && player.state != .errored && customization.orientation == .landscape)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            guard !closing, HarborPlaybackActivity.shared.begin(owner: playbackOwner) else {
                dismiss()
                return
            }
            ownsPlayback = true
            let opened = max(0, Date().timeIntervalSince(sourceSelectedAt))
            PerformanceDiagnostics.shared.recordInteraction("Player opening",
                since: ProcessInfo.processInfo.systemUptime - opened)
            playbackProfileID = HarborProfiles.shared.activeID
            customization = PlayerCustomization.load(for: playbackProfileID)
            preferredSubtitleLanguage = PlayerPreferences.load(profileID: playbackProfileID).preferredSubtitleLanguage
        }
        .onChange(of: player.hasRenderedVideoFrame) { rendered in
            guard ownsPlayback, rendered, let startupClock else { return }
            self.startupClock = nil
            P2PEngine.shared.firstFrame(activeTarget.playbackSessionId)
            let playerMs = Int((ProcessInfo.processInfo.systemUptime - startupClock) * 1_000)
            let selectionMs = max(0, Int(Date().timeIntervalSince(sourceSelectedAt) * 1_000))
            PlaybackDiagnostics.shared.set("Selection to first frame (ms)", selectionMs)
            PlaybackDiagnostics.shared.set("Engine to first displayed frame (ms)", playerMs)
            PlaybackDiagnostics.shared.reportedCodecs(player.codecDiagnostics)
            playbackStartupLog.info("First visible frame: selection=\(selectionMs, privacy: .public) ms, player=\(playerMs, privacy: .public) ms")
        }
        .onDisappear {
            endPlayback()
            if closing { PerformanceDiagnostics.shared.recordPlaybackClosedMemory() }
        }
        .onChange(of: scenePhase) { phase in
            guard ownsPlayback else { return }
            if phase == .background {
                resumeAfterBackground = player.state == .playing || player.state == .buffering
                if resumeAfterBackground { player.pause() }
                persistProgress(force: true)
                PlaybackDiagnostics.shared.observe(state: .paused)
            } else if phase == .active, resumeAfterBackground, !audioInterrupted {
                resumeAfterBackground = false
                if player.state == .paused { player.play() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            handleAudioInterruption(notification)
        }
        .onReceive(NotificationCenter.default.publisher(for: P2PEngine.interrupted)) { event in
            if ownsPlayback, let id = event.object as? UUID, id == activeTarget.playbackSessionId {
                closePlayer(returnToDetail: false)
            }
        }
        .onReceive(uiTimer) { _ in
            tick()
        }
        .onChange(of: player.state) { state in
            handlePlaybackState(state)
        }
        .onChange(of: showPlaybackOptions) { isShowing in
            if ownsPlayback, !isShowing {
                preferredSubtitleLanguage = PlayerPreferences.load(profileID: playbackProfileID).preferredSubtitleLanguage
                if player.isPlaying, showControls { scheduleControlsHide() }
            }
        }
        .sheet(isPresented: $showPlaybackOptions, onDismiss: {
            if ownsPlayback, subtitlesAfterOptions {
                subtitlesAfterOptions = false
                openSubtitlePanel()
            }
        }) {
            PlayerOptionsSheet(player: player, showsVolumeSlider: customization.showsVolumeSlider) {
                subtitlesAfterOptions = true
            }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var openingArtwork: some View {
        HarborArtwork(url: activeTarget.background.flatMap(URL.init(string:)),
                      fallbackURLs: [activeTarget.poster.flatMap(URL.init(string:))].compactMap { $0 }, pointLimit: 640) { phase in
            GeometryReader { proxy in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .overlay(.black.opacity(0.30))
                } else {
                    LinearGradient(colors: [Color(white: 0.14), .black], startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .ignoresSafeArea()
    }

    private func openSubtitlePanel() {
        guard ownsPlayback, !showSubtitles else { return }
        controlsHideTask?.cancel()
        subtitlePanelStarted = ProcessInfo.processInfo.systemUptime
        if customization.layout.pauseForSubtitles == true, player.isPlaying {
            pausedForSubtitles = true
            player.pause()
        }
        withAnimation(controlAnimation) { showSubtitles = true }
    }

    private func closeSubtitlePanel() {
        guard ownsPlayback else { return }
        withAnimation(controlAnimation) { showSubtitles = false }
        preferredSubtitleLanguage = PlayerPreferences.load(profileID: playbackProfileID).preferredSubtitleLanguage
        if pausedForSubtitles && player.state == .paused && scenePhase == .active && !audioInterrupted { player.play() }
        pausedForSubtitles = false
        scheduleControlsHide()
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard ownsPlayback, let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            guard !audioInterrupted else { return }
            audioInterrupted = true
            resumeAfterInterruption = player.state == .playing || player.state == .buffering || resumeAfterBackground
            resumeAfterBackground = false
            if resumeAfterInterruption { player.pause() }
        case .ended:
            guard audioInterrupted else { return }
            audioInterrupted = false
            let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let mayResume = AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume)
            defer { resumeAfterInterruption = false }
            guard mayResume, resumeAfterInterruption, player.state == .paused else { return }
            if scenePhase == .active { player.play() }
            else { resumeAfterBackground = true }
        @unknown default:
            break
        }
    }

    // MARK: - Lifecycle

    private func closePlayer(returnToDetail: Bool) {
        guard !closing else { return }
        endPlayback()
        if returnToDetail { onClosePlayback?() }
        dismiss()
    }

    private func endPlayback() {
        let activity = HarborPlaybackActivity.shared
        guard ownsPlayback, activity.owns(playbackOwner) else { return }
        let reason = playbackStopReason
        let position = player.currentTime
        let duration = player.duration
        closing = true
        ownsPlayback = false
        player.stop()
        P2PEngine.shared.stop(activeTarget.playbackSessionId)
        controlsHideTask?.cancel()
        nextPlaybackTask?.cancel()
        resumeAfterInterruption = false
        resumeAfterBackground = false
        pausedForSubtitles = false
        subtitleUse.close()
        if reason != .failed {
            persistProgress(force: true, finalPosition: position, finalDuration: duration)
        }
        analyticsSession.stop(reason: reason, currentTime: position, duration: duration)
        PlaybackDiagnostics.shared.endPlayback(playerClosed: true)
        activity.end(owner: playbackOwner)
    }

    private func begin() {
        guard ownsPlayback, !resumeApplied else { return }
        resumeApplied = true
        playbackAuthKey = AuthStore.shared.authKey
        playbackGeneration = AuthStore.shared.generation

        AnalyticsService.shared.setCurrentScreen(.player, screenClass: "PlayerScreen")
        let resume = resumeContext()
        analyticsSession.prepareForResume(offset: resume.offset, knownDuration: resume.duration)
        analyticsSession.begin()
        loadMedia(url: streamURL, offset: resume.offset, userAgent: userAgent)
        scheduleControlsHide()
    }

    private func loadMedia(url: URL, offset: TimeInterval, userAgent: String?) {
        PlaybackDiagnostics.shared.beginPlayback(engine: player.diagnosticName)
        let started = ProcessInfo.processInfo.systemUptime
        startupClock = started
        player.load(url: url, startAt: offset, userAgent: userAgent)
        PlaybackDiagnostics.shared.observe(state: player.state)
        PlaybackDiagnostics.shared.set("Engine load call (ms)", Int((ProcessInfo.processInfo.systemUptime - started) * 1_000))
    }

    private func resumeContext() -> (offset: TimeInterval, duration: TimeInterval) {
        guard !activeTarget.isLive, let item = LibraryStore.shared.item(id: activeTarget.metaId),
              let state = item.state else { return (0, 0) }
        let sameVideo: Bool
        if let videoId = activeTarget.videoId {
            sameVideo = state.videoId == videoId
        } else {
            sameVideo = state.videoId == nil || state.videoId?.hasPrefix(activeTarget.metaId + ":") != true
        }
        guard sameVideo, let offset = state.timeOffset, offset.isFinite, offset > 5_000 else { return (0, 0) }
        return (offset / 1000, (state.duration ?? 0) / 1000)
    }

    private func loadNextEpisodeCandidate() async {
        guard activeTarget.type == "series", let currentVideoId = activeTarget.videoId else { return }
        let candidateTarget = activeTarget
        let meta = try? await AddonClient.shared.metaDetail(
            base: candidateTarget.base, type: "series", id: candidateTarget.metaId
        )
        guard ownsPlayback, !Task.isCancelled, candidateTarget == activeTarget else { return }
        let videos = (meta?.videos ?? []).sorted {
            ($0.season ?? 0, $0.episode ?? 0) < ($1.season ?? 0, $1.episode ?? 0)
        }
        guard let currentIndex = videos.firstIndex(where: { $0.id == currentVideoId }) else { return }
        nextVideo = videos.indices.contains(currentIndex + 1) ? videos[currentIndex + 1] : nil
        previousVideo = currentIndex > 0 ? videos[currentIndex - 1] : nil
    }

    private struct AutomaticSubtitleTrigger: Equatable {
        let target: StreamTarget
        let ready: Bool
        let language: String
        let embeddedTracks: [PlayerMediaTrack]
        let subtitleIDs: [String]
    }

    private var automaticSubtitleTrigger: AutomaticSubtitleTrigger {
        let language = preferredSubtitleLanguage
        return AutomaticSubtitleTrigger(
            target: activeTarget,
            ready: player.state == .playing || player.state == .paused,
            language: language, embeddedTracks: player.subtitleTracks,
            subtitleIDs: subtitleEngine.options(for: language).map(\.id)
        )
    }

    private func preferSubtitleIfAvailable() async {
        let trigger = automaticSubtitleTrigger
        guard ownsPlayback, trigger.ready, player.allowsAutomaticSubtitle, !trigger.language.isEmpty,
              player.selectedExternalSubtitleLabel == nil else { return }
        let revision = player.subtitleSelectionRevision
        if let track = player.subtitleTracks.first(where: {
            $0.id >= 0 && SubtitleLanguages.code(forTrackName: $0.name) == trigger.language
        }) {
            player.selectEmbeddedSubtitle(track)
            return
        }
        guard subtitleEngine.loadedTarget == trigger.target,
              let candidate = subtitleEngine.options(for: trigger.language).first,
              let file = try? await subtitleEngine.cachedFile(for: candidate, use: subtitleUse),
              !Task.isCancelled, ownsPlayback, activeTarget == trigger.target,
              player.subtitleSelectionRevision == revision else { return }
        player.selectExternalSubtitle(
            url: file,
            label: candidate.selectedLabel
        )
    }

    // MARK: - Tick / sync

    private func tick() {
        // Skip polling, analytics, and progress writes while the scene is not
        // active. The background transition already persists progress once.
        guard ownsPlayback, resumeApplied, scenePhase == .active else { return }
        guard AuthStore.shared.generation == playbackGeneration else {
            closePlayer(returnToDetail: false)
            return
        }
        player.poll()
        if P2PEngine.shared.owner == activeTarget.playbackSessionId {
            P2PEngine.shared.transport(activeTarget.playbackSessionId, paused: player.state == .paused || player.state == .errored, duration: player.duration)
        }
        PlaybackDiagnostics.shared.sample(droppedVideoFrames: player.droppedVideoFrames,
                                          videoWidth: Int(player.videoSize.width), videoHeight: Int(player.videoSize.height))
        analyticsSession.update(
            state: player.state,
            currentTime: player.currentTime,
            duration: player.duration
        )
        syncCounter += 1
        let ratio = player.duration > 0 ? player.currentTime / player.duration : 0

        if ratio >= 0.9 {
            if !markedWatched, let authKey = playbackAuthKey, authKey == AuthStore.shared.authKey {
                markedWatched = true
                let watchedTarget = activeTarget
                let generation = playbackGeneration
                let previous = persistenceTask
                persistenceTask = Task {
                    await previous?.value
                    guard AuthStore.shared.generation == generation else { return }
                    await LibraryStore.shared.markWatched(
                        authKey: authKey,
                        target: watchedTarget
                    )
                }
            }
        } else if syncCounter % 10 == 0, player.isPlaying || player.state == .paused {
            persistProgress(force: false)
        }

        if player.state == .ended, nextVideo != nil, !didDismissNextPrompt, nextPlaybackTask == nil {
            showNextPrompt = true
        }

    }

    private func handlePlaybackState(_ state: PlaybackState) {
        guard ownsPlayback else { return }
        if state == .ended {
            P2PEngine.shared.stop(activeTarget.playbackSessionId)
        } else {
            P2PEngine.shared.transport(activeTarget.playbackSessionId, paused: state == .paused || state == .errored, duration: player.duration)
        }
        PlaybackDiagnostics.shared.observe(state: state)
        analyticsSession.update(
            state: state,
            currentTime: player.currentTime,
            duration: player.duration
        )
        switch state {
        case .playing:
            if showControls { scheduleControlsHide() }
        case .paused, .ended, .errored:
            controlsHideTask?.cancel()
            withAnimation(controlAnimation) {
                showControls = true
            }
        case .idle, .buffering, .stopped:
            break
        }
    }

    private var playbackStopReason: HarborPlaybackStopReason {
        switch player.state {
        case .ended: return .ended
        case .errored: return .failed
        default: return .dismissed
        }
    }

    private func persistProgress(force: Bool, finalPosition: TimeInterval? = nil, finalDuration: TimeInterval? = nil) {
        guard !activeTarget.isLive, AuthStore.shared.generation == playbackGeneration else { return }
        let duration = finalDuration ?? player.duration
        let offset = finalPosition ?? player.currentTime
        guard duration > 5, player.state != .errored else { return }
        guard !markedWatched else { return }
        guard force || offset > 5 else { return }
        guard let authKey = playbackAuthKey, authKey == AuthStore.shared.authKey else { return }
        guard force || lastProgressQueued.map({ abs(offset - $0) >= 1 }) != false else { return }
        lastProgressQueued = offset
        let progressTarget = activeTarget
        let generation = playbackGeneration
        let previous = persistenceTask
        persistenceTask = Task {
            await previous?.value
            guard AuthStore.shared.generation == generation else { return }
            await LibraryStore.shared.saveProgress(
                authKey: authKey,
                target: progressTarget,
                offset: offset * 1000,
                duration: duration * 1000
            )
        }
    }

    // MARK: - Controls

    /// VLC renders inside a native UIView, which can consume touches before a
    /// gesture attached to PlayerHostView reaches SwiftUI. Keep a permanent UIKit
    /// gesture surface above the video so SwiftUI re-renders during playback do not
    /// cancel an active tap disambiguation in RTL or LTR layouts.
    private var playbackTapSurface: some View {
        PlaybackGestureSurface(
            controlsLocked: controlsLocked,
            customization: customization,
            accessibilityLabel: HarborLocalization.text("Toggle playback controls"),
            onToggleControls: { toggleControls() },
            onDoubleTapPlayback: { if ownsPlayback { player.togglePlayPause() } },
            onSeekBy: { delta in
                guard ownsPlayback else { return }
                player.seek(by: delta)
                if customization.haptics { UISelectionFeedbackGenerator().selectionChanged() }
                if showControls { scheduleControlsHide() }
            }
        )
    }

    #if DEBUG
    private func fixtureDiagnosticsSummary(route: String) -> String {
        let stateLabel: String
        switch player.state {
        case .idle: stateLabel = "idle"
        case .buffering: stateLabel = "buffering"
        case .playing: stateLabel = "playing"
        case .paused: stateLabel = "paused"
        case .stopped: stateLabel = "stopped"
        case .ended: stateLabel = "ended"
        case .errored: stateLabel = "errored"
        }
        return [
            "format=\(route)",
            "engine=\(player.diagnosticName)",
            "state=\(stateLabel)",
            "surface=\(player.surfaceDiagnosticSummary)",
            "vout=\(player.hasVideoOutput)",
            "videoSize=\(Int(player.videoSize.width))x\(Int(player.videoSize.height))",
            "time=\(String(format: "%.2f", player.currentTime))/\(String(format: "%.2f", player.duration))",
            "firstFrame=\(player.hasRenderedVideoFrame ? "rendered" : "pending")",
            "error=\(player.failure?.rawValue ?? "none")"
        ].joined(separator: " | ")
    }
    #endif

    private func toggleControls() {
        controlsHideTask?.cancel()
        let willShow = !showControls
        withAnimation(controlAnimation) {
            showControls = willShow
        }
        if willShow {
            scheduleControlsHide()
        }
    }

    private func scheduleControlsHide() {
        controlsHideTask?.cancel()
        #if DEBUG
        if activeTarget.metaId == HarborFixture.id { return }
        #endif
        guard ownsPlayback, customization.hideAfter > 0 else { return }
        let delay = UInt64(customization.hideAfter) * 1_000_000_000
        controlsHideTask = Task {
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, ownsPlayback, !controlsLocked, !showPlaybackOptions, !showSubtitles, player.isPlaying else { return }
            withAnimation(controlAnimation) {
                showControls = false
            }
        }
    }

    private func playNext() {
        if let nextVideo { playEpisode(nextVideo) }
    }

    private func playEpisode(_ next: MetaVideo) {
        guard ownsPlayback, nextPlaybackTask == nil else { return }
        persistProgress(force: true)
        showNextPrompt = false
        let nextTarget = StreamTarget(
            metaId: activeTarget.metaId,
            type: "series",
            title: next.displayTitle,
            videoId: next.id,
            base: activeTarget.base,
            metaName: activeTarget.metaName,
            poster: activeTarget.poster,
            background: activeTarget.background,
            analyticsSource: activeTarget.analyticsSource,
            playbackSessionId: UUID(),
            analyticsSeasonNumber: next.season,
            analyticsEpisodeNumber: next.episode
        )

        if P2PEngine.shared.owner == activeTarget.playbackSessionId, let episodeSources {
            episodeSources(nextTarget)
            closePlayer(returnToDetail: false)
            return
        }
        let nextParameters = AnalyticsService.shared.mediaParameters(
            mediaType: nextTarget.type,
            mediaId: nextTarget.metaId,
            source: nextTarget.analyticsSource,
            playbackSessionId: nextTarget.playbackSessionId,
            seasonNumber: nextTarget.seasonNumber,
            episodeNumber: nextTarget.episodeNumber
        )
        AnalyticsService.shared.log(.playClicked, parameters: nextParameters)

        nextPlaybackTask = Task {
            defer { nextPlaybackTask = nil }
            let streams = StreamEngine()
            await streams.load(target: nextTarget)
            guard !Task.isCancelled, ownsPlayback, AuthStore.shared.generation == playbackGeneration else { return }
            let prefs = P2PPreferences.load(playbackProfileID)
            if prefs.enabled, let episodeSources, streams.streams.contains(where: { $0.route == .p2p }),
               (prefs.automatic && prefs.prefer || !streams.streams.contains(where: \.playable)) {
                episodeSources(nextTarget)
                closePlayer(returnToDetail: false)
                return
            }
            guard let best = streams.streams.first(where: \.playable) else {
                await recoverNextEpisodeSelection(
                    category: .noStreams,
                    parameters: nextParameters
                )
                return
            }
            guard case .success(let request) = StreamPlaybackRequest.resolve(best.raw) else {
                await recoverNextEpisodeSelection(
                    category: .invalidURL,
                    parameters: nextParameters
                )
                return
            }
            let url = request.url
            let requestedAt = Date()
            let position = streams.streams.firstIndex(where: { $0.id == best.id }).map { $0 + 1 }
            let selectionParameters = StreamAnalytics.selectionParameters(
                stream: best,
                position: position,
                target: nextTarget,
                availableAddons: streams.availableAddons,
                url: url
            )
            AnalyticsService.shared.log(.streamSelected, parameters: selectionParameters)
            AnalyticsService.shared.log(.playbackStartRequested, parameters: selectionParameters)
            await MainActor.run {
                analyticsSession.stop(
                    reason: player.state == .ended ? .ended : .replaced,
                    currentTime: player.currentTime,
                    duration: player.duration
                )
                markedWatched = false
                syncCounter = 0
                lastProgressQueued = nil
                didDismissNextPrompt = false
                resumeApplied = true
                nextVideo = nil
                previousVideo = nil
                let oldSubtitleUse = subtitleUse
                subtitleUse = SubtitleUse()
                importedSubtitles = []
                activeTitle = next.displayTitle
                activeTarget = nextTarget
                activeReleaseName = best.raw.behaviorHints?.filename
                analyticsSession = PlaybackAnalyticsSession(
                    target: nextTarget,
                    requestedAt: requestedAt
                )
                PlaybackDiagnostics.shared.endPlayback(playerClosed: false)
                sourceSelectedAt = requestedAt
                let resume = resumeContext()
                analyticsSession.prepareForResume(offset: resume.offset, knownDuration: resume.duration)
                analyticsSession.begin()
                loadMedia(url: url, offset: resume.offset, userAgent: request.userAgent)
                oldSubtitleUse.close()
                showControls = true
                scheduleControlsHide()
                controlsLocked = false
            }
        }
    }

    private func recoverNextEpisodeSelection(
        category: HarborAnalyticsErrorCategory,
        parameters: HarborAnalyticsParameters
    ) async {
        var failureParameters = parameters
        failureParameters[.errorType] = .string(category.rawValue)
        AnalyticsService.shared.log(.playbackStartRequested, parameters: parameters)
        AnalyticsService.shared.log(.playbackFailed, parameters: failureParameters)
        await MainActor.run {
            showNextPrompt = nextVideo != nil
            showControls = true
        }
    }

    // MARK: - Overlay views

    private var controlsOverlay: some View {
        PlayerControlsView(
            player: player,
            customization: customization,
            title: activeTitle,
            episode: activeTarget.episodeCoordinates,
            nextVideo: nextVideo,
            previousVideo: previousVideo,
            onClose: { closePlayer(returnToDetail: true) },
            onShowOptions: {
                controlsHideTask?.cancel()
                showPlaybackOptions = true
            },
            onShowSubtitles: openSubtitlePanel,
            onChangeSource: onReloadSources == nil ? nil : { closePlayer(returnToDetail: false) },
            onPlayNext: playNext,
            onPlayPrevious: { if let previousVideo { playEpisode(previousVideo) } },
            onScrubbing: { editing in
                if editing { controlsHideTask?.cancel() }
                else { scheduleControlsHide() }
            }
        )
    }

    private var errorOverlay: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 36))
                .foregroundColor(Theme.accent)
            Text(HarborLocalization.text("Playback failed"))
                .font(.headline)
                .foregroundColor(.white)
            Text((player.failure ?? .unavailable).message)
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.7))
                .multilineTextAlignment(.center)
            if player.canRetry {
                Button(HarborLocalization.text("Retry playback")) { player.retry() }
                    .buttonStyle(HarborPrimaryButtonStyle())
            }
            if let onReloadSources {
                Button(HarborLocalization.text("Refresh sources")) {
                    closePlayer(returnToDetail: false)
                    onReloadSources()
                }
                .buttonStyle(HarborSecondaryButtonStyle())
            }
            Button(HarborLocalization.text("Close")) { closePlayer(returnToDetail: true) }
                .buttonStyle(HarborPrimaryButtonStyle())
        }
        .padding(24)
        .background(Theme.surface.opacity(0.96), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border, lineWidth: 1))
    }

    private var nextEpisodePrompt: some View {
        VStack(spacing: 14) {
            Text(HarborLocalization.text("Up next"))
                .font(.headline)
                .foregroundColor(.white)
            if let next = nextVideo {
                Text(next.displayTitle)
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.8))
            }
            HStack(spacing: 12) {
                Button(HarborLocalization.text("Dismiss")) {
                    didDismissNextPrompt = true
                    showNextPrompt = false
                }
                    .buttonStyle(HarborSecondaryButtonStyle())
                Button(HarborLocalization.text("Play now")) { playNext() }
                    .buttonStyle(HarborPrimaryButtonStyle())
            }
        }
        .padding(20)
        .background(Theme.surface.opacity(0.96), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border, lineWidth: 1))
    }

}

private struct PlaybackGestureSurface: UIViewRepresentable {
    let controlsLocked: Bool
    let customization: PlayerCustomization
    let accessibilityLabel: String
    let onToggleControls: () -> Void
    let onDoubleTapPlayback: () -> Void
    let onSeekBy: (TimeInterval) -> Void

    final class SurfaceView: UIView {
        weak var coordinator: Coordinator?

        override func accessibilityActivate() -> Bool {
            guard let coordinator, !coordinator.controlsLocked else { return false }
            coordinator.onToggleControls()
            return true
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var controlsLocked: Bool
        var onToggleControls: () -> Void
        var onDoubleTapPlayback: () -> Void
        var doubleTapAction: PlayerCustomization.Layout.DoubleTap = .seek
        var onSeekBy: (TimeInterval) -> Void
        var skipSeconds: Int = 10
        private var initialBrightness: CGFloat?
        weak var singleTapRecognizer: UITapGestureRecognizer?
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        weak var panRecognizer: UIPanGestureRecognizer?

        init(
            controlsLocked: Bool,
            onToggleControls: @escaping () -> Void,
            onDoubleTapPlayback: @escaping () -> Void,
            onSeekBy: @escaping (TimeInterval) -> Void
        ) {
            self.controlsLocked = controlsLocked
            self.onToggleControls = onToggleControls
            self.onDoubleTapPlayback = onDoubleTapPlayback
            self.onSeekBy = onSeekBy
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, !controlsLocked else { return }
            onToggleControls()
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, !controlsLocked, let view = recognizer.view else { return }
            switch doubleTapAction {
            case .seek:
                let x = recognizer.location(in: view).x
                onSeekBy(Double(x < view.bounds.width / 2 ? -skipSeconds : skipSeconds))
            case .playback: onDoubleTapPlayback()
            }
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard !controlsLocked, let view = recognizer.view, view.bounds.height > 0 else {
                initialBrightness = nil
                return
            }
            switch recognizer.state {
            case .began:
                initialBrightness = UIScreen.main.brightness
            case .changed:
                let start = initialBrightness ?? UIScreen.main.brightness
                initialBrightness = start
                let translation = recognizer.translation(in: view)
                UIScreen.main.brightness = min(max(start - translation.y / view.bounds.height, 0), 1)
            default:
                initialBrightness = nil
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard !controlsLocked, let view = gestureRecognizer.view else { return false }
            if gestureRecognizer === panRecognizer, let pan = gestureRecognizer as? UIPanGestureRecognizer {
                let location = pan.location(in: view)
                let velocity = pan.velocity(in: view)
                return location.x > 24 && location.x < view.bounds.width * 0.35 && abs(velocity.y) > abs(velocity.x)
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            !(otherGestureRecognizer.view is UIControl)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            controlsLocked: controlsLocked,
            onToggleControls: onToggleControls,
            onDoubleTapPlayback: onDoubleTapPlayback,
            onSeekBy: onSeekBy
        )
    }

    func makeUIView(context: Context) -> SurfaceView {
        let view = SurfaceView()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.001)
        view.isMultipleTouchEnabled = false
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "harbor.player.control_surface"
        view.accessibilityLabel = accessibilityLabel
        view.accessibilityTraits = .button
        view.coordinator = context.coordinator

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = context.coordinator

        let singleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleSingleTap(_:))
        )
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        singleTap.delegate = context.coordinator

        let pan = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator

        doubleTap.isEnabled = customization.doubleTap
        pan.isEnabled = customization.brightnessGesture
        context.coordinator.skipSeconds = customization.skipSeconds
        context.coordinator.doubleTapAction = customization.layout.doubleTapAction
        context.coordinator.doubleTapRecognizer = doubleTap
        context.coordinator.singleTapRecognizer = singleTap
        context.coordinator.panRecognizer = pan

        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: SurfaceView, context: Context) {
        context.coordinator.controlsLocked = controlsLocked
        context.coordinator.skipSeconds = customization.skipSeconds
        context.coordinator.doubleTapAction = customization.layout.doubleTapAction
        context.coordinator.doubleTapRecognizer?.isEnabled = customization.doubleTap
        context.coordinator.panRecognizer?.isEnabled = customization.brightnessGesture
        context.coordinator.onToggleControls = onToggleControls
        context.coordinator.onDoubleTapPlayback = onDoubleTapPlayback
        context.coordinator.onSeekBy = onSeekBy
        uiView.accessibilityLabel = accessibilityLabel
    }
}
