import Foundation
import SwiftUI

struct P2PStatsView: View {
    @ObservedObject private var engine = P2PEngine.shared
    private func bytes(_ count: Int64) -> String { ByteCountFormatter.string(fromByteCount: count, countStyle: .file) }

    var body: some View {
        let n = engine.stats.native
        VStack(alignment: .leading, spacing: 6) {
            Label(HarborLocalization.text(engine.phase), systemImage: "point.3.connected.trianglepath.dotted")
                .font(.headline)
            if engine.owner != nil {
                HStack {
                    Label(bytes(Int64(n.down)) + "/s", systemImage: "arrow.down")
                    Label(bytes(Int64(n.up)) + "/s", systemImage: "arrow.up")
                }
                Text(HarborLocalization.text("Peers %@ · Connected seeds %@", n.peers, n.seeds))
                Text(HarborLocalization.text("Received %@ · Sent %@", bytes(n.received), bytes(n.sent)))
                Text(HarborLocalization.text("Playable buffer %@", bytes(n.ready)))
                Text(n.dht == 1 ? "DHT ✓" : "DHT –")
            }
        }
        .font(.caption.monospacedDigit())
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct P2PPlaybackInfo: View {
    @ObservedObject private var engine = P2PEngine.shared
    var body: some View {
        if engine.owner != nil, P2PPreferences.load(HarborProfiles.shared.activeID).showStats {
            Section("P2P") { P2PStatsView() }
        }
    }
}

struct P2PSettingsView: View {
    let profile: UUID
    @State private var preferences: P2PPreferences
    @State private var limits = P2PLimits.load()
    @State private var confirming = false
    @State private var usage: Int64?
    @State private var failed = false
    @ObservedObject private var engine = P2PEngine.shared

    init(profile: UUID) {
        self.profile = profile
        _preferences = State(initialValue: .load(profile))
    }

    var body: some View {
        Form {
            Section {
                Toggle(HarborLocalization.text("Enable P2P"), isOn: Binding(
                    get: { preferences.enabled },
                    set: { value in
                        if value { confirming = true }
                        else { preferences.enabled = false; preferences.automatic = false }
                    }))
                    .accessibilityIdentifier("harbor.p2p.enable")
                if preferences.enabled {
                    Toggle(HarborLocalization.text("Prefer P2P sources"), isOn: $preferences.prefer)
                    Toggle(HarborLocalization.text("Automatically select a P2P source"), isOn: $preferences.automatic)
                    Toggle(HarborLocalization.text("Show P2P in playback options"), isOn: $preferences.showStats)
                }
            } footer: {
                Text(HarborLocalization.text("One active torrent. P2P always stops on exit or in the background."))
            }
            connection
            storage
            Section {
                P2PStatsView()
                Button(HarborLocalization.text("Restore defaults")) {
                    preferences = P2PPreferences()
                    limits = P2PLimits()
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .onChange(of: preferences) { new in
            UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: P2PPreferences.key(profile))
        }
        .onChange(of: limits) { new in
            UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: P2PLimits.key)
        }
        .task { await measure() }
        .alert(HarborLocalization.text("Enable P2P?"), isPresented: $confirming) {
            Button(HarborLocalization.text("Cancel"), role: .cancel) {}
            Button(HarborLocalization.text("Enable P2P")) { preferences.enabled = true }
        } message: {
            Text(HarborLocalization.text("P2P connects directly to peers. They may see your IP address. Uploads can occur during playback and use data and battery. Only stream content you have permission to access."))
        }
    }

    private var connection: some View {
        Section(HarborLocalization.text("Device network limits")) {
            Toggle(HarborLocalization.text("Allow cellular data"), isOn: $limits.cellular)
            if !limits.cellular { Text(HarborLocalization.text("Wi-Fi only")).foregroundStyle(.secondary) }
            Toggle("DHT", isOn: $limits.dht)
            Toggle(HarborLocalization.text("Peer exchange"), isOn: $limits.pex)
            Toggle(HarborLocalization.text("Local peer discovery"), isOn: $limits.local)
            Stepper(HarborLocalization.text("Connections: %@", limits.connections), value: $limits.connections, in: 8...120, step: 4)
            Stepper(HarborLocalization.text("Download: %@ KiB/s", limits.down), value: $limits.down, in: 0...65536, step: 512)
            Stepper(HarborLocalization.text("Upload: %@ KiB/s", limits.up), value: $limits.up, in: 0...8192, step: 32)
            Text(HarborLocalization.text("A rate of zero means unlimited.")).font(.caption)
            Stepper(HarborLocalization.text("Metadata timeout: %@ s", limits.metadataSeconds), value: $limits.metadataSeconds, in: 15...180, step: 15)
            Stepper(HarborLocalization.text("Piece timeout: %@ s", limits.waitSeconds), value: $limits.waitSeconds, in: 10...120, step: 5)
        }
    }

    private var storage: some View {
        Section(HarborLocalization.text("P2P storage")) {
            Stepper(HarborLocalization.text("Cache limit: %@ GiB", limits.diskGiB), value: $limits.diskGiB, in: 1...128)
            Toggle(HarborLocalization.text("Adaptive prefetch"), isOn: $limits.adaptive)
            Stepper(HarborLocalization.text("Prefetch: %@ MiB", limits.prefetchMiB), value: $limits.prefetchMiB, in: 1...32)
            Toggle(HarborLocalization.text("Delete P2P files after playback"), isOn: $limits.clean)
            if let usage { Text(ByteCountFormatter.string(fromByteCount: usage, countStyle: .file)) }
            Button(HarborLocalization.text("Clear P2P cache"), role: .destructive) {
                Task {
                    do { try await engine.clear(); failed = false; await measure() }
                    catch { failed = true }
                }
            }
            .disabled(engine.owner != nil || engine.clearing)
            if failed { Text(HarborLocalization.text("Could not clear P2P files.")) }
        }
    }

    private func measure() async {
        usage = await Task.detached(priority: .utility) { TorrentStorage.usage(TorrentStorage.root) }.value
    }
}
