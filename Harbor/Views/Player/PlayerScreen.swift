import OSLog
import SwiftUI
import UIKit

struct PlayerScreen: View {
    private static let startupLog = Logger(subsystem: "site.harbor.ios", category: "playback-startup")
    private let sourceSelectedAt: Date
    @State private var startupClock: TimeInterval?
    @State private var playbackGeneration: UUID?
    let streamURL: URL
    let userAgent: String?
    let onReloadSources: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var player = VLCPlayerController.shared
    @StateObject private var subtitleEngine = SubtitleEngine()

    @State private var activeTitle: String
    @State private var activeTarget: StreamTarget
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

    private let uiTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(
        streamURL: URL,
        title: String,
        target: StreamTarget,
        playbackRequestedAt: Date = Date(),
        userAgent: String? = nil,
        onReloadSources: (() -> Void)? = nil
    ) {
        self.streamURL = streamURL
        self.sourceSelectedAt = playbackRequestedAt
        self.userAgent = userAgent
        self.onReloadSources = onReloadSources
        _activeTitle = State(initialValue: title)
        _activeTarget = State(initialValue: target)
        _analyticsSession = State(initialValue: PlaybackAnalyticsSession(
            target: target,
            requestedAt: playbackRequestedAt
        ))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerHostView(controller: player)
                .ignoresSafeArea()

            playbackTapSurface

            if player.isBuffering {
                ProgressView()
                    .scaleEffect(1.4)
                    .tint(.white)
            }

            if player.state == .errored {
                errorOverlay
            }

            if showControls, !controlsLocked, player.state != .errored {
                controlsOverlay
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

            if (showControls || controlsLocked), player.state != .errored {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            controlsLocked.toggle()
                            if controlsLocked {
                                controlsHideTask?.cancel()
                            } else {
                                scheduleControlsHide()
                            }
                        } label: {
                            Image(systemName: controlsLocked ? "lock.fill" : "lock.open")
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.64), in: Circle())
                        }
                        .accessibilityLabel(HarborLocalization.text(controlsLocked ? "Unlock playback controls" : "Lock playback controls"))
                    }
                }
                .padding(.trailing, 16)
                .padding(.bottom, showControls && !controlsLocked ? 76 : 16)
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

            if showNextPrompt, let _ = nextVideo {
                nextEpisodePrompt
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showControls)
        .task(id: activeTarget) { await subtitleEngine.load(target: activeTarget) }
        .task(id: activeTarget) { await loadNextEpisodeCandidate() }
        .task(id: automaticSubtitleTrigger) { await preferArabicSubtitleIfAvailable() }
        .background {
            HarborVideoOrientation(active: player.state != .errored)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            HarborPlaybackActivity.shared.begin()
            begin()
        }
        .onChange(of: player.hasRenderedVideoFrame) { rendered in
            guard rendered, let startupClock else { return }
            self.startupClock = nil
            let playerMs = Int((ProcessInfo.processInfo.systemUptime - startupClock) * 1_000)
            let selectionMs = max(0, Int(Date().timeIntervalSince(sourceSelectedAt) * 1_000))
            PlaybackDiagnostics.shared.set("Selection to first frame (ms)", selectionMs)
            PlaybackDiagnostics.shared.set("VLC to first frame (ms)", playerMs)
            Self.startupLog.info("First visible frame: selection=\(selectionMs, privacy: .public) ms, player=\(playerMs, privacy: .public) ms")
        }
        .onDisappear {
            controlsHideTask?.cancel()
            nextPlaybackTask?.cancel()
            persistProgress(force: true)
            analyticsSession.stop(
                reason: playbackStopReason,
                currentTime: player.currentTime,
                duration: player.duration
            )
            player.stop()
            subtitleUse.close()
            PerformanceDiagnostics.shared.recordPlaybackClosedMemory()
            HarborPlaybackActivity.shared.end()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                persistProgress(force: true)
            }
        }
        .onReceive(uiTimer) { _ in
            tick()
        }
        .onChange(of: player.state) { state in
            handlePlaybackState(state)
        }
        .onChange(of: showPlaybackOptions) { isShowing in
            if !isShowing, player.isPlaying, showControls {
                scheduleControlsHide()
            }
        }
        .sheet(isPresented: $showPlaybackOptions) {
            PlayerOptionsSheet(player: player, subtitleEngine: subtitleEngine, subtitleUse: subtitleUse)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Lifecycle

    private func begin() {
        guard !resumeApplied else { return }
        resumeApplied = true
        playbackAuthKey = AuthStore.shared.authKey
        playbackGeneration = AuthStore.shared.generation

        AnalyticsService.shared.setCurrentScreen(.player, screenClass: "PlayerScreen")
        let resume = resumeContext()
        analyticsSession.prepareForResume(offset: resume.offset, knownDuration: resume.duration)
        analyticsSession.begin()
        PlaybackDiagnostics.shared.beginPlayback()
        let started = ProcessInfo.processInfo.systemUptime
        startupClock = started
        player.load(url: streamURL, startAt: resume.offset, userAgent: userAgent)
        PlaybackDiagnostics.shared.set("VLC initialization (ms)", Int((ProcessInfo.processInfo.systemUptime - started) * 1_000))

        scheduleControlsHide()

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
        guard sameVideo, let offset = state.timeOffset, offset > 30_000 else { return (0, 0) }
        return (offset / 1000, (state.duration ?? 0) / 1000)
    }

    private func loadNextEpisodeCandidate() async {
        guard activeTarget.type == "series", let currentVideoId = activeTarget.videoId else { return }
        let candidateTarget = activeTarget
        let meta = try? await AddonClient.shared.metaDetail(
            base: candidateTarget.base, type: "series", id: candidateTarget.metaId
        )
        let videos = (meta?.videos ?? []).sorted {
            ($0.season ?? 0, $0.episode ?? 0) < ($1.season ?? 0, $1.episode ?? 0)
        }
        guard let currentIndex = videos.firstIndex(where: { $0.id == currentVideoId }),
              currentIndex + 1 < videos.count else { return }
        guard !Task.isCancelled, candidateTarget == activeTarget else { return }
        nextVideo = videos[currentIndex + 1]
    }

    private struct AutomaticSubtitleTrigger: Equatable {
        let target: StreamTarget
        let ready: Bool
        let subtitleIDs: [String]
    }

    private var automaticSubtitleTrigger: AutomaticSubtitleTrigger {
        AutomaticSubtitleTrigger(
            target: activeTarget,
            ready: player.state == .playing || player.state == .paused,
            subtitleIDs: subtitleEngine.options(for: "ar").map(\.id)
        )
    }

    private func preferArabicSubtitleIfAvailable() async {
        let trigger = automaticSubtitleTrigger
        guard trigger.ready, player.allowsAutomaticSubtitle,
              PlayerPreferences.load().preferredSubtitleLanguage == "ar" else { return }
        let revision = player.subtitleSelectionRevision
        if let track = player.subtitleTracks.first(where: {
            $0.id >= 0 && SubtitleLanguages.code(forTrackName: $0.name) == "ar"
        }) {
            player.selectEmbeddedSubtitle(track)
            return
        }
        guard subtitleEngine.loadedTarget == trigger.target,
              let candidate = subtitleEngine.options(for: "ar").first,
              let file = try? await subtitleEngine.cachedFile(for: candidate, use: subtitleUse),
              !Task.isCancelled, activeTarget == trigger.target,
              player.subtitleSelectionRevision == revision else { return }
        player.selectExternalSubtitle(
            url: file,
            label: "\(SubtitleLanguages.displayName(for: "ar")) · \(candidate.addonName)"
        )
    }

    // MARK: - Tick / sync

    private func tick() {
        // Skip polling, analytics, and progress writes while the scene is not
        // active. The background transition already persists progress once.
        guard scenePhase == .active else { return }
        player.poll()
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
                let previous = persistenceTask
                persistenceTask = Task {
                    await previous?.value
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

    private func handlePlaybackState(_ state: VLCPlayerController.PlayState) {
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
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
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

    private func persistProgress(force: Bool) {
        guard !activeTarget.isLive, AuthStore.shared.generation == playbackGeneration else { return }
        guard player.duration > 5, player.state != .errored else { return }
        guard !markedWatched else { return }
        guard force || player.currentTime > 5 else { return }
        guard let authKey = playbackAuthKey, authKey == AuthStore.shared.authKey else { return }
        let offset = player.currentTime
        guard force || lastProgressQueued.map({ abs(offset - $0) >= 1 }) != false else { return }
        lastProgressQueued = offset
        let duration = player.duration
        let progressTarget = activeTarget
        let previous = persistenceTask
        persistenceTask = Task {
            await previous?.value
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
            accessibilityLabel: HarborLocalization.text("Toggle playback controls"),
            onToggleControls: { toggleControls() },
            onSeekBy: { delta in
                player.seek(by: delta)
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
            "engine=MobileVLCKit",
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
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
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
        controlsHideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, !controlsLocked, !showPlaybackOptions, player.isPlaying else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                showControls = false
            }
        }
    }

    private func playNext() {
        guard let next = nextVideo, nextPlaybackTask == nil else { return }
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
            guard !Task.isCancelled else { return }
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
                activeTitle = next.displayTitle
                activeTarget = nextTarget
                analyticsSession = PlaybackAnalyticsSession(
                    target: nextTarget,
                    requestedAt: requestedAt
                )
                analyticsSession.begin()
                player.load(url: url, startAt: 0, userAgent: request.userAgent)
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
            title: activeTitle,
            episode: activeTarget.episodeCoordinates,
            nextVideo: nextVideo,
            onClose: { dismiss() },
            onShowOptions: {
                controlsHideTask?.cancel()
                showPlaybackOptions = true
            },
            onPlayNext: playNext,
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
                    onReloadSources()
                    dismiss()
                }
                .buttonStyle(HarborSecondaryButtonStyle())
            }
            Button(HarborLocalization.text("Close")) { dismiss() }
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
    let accessibilityLabel: String
    let onToggleControls: () -> Void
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
        var onSeekBy: (TimeInterval) -> Void
        private var initialBrightness: CGFloat?
        weak var singleTapRecognizer: UITapGestureRecognizer?
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        weak var panRecognizer: UIPanGestureRecognizer?

        init(
            controlsLocked: Bool,
            onToggleControls: @escaping () -> Void,
            onSeekBy: @escaping (TimeInterval) -> Void
        ) {
            self.controlsLocked = controlsLocked
            self.onToggleControls = onToggleControls
            self.onSeekBy = onSeekBy
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, !controlsLocked else { return }
            onToggleControls()
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, !controlsLocked, let view = recognizer.view else { return }
            let x = recognizer.location(in: view).x
            onSeekBy(x < view.bounds.width / 2 ? -10 : 10)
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
        context.coordinator.onToggleControls = onToggleControls
        context.coordinator.onSeekBy = onSeekBy
        uiView.accessibilityLabel = accessibilityLabel
    }
}
