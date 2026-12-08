import Foundation

/// Pure refresh policy for the Keep status lane. Presence-gated like the
/// Obsidian footer: unattended checks wait for input, so only a panel show
/// or a human gesture sends `-r`. Bob's own gates (`check_interval`,
/// single flight, backoff) decide whether Keep is contacted; a gated `-r`
/// is otherwise a cheap cache read.
public enum KeepStatusRefreshPolicy {
    /// A shown panel with a last read this old (or older) refreshes
    /// instead of painting the cache. Ten minutes while unconfigured so
    /// a fresh `bob gkeep login` surfaces without hammering the cache.
    public static func showStaleAfter(configured: Bool) -> TimeInterval {
        configured ? 10 : 600
    }

    /// True when showing the panel must spawn a refresh: the store is
    /// dirty, nothing has ever been read, or the last read is at least
    /// `showStaleAfter` old. Otherwise the panel paints the cached
    /// same-day indicator and spawns nothing.
    public static func shouldRefreshOnShow(
        dirty: Bool,
        lastRead: Date?,
        now: Date,
        configured: Bool
    ) -> Bool {
        if dirty {
            return true
        }
        guard let lastRead else {
            return true
        }
        return now.timeIntervalSince(lastRead) >= showStaleAfter(configured: configured)
    }

    /// Delay until the visible `next_check_at` timer fires. Nil when bob
    /// reports no `next_check_at`: nothing is scheduled. Clamped to at
    /// least 10 s from now so a stale or imminent timestamp never
    /// busy-loops while the panel stays visible.
    public static func visibleCheckDelay(nextCheckAt: Date?, now: Date) -> TimeInterval? {
        guard let nextCheckAt else {
            return nil
        }
        return max(10, nextCheckAt.timeIntervalSince(now))
    }
}
