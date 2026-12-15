import CryptoKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct ImportedPlayerSubtitle: Identifiable {
    let id = UUID()
    let file: URL
    let name: String
}

@MainActor
struct PlayerSubtitlePanel<Engine: PlaybackEngine>: View {
    @ObservedObject var player: Engine
    @ObservedObject var engine: SubtitleEngine
    @Binding var imported: [ImportedPlayerSubtitle]
    let target: StreamTarget
    let releaseName: String?
    let use: SubtitleUse
    let profileID: UUID
    let onClose: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var mode: Mode = .tracks
    @State private var filter: Filter = .all
    @State private var language: String?
    @State private var preferred = ""
    @State private var query = ""
    @State private var showSearch = false
    @State private var showImporter = false
    @State private var download: Task<Void, Never>?
    @State private var refresh: Task<Void, Never>?
    @State private var loadingID: String?
    @State private var loadRevision = UUID()
    @State private var previousTrack: String?
    @State private var error: String?
    @State private var cueQuery = ""
    @State private var cues: [SubtitleCue] = []
    @State private var cueTask: Task<Void, Never>?
    @State private var readingCues = false
    @State private var capturedTime: TimeInterval?
    @State private var step: Double = 0.1
    @State private var history: [String]
    @State private var scale = 100.0
    @State private var position = 0.0
    @State private var color = SubtitleTextColor.white
    @State private var style = SubtitleStyle.defaults

    private enum Mode: Equatable { case tracks, timing, appearance }
    private enum Filter: String, CaseIterable {
        case all = "All", embedded = "Embedded", external = "External", forced = "Forced subtitles", sdh = "SDH subtitles"
    }

    private struct Row: Identifiable {
        enum Item {
            case embedded(PlayerMediaTrack), addon(AddonSubtitle), imported(ImportedPlayerSubtitle)
        }
        let id: String
        let name: String
        let language: String?
        let detail: String
        let selectionLabel: String?
        let item: Item
        var isEmbedded: Bool {
            if case .embedded = item { return true }
            return false
        }
        var forced: Bool { hasMarker("forced") }
        var sdh: Bool { hasMarker("sdh") || hasMarker("hearing impaired") }

        private func hasMarker(_ token: String) -> Bool {
            name.range(of: "(?i)(?<![A-Za-z0-9])" + token + "(?![A-Za-z0-9])", options: .regularExpression) != nil
        }
    }

    private typealias RowPriority = (language: Int, episode: Int, release: Int, history: Int, source: Int)
    private typealias RankedRow = (row: Row, priority: RowPriority)

    init(player: Engine, engine: SubtitleEngine, imported: Binding<[ImportedPlayerSubtitle]>,
         target: StreamTarget, releaseName: String?, use: SubtitleUse, profileID: UUID, onClose: @escaping () -> Void) {
        self.player = player
        self.engine = engine
        _imported = imported
        self.target = target
        self.releaseName = releaseName
        self.use = use
        self.profileID = profileID
        self.onClose = onClose
        let stored = PlayerPreferences.load(profileID: profileID)
        _preferred = State(initialValue: stored.preferredSubtitleLanguage)
        _scale = State(initialValue: player.subtitleScale)
        _position = State(initialValue: player.subtitleVerticalPosition)
        _color = State(initialValue: player.subtitleColor)
        _style = State(initialValue: stored.subtitleStyle)
        _history = State(initialValue: UserDefaults.standard.stringArray(forKey: Self.historyKey(profileID)) ?? [])
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height && geometry.size.width >= 620
            let width = wide ? geometry.size.width * 0.61 : geometry.size.width - 16
            let height = wide ? geometry.size.height - 16 : min(620, geometry.size.height * 0.80)
            let list = mode == .tracks ? rows : []
            VStack(spacing: 0) {
                if mode == .tracks, player.activeExternalSubtitleFile != nil {
                    Button { startCueSync() } label: {
                        Label(HarborLocalization.text("Sync to the line you hear"), systemImage: "waveform")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 40)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
                    }
                    .buttonStyle(.plain)
                    .padding([.horizontal, .top], 10)
                }
                header(count: list.count)
                Divider()
                switch mode {
                case .tracks: tracks(list, wide: wide)
                case .timing: timing
                case .appearance: appearance
                }
            }
            .frame(width: max(0, width), height: max(0, height))
            .background {
                let shape = RoundedRectangle(cornerRadius: 21)
                if reduceTransparency { shape.fill(Color(white: 0.12)) }
                else { shape.fill(.thinMaterial).overlay { shape.fill(.black.opacity(0.75)) } }
            }
            .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(.white.opacity(0.16)).allowsHitTesting(false) }
            .clipShape(RoundedRectangle(cornerRadius: 21))
            .position(x: wide ? geometry.size.width - width / 2 - 8 : geometry.size.width / 2,
                      y: wide ? geometry.size.height / 2 : geometry.size.height - height / 2 - 8)
        }
        .accessibilityIdentifier("harbor.player.subtitlePanel")
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): importSubtitle(url)
            case .failure: error = HarborLocalization.text("Could not load this subtitle file.")
            }
        }
        .onDisappear { download?.cancel(); refresh?.cancel(); cueTask?.cancel() }
        .onChange(of: player.activeExternalSubtitleFile) { _ in
            cueTask?.cancel()
            capturedTime = nil
            readingCues = false
            cues = []
        }
    }

    private func header(count: Int) -> some View {
        HStack(spacing: 2) {
            Text(HarborLocalization.text(mode == .appearance ? "Subtitle appearance" : mode == .timing ? "Subtitle timing" : "Subtitles"))
                .font(.headline).lineLimit(1)
                .accessibilityIdentifier(mode == .appearance ? "harbor.player.appearance.heading" : "harbor.player.subtitles.heading")
            if mode == .tracks {
                Text(count.formatted()).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if mode != .tracks {
                icon("list.bullet", "Subtitle tracks") { mode = .tracks }
            }
            icon("clock", "Subtitle timing") { capturedTime = nil; cueTask?.cancel(); mode = .timing }
                .accessibilityIdentifier("harbor.player.subtitleTiming")
            icon("textformat", "Subtitle appearance") { mode = .appearance }
                .accessibilityIdentifier("harbor.player.subtitleAppearance")
            icon("xmark", "Close", action: onClose)
                .accessibilityIdentifier("harbor.player.subtitles.close")
        }
        .padding(.leading, 14)
        .padding(.trailing, 5)
    }

    private func tracks(_ list: [Row], wide: Bool) -> some View {
        let filtered: [Row] = list.filter { row in
            guard matches(row, filter), language == nil || row.language == language else { return false }
            return query.isEmpty || row.name.localizedCaseInsensitiveContains(query)
                || row.detail.localizedCaseInsensitiveContains(query)
        }
        let selected = selectedRow(in: list)
        return VStack(spacing: 0) {
            if wide {
                HStack(spacing: 0) {
                    ScrollView { languageList(list, selected: selected) }
                        .environment(\.layoutDirection, layoutDirection)
                        .frame(width: 130)
                    Divider()
                    catalog(filtered, all: list, selected: selected)
                        .environment(\.layoutDirection, layoutDirection)
                }
                .environment(\.layoutDirection, .leftToRight)
            } else {
                ScrollView(.horizontal) { languageList(list, selected: selected, horizontal: true) }
                    .scrollIndicators(.hidden)
                catalog(filtered, all: list, selected: selected)
            }
            if let error = error ?? player.subtitleError {
                Text(error).font(.caption).foregroundStyle(.orange).padding(.horizontal, 8)
            }
            Divider()
            HStack(spacing: 0) {
                icon("magnifyingglass", "Search subtitle results") { showSearch.toggle(); if !showSearch { query = "" } }
                    .accessibilityIdentifier("harbor.player.subtitleSearch")
                if showSearch {
                    TextField(HarborLocalization.text("Search subtitle results"), text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    Button(HarborLocalization.text("Search subtitle results")) { showSearch = true }
                        .font(.caption).lineLimit(1)
                }
                Spacer(minLength: 0)
                if engine.isLoading { ProgressView().controlSize(.small) }
                icon("arrow.clockwise", "Search all subtitle sources") { reload() }.disabled(engine.isLoading)
                icon("folder", "Import subtitle file") { showImporter = true }
                    .accessibilityIdentifier("harbor.player.subtitleImport")
            }
            .padding(.horizontal, 7)
        }
    }

    private func catalog(_ filtered: [Row], all: [Row], selected: Row?) -> some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    ForEach(Filter.allCases, id: \.self) { choice in
                        let count = all.filter { matches($0, choice) }.count
                        chip(HarborLocalization.text(choice.rawValue) + " " + count.formatted(), selected: filter == choice) {
                            filter = choice
                        }
                    }
                }.padding(8)
            }
            .scrollIndicators(.hidden)
            ScrollView {
                if filtered.isEmpty {
                    Text(engine.isLoading ? HarborLocalization.text("Loading subtitles")
                         : engine.errorMessage ?? HarborLocalization.text("No subtitles match these filters."))
                        .font(.footnote).foregroundStyle(.secondary).padding(14)
                } else {
                    LazyVStack(spacing: 5) {
                        ForEach(filtered) { row in
                            Button { select(row) } label: { rowLabel(row, selected: selected?.id == row.id) }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected?.id == row.id ? .isSelected : [])
                        }
                    }.padding(.horizontal, 9)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    @ViewBuilder
    private func languageList(_ list: [Row], selected: Row?, horizontal: Bool = false) -> some View {
        let counts = Dictionary(grouping: list.compactMap(\.language), by: { $0 }).mapValues(\.count)
        let codes = counts.keys.sorted { languageOrder($0) < languageOrder($1) }
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        layout {
            let enabled = selected != nil || player.selectedSubtitleTrackId >= 0 || player.selectedExternalSubtitleLabel != nil
            chip(HarborLocalization.text(enabled ? "Subtitles on" : "Subtitles off"), selected: enabled) {
                if enabled {
                    previousTrack = selected?.id
                    cancelDownload()
                    player.disableSubtitles()
                } else if let row = list.first(where: { $0.id == previousTrack }) ?? list.first {
                    select(row)
                }
            }
            .disabled(!enabled && list.isEmpty)
            chip(HarborLocalization.text("All languages"), selected: language == nil) { language = nil }
            ForEach(codes, id: \.self) { code in
                let name = SubtitleLanguages.displayName(for: code)
                chip(name + " " + (counts[code] ?? 0).formatted(), selected: language == code) {
                    language = code
                }
                .accessibilityLabel(Text(name))
            }
            Menu {
                    Button(HarborLocalization.text("Default track selection")) { setPreferred("") }
                    ForEach(Array(Set(codes + ["ar", "en"])).sorted(), id: \.self) { code in
                        Button(SubtitleLanguages.displayName(for: code)) { setPreferred(code) }
                    }
                } label: {
                    Label(HarborLocalization.text("Preferred subtitle language"), systemImage: "star")
                        .font(.caption).lineLimit(2)
            }.padding(.top, horizontal ? 0 : 4)
        }.padding(8)
    }

    private func rowLabel(_ row: Row, selected: Bool) -> some View {
        HStack(spacing: 10) {
            if loadingID == row.id { ProgressView().controlSize(.small) }
            else { Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? Color.white : Color.white.opacity(0.55)) }
            VStack(alignment: .leading, spacing: 4) {
                Text(row.name).font(.subheadline.weight(.medium)).lineLimit(2)
                Text(row.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .contentShape(Rectangle())
        .background(selected ? .white.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(selected ? 0.19 : 0), lineWidth: 1) }
    }

    private var timing: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(HarborLocalization.text("Subtitle offset: %@ s", String(format: "%+.1f", player.subtitleDelay)))
                    .font(.subheadline.monospacedDigit())
                Picker(HarborLocalization.text("Timing adjustment step"), selection: $step) {
                    ForEach([0.1, 0.5, 1.0], id: \.self) { Text(HarborLocalization.text("%@ s", $0.formatted())).tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    Button(HarborLocalization.text("Advance subtitles")) { player.setSubtitleDelay(player.subtitleDelay - step) }
                    Button(HarborLocalization.text("Delay subtitles")) { player.setSubtitleDelay(player.subtitleDelay + step) }
                    Button(HarborLocalization.text("Reset timing")) { player.setSubtitleDelay(0) }
                }.buttonStyle(.bordered)
                if let capturedTime {
                    Text(HarborLocalization.text("Choose the line heard when sync was tapped.")).font(.caption)
                    TextField(HarborLocalization.text("Find a subtitle line"), text: $cueQuery)
                        .textFieldStyle(.roundedBorder)
                    let matches = cueMatches(near: capturedTime)
                    if readingCues { ProgressView() }
                    else if matches.isEmpty {
                        Text(HarborLocalization.text("No timestamped lines found.")).font(.caption).foregroundStyle(.secondary)
                    }
                    LazyVStack(alignment: .leading) {
                        ForEach(matches) { cue in
                            Button {
                                if let offset = SubtitleCue.offset(playbackPosition: capturedTime, cueStart: cue.start) {
                                    player.setSubtitleDelay(offset)
                                    self.capturedTime = nil
                                }
                            } label: {
                                Text(cue.text).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }.padding(14)
        }.scrollDismissesKeyboard(.interactively)
    }

    private var appearance: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(HarborLocalization.text("Subtitle size"))
                Slider(value: $scale, in: 50...200, step: 5)
                    .accessibilityLabel(HarborLocalization.text("Subtitle size"))
                Text(HarborLocalization.text("Vertical position"))
                Slider(value: $position, in: 0...300, step: 10)
                    .accessibilityLabel(HarborLocalization.text("Vertical position"))
                Picker(HarborLocalization.text("Subtitle text color"), selection: $color) {
                    ForEach(SubtitleTextColor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                SubtitleStyleControls(style: $style)
                SubtitleStylePreview(scale: scale, position: position, textColor: color, style: style)
                Button(HarborLocalization.text("Save appearance for next video")) {
                    player.saveSubtitleAppearance(scale: scale, verticalPosition: position, textColor: color, style: style)
                    mode = .tracks
                }.buttonStyle(.borderedProminent)
                Button(HarborLocalization.text("Apply subtitle appearance")) {
                    player.applySubtitleAppearance(scale: scale, verticalPosition: position, textColor: color, style: style)
                    mode = .tracks
                }.buttonStyle(.bordered)
                Button(HarborLocalization.text("Reset subtitle appearance")) {
                    scale = PlayerPreferences.defaults.subtitleScale
                    position = PlayerPreferences.defaults.subtitlePosition
                    color = .white
                    style = .defaults
                }
                Text(HarborLocalization.text("Applying text appearance reloads the stream at the current time. Delay changes apply immediately."))
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(14)
        }
    }

    private var rows: [Row] {
        let embeddedTracks = player.subtitleTracks.filter { $0.id >= 0 }
        let embedded: [Row] = embeddedTracks.map { track -> Row in
            let code = SubtitleLanguages.code(forTrackName: track.name)
            let languageName = code.map { SubtitleLanguages.displayName(for: $0) }
            let labels: [String?] = [languageName, HarborLocalization.text("Embedded")]
            let description = labels.compactMap { $0 }.joined(separator: " · ")
            return Row(id: "track-\(track.id)", name: track.name, language: code,
                       detail: description, selectionLabel: nil, item: .embedded(track))
        }
        let external: [Row] = engine.subtitles.map { subtitle -> Row in
            let format = URL(string: subtitle.raw.url)?.pathExtension.uppercased()
            let labels = [SubtitleLanguages.displayName(for: subtitle.languageCode), subtitle.addonName, format ?? ""]
            let detail = labels.filter { !$0.isEmpty }.joined(separator: " · ")
            return Row(id: "addon-\(subtitle.id)", name: subtitle.displayName, language: subtitle.languageCode,
                       detail: detail, selectionLabel: subtitle.selectedLabel, item: .addon(subtitle))
        }
        let local: [Row] = imported.map { subtitle -> Row in
            let detail = HarborLocalization.text("Imported") + " · " + subtitle.file.pathExtension.uppercased()
            return Row(id: subtitle.id.uuidString, name: subtitle.name, language: nil,
                       detail: detail, selectionLabel: subtitle.name, item: .imported(subtitle))
        }

        var allRows: [Row] = embedded
        allRows.append(contentsOf: external)
        allRows.append(contentsOf: local)

        let known: Set<String> = Set(history)
        let ranked: [RankedRow] = allRows.map { row -> RankedRow in
            (row: row, priority: priority(for: row, known: known))
        }
        let ordered: [RankedRow] = ranked.sorted { lhs, rhs -> Bool in
            if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
            if lhs.row.name != rhs.row.name { return lhs.row.name < rhs.row.name }
            return lhs.row.id < rhs.row.id
        }
        return ordered.map { $0.row }
    }

    private func priority(for row: Row, known: Set<String>) -> RowPriority {
        let language = row.language == preferred ? 0 : 1
        let episode = episodeRank(row)
        let release = releaseRank(row)
        let wasUsed = !known.isEmpty && row.selectionLabel.map { known.contains(historyID($0)) } == true
        let source = row.isEmbedded ? 0 : 1
        return (language: language, episode: episode, release: release, history: wasUsed ? 0 : 1, source: source)
    }

    private func releaseRank(_ row: Row) -> Int {
        guard let releaseName, case .addon(let item) = row.item else { return 1 }
        let source = normalizedFilename(releaseName)
        guard !source.isEmpty else { return 1 }
        let candidates = [item.raw.movieReleaseName, item.raw.subtitleFileName].compactMap { $0 }
        return candidates.contains { normalizedFilename($0) == source } ? 0 : 1
    }

    private func normalizedFilename(_ value: String) -> String {
        let filename = (String(value.prefix(300)) as NSString).lastPathComponent
        let extensionName = (filename as NSString).pathExtension.lowercased()
        let knownFormats = Set(SubtitleCue.formats + ["mkv", "mp4", "mov", "ts", "webm", "m4v"])
        let stem = knownFormats.contains(extensionName) ? (filename as NSString).deletingPathExtension : filename
        return stem.lowercased().components(separatedBy: .alphanumerics.inverted).joined()
    }

    private static func historyKey(_ profile: UUID) -> String {
        HarborProfiles.scoped("harbor.subtitle.recent", for: profile)
    }

    private func historyID(_ value: String) -> String {
        SHA256.hash(data: Data(value.prefix(500).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func recordSuccessfulChoice(_ value: String) {
        let key = historyID(value)
        history = Array(([key] + history.filter { $0 != key }).prefix(30))
        UserDefaults.standard.set(history, forKey: Self.historyKey(profileID))
    }

    private func selectedRow(in rows: [Row]) -> Row? {
        if let label = player.selectedExternalSubtitleLabel { return rows.first { $0.selectionLabel == label } }
        return rows.first { $0.id == "track-\(player.selectedSubtitleTrackId)" }
    }

    private func episodeRank(_ row: Row) -> Int {
        guard let season = target.seasonNumber, let episode = target.episodeNumber else { return 1 }
        let name: String
        if case .addon(let item) = row.item { name = row.name + " " + (item.raw.movieReleaseName ?? "") }
        else { name = row.name }
        return name.range(of: "(?i)(?:s0*\(season)e0*\(episode)|\(season)x0*\(episode))(?![0-9])", options: .regularExpression) == nil ? 1 : 0
    }

    private func languageOrder(_ code: String) -> (Int, String) {
        (code == preferred ? 0 : 1, SubtitleLanguages.displayName(for: code))
    }

    private func matches(_ row: Row, _ filter: Filter) -> Bool {
        switch filter {
        case .all: return true
        case .embedded: return row.isEmbedded
        case .external: return !row.isEmbedded
        case .forced: return row.forced
        case .sdh: return row.sdh
        }
    }

    private func setPreferred(_ code: String) {
        preferred = code
        var prefs = PlayerPreferences.load(profileID: profileID)
        prefs.preferredSubtitleLanguage = code
        prefs.save(profileID: profileID)
        if !code.isEmpty, let row = rows.first(where: { $0.language == code }) { select(row) }
    }

    private func select(_ row: Row) {
        cancelDownload()
        error = nil
        previousTrack = row.id
        switch row.item {
        case .embedded(let track): player.selectEmbeddedSubtitle(track)
        case .imported(let item): player.selectExternalSubtitle(url: item.file, label: item.name)
        case .addon(let item):
            loadSubtitle(id: row.id) {
                let url = try await engine.cachedFile(for: item, use: use)
                try Task.checkCancellation()
                guard use.isActive else { return }
                player.selectExternalSubtitle(url: url, label: item.selectedLabel)
                if player.activeExternalSubtitleFile == url { recordSuccessfulChoice(item.selectedLabel) }
            }
        }
    }

    private func importSubtitle(_ source: URL) {
        loadSubtitle(id: "import") {
            let url = try await SubtitleFileCache.shared.importFile(source, use: use)
            try Task.checkCancellation()
            guard use.isActive else { return }
            let item = ImportedPlayerSubtitle(file: url, name: source.lastPathComponent)
            imported.append(item)
            language = nil
            filter = .external
            query = ""
            player.selectExternalSubtitle(url: item.file, label: item.name)
        }
    }

    private func loadSubtitle(id: String, _ load: @escaping @MainActor () async throws -> Void) {
        cancelDownload()
        error = nil
        player.beginManualSubtitleSelection()
        loadingID = id
        let revision = loadRevision
        let started = ProcessInfo.processInfo.systemUptime
        download = Task {
            guard !Task.isCancelled, use.isActive, loadRevision == revision else { return }
            defer { if loadRevision == revision { loadingID = nil; download = nil } }
            do {
                try await load()
                try Task.checkCancellation()
                PerformanceDiagnostics.shared.recordInteraction("Subtitle file selection", since: started)
            } catch {
                if !Task.isCancelled, loadRevision == revision {
                    self.error = HarborLocalization.text("Could not load this subtitle file.")
                }
            }
        }
    }

    private func cancelDownload() {
        download?.cancel()
        download = nil
        loadRevision = UUID()
        loadingID = nil
    }

    private func reload() {
        refresh?.cancel()
        refresh = Task { await engine.load(target: target) }
    }

    private func startCueSync() {
        guard let file = player.activeExternalSubtitleFile else { return }
        let time = player.currentTime
        cueTask?.cancel()
        capturedTime = time
        cues = []
        readingCues = true
        cueQuery = ""
        mode = .timing
        cueTask = Task {
            let parsed = try? await withThrowingTaskGroup(of: [SubtitleCue].self) { group in
                group.addTask { try SubtitleCue.read(from: file) }
                return try await group.next() ?? []
            }
            guard !Task.isCancelled, use.isActive, player.activeExternalSubtitleFile == file else { return }
            cues = parsed ?? []
            readingCues = false
        }
    }

    private func cueMatches(near capturedTime: TimeInterval) -> [SubtitleCue] {
        let reachable = cues.filter {
            SubtitleCue.offset(playbackPosition: capturedTime, cueStart: $0.start) != nil
                && (cueQuery.isEmpty || $0.text.localizedCaseInsensitiveContains(cueQuery))
        }
        return Array(reachable.sorted { abs($0.start - capturedTime) < abs($1.start - capturedTime) }.prefix(60))
    }

    private func icon(_ symbol: String, _ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(HarborLocalization.text(text))
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.caption.weight(selected ? .bold : .medium)).lineLimit(2)
                .padding(.horizontal, 9).frame(minHeight: 38)
                .background(selected ? .white.opacity(0.17) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
