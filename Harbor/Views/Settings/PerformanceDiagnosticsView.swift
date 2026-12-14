import SwiftUI
import UIKit

struct PerformanceDiagnosticsView: View {
    @ObservedObject private var diagnostics = PerformanceDiagnostics.shared
    @State private var imageCache = HarborImageCacheState(items: 0, bytes: 0, inFlight: 0)
    @State private var copied = false

    var body: some View {
        List {
            Section(HarborLocalization.text("App information")) {
                LabeledRow(label: HarborLocalization.text("Version"), value: HarborBuildInfo.version)
                LabeledRow(label: HarborLocalization.text("Build"), value: HarborBuildInfo.build)
                LabeledRow(label: HarborLocalization.text("Commit"), value: HarborBuildInfo.gitCommit)
                LabeledRow(label: HarborLocalization.text("App started"), value: diagnostics.launchedAtText)
            }
            .listRowBackground(Theme.surface)

            Section(HarborLocalization.text("Timings")) {
                LabeledRow(
                    label: HarborLocalization.text("Profile open"),
                    value: PerformanceDiagnostics.optionalMilliseconds(diagnostics.profileOpenMilliseconds)
                )
                LabeledRow(
                    label: HarborLocalization.text("Home load"),
                    value: PerformanceDiagnostics.optionalMilliseconds(diagnostics.homeLoadMilliseconds)
                )
            }
            .listRowBackground(Theme.surface)

            Section(HarborLocalization.text("Memory")) {
                LabeledRow(label: HarborLocalization.text("Current memory"),
                           value: PerformanceDiagnostics.bytes(diagnostics.footprintBytes))
                LabeledRow(label: HarborLocalization.text("Peak memory"),
                           value: PerformanceDiagnostics.bytes(diagnostics.peakFootprintBytes))
                LabeledRow(label: HarborLocalization.text("Available memory"),
                           value: PerformanceDiagnostics.bytes(diagnostics.availableBytes))
                LabeledRow(label: HarborLocalization.text("Memory warnings"),
                           value: "\(diagnostics.memoryWarnings)")
            }
            .listRowBackground(Theme.surface)

            Section(HarborLocalization.text("Responsiveness")) {
                LabeledRow(label: HarborLocalization.text("Main-thread stalls"),
                           value: "\(diagnostics.hangEvents)")
                LabeledRow(label: HarborLocalization.text("Longest stall"),
                           value: diagnostics.longestHangMilliseconds > 0
                                ? "\(diagnostics.longestHangMilliseconds) ms"
                                : "—")
            }
            .listRowBackground(Theme.surface)

            Section(HarborLocalization.text("Network")) {
                LabeledRow(label: HarborLocalization.text("Active requests"), value: "\(diagnostics.network.active)")
                LabeledRow(label: HarborLocalization.text("Completed requests"), value: "\(diagnostics.network.completed)")
                LabeledRow(label: HarborLocalization.text("Cancelled requests"), value: "\(diagnostics.network.cancelled)")
                LabeledRow(label: HarborLocalization.text("Failed requests"), value: "\(diagnostics.network.failed)")
            }
            .listRowBackground(Theme.surface)

            Section {
                LabeledRow(label: HarborLocalization.text("Cached images"), value: "\(imageCache.items)")
                LabeledRow(label: HarborLocalization.text("Cached size"),
                           value: PerformanceDiagnostics.bytes(UInt64(imageCache.bytes)))
                LabeledRow(label: HarborLocalization.text("Requests in flight"), value: "\(imageCache.inFlight)")
            } header: {
                Text(HarborLocalization.text("Image cache"))
            } footer: {
                Text(HarborLocalization.text("The image cache reports approximate values because the system may evict entries at any time."))
            }
            .listRowBackground(Theme.surface)

            Section(HarborLocalization.text("Power")) {
                LabeledRow(label: HarborLocalization.text("Low Power Mode"),
                           value: HarborLocalization.text(diagnostics.isLowPowerMode ? "On" : "Off"))
            }
            .listRowBackground(Theme.surface)

            Section {
                Button {
                    Task {
                        let report = await diagnostics.report()
                        UIPasteboard.general.string = report
                        copied = true
                    }
                } label: {
                    Label(HarborLocalization.text(copied ? "Report copied" : "Copy performance report"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }

                Button {
                    Task {
                        diagnostics.sampleMemory()
                        imageCache = await diagnostics.imageCacheState()
                    }
                } label: {
                    Label(HarborLocalization.text("Refresh measurements"), systemImage: "arrow.clockwise")
                }

                Button(role: .destructive) {
                    diagnostics.resetNetworkCounters()
                    imageCache = HarborImageCacheState(items: 0, bytes: 0, inFlight: 0)
                } label: {
                    Label(HarborLocalization.text("Reset session counters"), systemImage: "arrow.counterclockwise")
                }
            } footer: {
                Text(HarborLocalization.text("Measurements are sampled on demand. The report contains no account, addon, or stream details."))
            }
            .listRowBackground(Theme.surface)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(HarborLocalization.text("Performance diagnostics"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("harbor.diagnostics.performance")
        .task {
            diagnostics.sampleMemory()
            imageCache = await diagnostics.imageCacheState()
        }
        .onChange(of: copied) { value in
            guard value else { return }
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                copied = false
            }
        }
    }
}
