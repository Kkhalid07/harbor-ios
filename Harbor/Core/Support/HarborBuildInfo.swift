import Foundation

/// Build metadata shown in settings and in the performance report.
///
/// `gitCommit` is replaced by the build workflow with the commit being built.
/// Local builds keep `"unknown"`, and the diagnostics screen says so instead of
/// inventing a value.
enum HarborBuildInfo {
    static let gitCommit = "unknown"

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    static var systemVersion: String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }

    static var displayVersion: String {
        "\(version) (\(build))"
    }
}
