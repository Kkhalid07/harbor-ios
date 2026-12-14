import Foundation

/// Counts Harbor's outbound HTTP work without changing the shape of any
/// request. The counters are deliberately not `@Published`: reading them from
/// the diagnostics screen must never invalidate a SwiftUI view, and the
/// bookkeeping has to stay valid when called from actors and background tasks.
final class HarborNetworkActivity {
    static let shared = HarborNetworkActivity()

    struct Snapshot: Equatable {
        var active: Int
        var completed: Int
        var cancelled: Int
        var failed: Int
    }

    private let lock = NSLock()
    private var active = 0
    private var completed = 0
    private var cancelled = 0
    private var failed = 0

    init() {}

    var snapshot: Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(active: active, completed: completed, cancelled: cancelled, failed: failed)
    }

    /// Runs one network request and records exactly one outcome. A request
    /// counts as cancelled when the surrounding task was cancelled or the
    /// system reported `URLError.cancelled`; it never counts twice.
    func perform<Value>(_ operation: () async throws -> Value) async throws -> Value {
        begin()
        do {
            let value = try await operation()
            finish(cancelled: false, failed: false)
            return value
        } catch {
            finish(cancelled: Task.isCancelled || Self.isCancellation(error), failed: true)
            throw error
        }
    }

    /// Resets the counters between diagnostics sessions. Active requests are
    /// preserved so an in-flight load is never reported as finished.
    func resetTotals() {
        lock.lock()
        completed = 0
        cancelled = 0
        failed = 0
        lock.unlock()
    }

    private func begin() {
        lock.lock()
        active += 1
        lock.unlock()
    }

    private func finish(cancelled isCancellation: Bool, failed isFailure: Bool) {
        lock.lock()
        active = max(0, active - 1)
        if isCancellation {
            cancelled += 1
        } else if isFailure {
            failed += 1
        } else {
            completed += 1
        }
        lock.unlock()
    }

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let urlError = error as? URLError
        return urlError?.code == .cancelled
    }
}
