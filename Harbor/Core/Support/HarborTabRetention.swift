import Foundation

/// Keeps only a small working set of tab roots alive.
///
/// Every tab root owns a `NavigationStack` and a screen tree. Visiting all six
/// tabs used to keep six trees (and their view models and artwork) resident
/// forever. Harbour now keeps the selected tab, the home anchor, and the most
/// recently used tab; anything older is released. Catalogs, libraries, addons,
/// and artwork live in shared stores, so returning to a released tab re-renders
/// from cache instead of refetching.
enum HarborTabRetention {
    static let limit = 3

    /// - Parameters:
    ///   - opened: Tabs that currently have a live screen tree.
    ///   - selected: The tab that must never be released.
    ///   - recency: Visit order, oldest first.
    static func retained(
        opened: Set<String>,
        selected: String,
        recency: [String],
        limit capacity: Int = HarborTabRetention.limit
    ) -> Set<String> {
        var result = opened
        var order = recency.filter { opened.contains($0) }
        let room = max(1, capacity)
        guard result.count > room else { return result }

        while result.count > room {
            guard let evicted = order.first(where: { $0 != selected && $0 != "home" }) else {
                // Only protected tabs are left; dropping one would break the
                // anchor or the visible screen.
                break
            }
            result.remove(evicted)
            order.removeAll { $0 == evicted }
        }
        return result
    }
}
