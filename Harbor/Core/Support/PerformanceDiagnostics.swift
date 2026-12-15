import Foundation
import QuartzCore
import SwiftUI
import UIKit

/// Approximate artwork-cache occupancy, captured off the actor on demand.
struct HarborImageCacheState: Equatable {
    let items: Int
    let bytes: Int
    let inFlight: Int
}

/// Lightweight, on-demand performance telemetry for the settings screen.
///
/// The store never touches a render path: it samples memory only on explicit
/// lifecycle marks, keeps counts for memory warnings and main-thread stalls,
/// and reads network/image counters that are already maintained elsewhere.
/// Nothing here records URLs, credentials, stream links, or search terms.
@MainActor
final class PerformanceDiagnostics: NSObject, ObservableObject {
    static let shared = PerformanceDiagnostics()

    @Published private(set) var profileOpenMilliseconds: Int?
    @Published private(set) var homeLoadMilliseconds: Int?
    @Published private(set) var memoryWarnings = 0
    @Published private(set) var hangEvents = 0
    @Published private(set) var longestHangMilliseconds = 0
    @Published private(set) var footprintBytes: UInt64 = 0
    @Published private(set) var peakFootprintBytes: UInt64 = 0
    @Published private(set) var availableBytes: UInt64 = 0
    @Published private(set) var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var lastRefresh = Date()

    let launchedAt = Date()

    private var profileChooserStarted: TimeInterval?
    private var profileOpenStarted: TimeInterval?
    private var homeLoadStarted: TimeInterval?
    private var homeLoadRecorded = false
    private var hangWatchdog: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var activated = false

    private override init() { super.init() }

    // MARK: - Lifecycle

    /// Called once from the app entry point; safe to call repeatedly.
    func activate() {
        guard !activated else { return }
        activated = true
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        sampleMemory()
        observeScreenEvents()
        startHangWatchdog()
    }

    private func observeScreenEvents() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.stopHangWatchdog()
                if let id = self?.transitionID { self?.endTransition(id: id) }
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.startHangWatchdog() }
        })
        observers.append(center.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        })
    }

    // MARK: - Measurements

    func beginProfileChooser() {
        profileChooserStarted = ProcessInfo.processInfo.systemUptime
        sampleMemory()
    }

    func finishProfileChooser() {
        // Chooser dwell is a user-decision interval, not a load metric. The
        // picker's OSLog line keeps it for navigation timing, while the
        // published profile-open value is measured from this tap until the
        // home screen's load task starts.
        profileChooserStarted = nil
        profileOpenStarted = ProcessInfo.processInfo.systemUptime
        profileOpenMilliseconds = nil
        sampleMemory()
    }

    /// Called by the home screen once its load task starts, so "profile open"
    /// covers navigation and first render rather than the chooser dwell.
    func markHomeVisible() {
        guard let start = profileOpenStarted else { return }
        profileOpenStarted = nil
        let elapsed = Self.milliseconds(since: start)
        // A home task that only arrives much later is not profile-open work;
        // report nothing rather than a misleading number.
        guard elapsed <= 30_000 else { return }
        profileOpenMilliseconds = elapsed
        profileMemoryBytes = HarborMemory.footprint()
        sampleMemory()
    }

    /// Starts the home-load clock when the home screen's load task begins.
    /// A profile switch clears the recorded flag so the next profile is
    /// measured once.
    func beginHomeLoad() {
        guard !homeLoadRecorded else { return }
        // Restart the clock on every attempt: a cancelled attempt must not
        // leak its start time into a later measurement.
        homeLoadStarted = ProcessInfo.processInfo.systemUptime
    }

    func finishHomeLoad() {
        guard let start = homeLoadStarted else { return }
        homeLoadStarted = nil
        homeLoadRecorded = true
        homeLoadMilliseconds = Self.milliseconds(since: start)
        sampleMemory()
    }

    func resetSessionMeasurements() {
        homeLoadRecorded = false
        homeLoadStarted = nil
        homeLoadMilliseconds = nil
        pageDataTimes.removeAll()
        // Keep an in-flight profile-open start: the picker records it in the
        // same tap that changes `activeID`, and this reset runs afterwards.
        profileOpenMilliseconds = nil
    }

    func noteMemoryWarning() {
        memoryWarnings += 1
        sampleMemory()
    }

    // MARK: - Memory

    private var pendingNavigation: (id: String, start: TimeInterval)?
    private var profileMemoryBytes: UInt64?
    private var playbackClosedMemoryBytes: UInt64?

    func recordPlaybackClosedMemory() {
        playbackClosedMemoryBytes = HarborMemory.footprint()
    }

    private var latestNavigation: (id: String, selection: Int, layout: Int?)?
    private var homeModelInitializations = 0
    private var pageDataTimes: [String: Int] = [:]
    // Sample only during shared transitions. A late display-link callback is a
    // scheduling gap, not proof of a dropped GPU frame or a measured FPS rate.
    private var transitionID: UUID?
    private var transitionStart: TimeInterval?
    private var displayLink: CADisplayLink?
    private var expectedTick: CFTimeInterval?
    private var lateIntervals = 0
    private var maximumGap = 0

    func beginTransition(id: UUID) {
        displayLink?.invalidate()
        transitionID = id
        transitionStart = ProcessInfo.processInfo.systemUptime
        expectedTick = nil
        let link = CADisplayLink(target: self, selector: #selector(sampleTransition(_:)))
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func sampleTransition(_ link: CADisplayLink) {
        guard link === displayLink else { return }
        defer { expectedTick = link.targetTimestamp }
        guard let expectedTick else { return }
        let gap = link.timestamp - expectedTick
        let interval = link.targetTimestamp - link.timestamp
        guard interval > 0, gap > interval * 0.5 else { return }
        lateIntervals += 1
        maximumGap = max(maximumGap, Int((gap * 1_000).rounded()))
    }

    func endTransition(id: UUID) {
        guard transitionID == id else { return }
        displayLink?.invalidate()
        displayLink = nil
        transitionID = nil
        if let transitionStart { recordInteraction("Last shared animation", since: transitionStart) }
        transitionStart = nil
        expectedTick = nil
    }

    private var recentInteractions: [String: Int] = [:]

    func recordInteraction(_ label: String, since started: TimeInterval) {
        recentInteractions[label] = Self.milliseconds(since: started)
    }

    func recordPageData(id: String, started: TimeInterval) {
        pageDataTimes[id] = Self.milliseconds(since: started)
    }

    func noteHomeModelInitialization() {
        #if DEBUG
        homeModelInitializations += 1
        #endif
    }

    func tabSelectionStarted(id: String) {
        pendingNavigation = (id, ProcessInfo.processInfo.systemUptime)
    }

    func tabSelectionChanged(id: String) {
        guard let navigation = pendingNavigation, navigation.id == id else { return }
        latestNavigation = (id, Self.milliseconds(since: navigation.start), nil)
    }

    func tabViewLaidOut(id: String) {
        guard let navigation = pendingNavigation, navigation.id == id,
              let latestNavigation, latestNavigation.id == id else { return }
        pendingNavigation = nil
        self.latestNavigation = (id, latestNavigation.selection, Self.milliseconds(since: navigation.start))
    }

    func sampleMemory() {
        if let footprint = HarborMemory.footprint() {
            footprintBytes = footprint
            peakFootprintBytes = max(peakFootprintBytes, footprint)
        }
        if let available = HarborMemory.available() {
            availableBytes = available
        }
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        lastRefresh = Date()
    }

    // MARK: - Main-thread stalls

    private func startHangWatchdog() {
        guard hangWatchdog == nil, activated else { return }
        hangWatchdog = Task { [weak self] in
            let interval: TimeInterval = 2
            var last = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard !Task.isCancelled else { return }
                let now = ProcessInfo.processInfo.systemUptime
                // A wide margin keeps normal scheduling jitter out of the count.
                let stalled = now - last - interval
                if stalled > 0.4 {
                    self?.recordHang(milliseconds: Int(stalled * 1_000))
                }
                last = now
            }
        }
    }

    private func stopHangWatchdog() {
        hangWatchdog?.cancel()
        hangWatchdog = nil
    }

    private func recordHang(milliseconds: Int) {
        hangEvents += 1
        longestHangMilliseconds = max(longestHangMilliseconds, milliseconds)
    }

    // MARK: - Report

    func imageCacheState() async -> HarborImageCacheState {
        let statistics = await ArtworkLoader.shared.statistics()
        return HarborImageCacheState(
            items: statistics.cachedItems,
            bytes: statistics.cachedBytes,
            inFlight: statistics.inFlight
        )
    }

    /// Builds the copyable report. Total network counts are read live and the
    /// per-session totals are reset only when the user asks for it.
    func report() async -> String {
        sampleMemory()
        let network = HarborNetworkActivity.shared.snapshot
        let images = await imageCacheState()
        var lines = [
            "Harbor performance diagnostics",
            "Generated: \(Self.isoFormatter.string(from: Date()))",
            "App version: \(HarborBuildInfo.version) (\(HarborBuildInfo.build))",
            "Git commit: \(HarborBuildInfo.gitCommit)",
            "System: \(HarborBuildInfo.systemVersion)",
            "Low Power Mode: \(isLowPowerMode ? "on" : "off")",
            "App started: \(Self.isoFormatter.string(from: launchedAt))",
            "Profile opened in: \(Self.optionalMilliseconds(profileOpenMilliseconds))",
            "Home loaded in: \(Self.optionalMilliseconds(homeLoadMilliseconds))",
            "Memory now: \(Self.bytes(footprintBytes))",
            "Session peak memory: \(Self.bytes(peakFootprintBytes))",
            "Available memory: \(availableBytes > 0 ? Self.bytes(availableBytes) : "unknown")",
            "Active playback sessions: \(HarborPlaybackActivity.shared.isPlaying ? 1 : 0)",
            "Audio output stop latency: unavailable",
            "Shared animation late display-link intervals: \(lateIntervals), largest gap: \(maximumGap) ms",
            "Memory warnings: \(memoryWarnings)",
            "Main-thread stalls: \(hangEvents)\(longestHangMilliseconds > 0 ? " (longest \(longestHangMilliseconds) ms)" : "")",
            "Network active: \(network.active)",
            "Network completed: \(network.completed)",
            "Network cancelled: \(network.cancelled)",
            "Network failed: \(network.failed)",
        ]
        if let profileMemoryBytes { lines.append("Memory at profile activation: \(Self.bytes(profileMemoryBytes))") }
        if let playbackClosedMemoryBytes { lines.append("Memory after player teardown: \(Self.bytes(playbackClosedMemoryBytes))") }
        if let latestNavigation {
            lines.append("Tab selection (\(latestNavigation.id)): \(latestNavigation.selection) ms")
            lines.append("Tab layout after tap: \(Self.optionalMilliseconds(latestNavigation.layout))")
        }
        #if DEBUG
        lines.append("Home models initialized: \(homeModelInitializations)")
        #endif
        for label in recentInteractions.keys.sorted() {
            if let value = recentInteractions[label] { lines.append("\(label): \(value) ms") }
        }
        for id in pageDataTimes.keys.sorted() {
            lines.append("Page data (\(id)): \(Self.optionalMilliseconds(pageDataTimes[id]))")
        }
        lines.append(images.items > 0
            ? "Image cache: \(images.items) items, \(Self.bytes(UInt64(images.bytes))) (approximate)"
            : "Image cache: empty")
        lines.append("Image requests in flight: \(images.inFlight)")
        lines.append(P2PEngine.shared.report)
        return lines.joined(separator: "\n")
    }

    func resetNetworkCounters() {
        HarborNetworkActivity.shared.resetTotals()
        hangEvents = 0
        longestHangMilliseconds = 0
        memoryWarnings = 0
        lastRefresh = Date()
    }

    // MARK: - Formatting

    var network: HarborNetworkActivity.Snapshot { HarborNetworkActivity.shared.snapshot }

    var launchedAtText: String { Self.isoFormatter.string(from: launchedAt) }

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withSpaceBetweenDateAndTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    private static func milliseconds(since start: TimeInterval) -> Int {
        max(0, Int((ProcessInfo.processInfo.systemUptime - start) * 1_000))
    }

    static func optionalMilliseconds(_ value: Int?) -> String {
        value.map { "\($0) ms" } ?? "—"
    }

    static func bytes(_ value: UInt64) -> String {
        guard value > 0 else { return "—" }
        let megabytes = Double(value) / 1_048_576
        return String(format: "%.1f MB", locale: Locale(identifier: "en_US_POSIX"), megabytes)
    }
}
