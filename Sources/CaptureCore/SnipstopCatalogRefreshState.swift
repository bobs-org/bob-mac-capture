import Foundation

/// Pure single-flight refresh orchestration for the snipstop catalog: one
/// refresh in flight at a time, a trigger during a refresh schedules exactly
/// one follow-up, a generation counter discards results that started before
/// a reset, revision deduplication skips republishing unchanged catalogs,
/// and the last-good snapshot survives syntax/export/validation errors.
public struct SnipstopCatalogRefreshState: Sendable {
    /// How a finished refresh resolves against the current generation.
    public enum Completion: Equatable, Sendable {
        /// The result is current; `publish` is false when the revision
        /// matches the last published one or the refresh failed while a
        /// last-good snapshot remains.
        case done(publish: Bool)
        /// The result is current and a trigger arrived mid-flight, so the
        /// store must refresh once more.
        case followUp
        /// The result started before a reset; the store must drop it.
        case discarded
    }

    public private(set) var generation: UInt64 = 0
    public private(set) var isRefreshing = false
    public private(set) var followUpQueued = false
    public private(set) var dirty = false
    public private(set) var lastRevision: String?
    public private(set) var lastGood: SnipstopCatalogSnapshot?

    public init() {}

    public init(lastGood: SnipstopCatalogSnapshot?, lastRevision: String? = nil) {
        self.lastGood = lastGood
        self.lastRevision = lastRevision
    }

    /// The first generation sure to read the catalog as it is now, or later. A refresh
    /// already in flight may have read it before, so whoever just changed the catalog waits
    /// for this one instead.
    public var nextGeneration: UInt64 { generation &+ 1 }

    /// Starts a refresh. Returns the generation the completion must
    /// present to `complete`, or nil when a refresh is already in flight
    /// (exactly one follow-up is then queued). Queued triggers never bump
    /// the generation: only a started refresh owns one, so the in-flight
    /// result still completes instead of discarding itself as stale.
    public mutating func begin() -> UInt64? {
        if isRefreshing {
            followUpQueued = true
            return nil
        }
        generation &+= 1
        isRefreshing = true
        followUpQueued = false
        dirty = false
        return generation
    }

    /// Records an external trigger (watcher event, Recheck, panel re-show).
    /// While a refresh is in flight this queues exactly one follow-up;
    /// while idle it only marks the store dirty so the next `begin` picks
    /// the trigger up.
    public mutating func markDirty() {
        dirty = true
        if isRefreshing {
            followUpQueued = true
        }
    }

    /// Finishes the refresh started by `begin`. A stale generation is
    /// discarded without touching the in-flight flags, so a reset
    /// followed by a new refresh is never cancelled by the old result.
    /// A successful snapshot updates the last-good snapshot; a nil
    /// snapshot (failure) retains it. An unchanged revision completes
    /// without republishing.
    public mutating func complete(
        generation: UInt64,
        revision: String?,
        snapshot: SnipstopCatalogSnapshot?
    ) -> Completion {
        guard generation == self.generation else {
            return .discarded
        }
        let followUp = followUpQueued
        isRefreshing = false
        followUpQueued = false
        dirty = false
        guard let snapshot, let revision else {
            return followUp ? .followUp : .done(publish: false)
        }
        let publish = lastRevision != revision
        lastGood = snapshot
        lastRevision = revision
        return followUp ? .followUp : .done(publish: publish)
    }

    /// True while the generation still owns the in-flight refresh.
    public func isCurrentGeneration(_ generation: UInt64) -> Bool {
        generation == self.generation
    }

    /// Drops in-flight results, queued follow-ups, and the revision verdict
    /// so the next refresh fetches fresh. The last-good snapshot is
    /// retained so the picker never flashes empty across a Recheck.
    public mutating func reset() {
        generation &+= 1
        isRefreshing = false
        followUpQueued = false
        dirty = false
        lastRevision = nil
    }

    /// Invalidates in-flight results without clearing the revision verdict
    /// or the last-good snapshot (the executable did not change).
    public mutating func invalidateInFlight() {
        generation &+= 1
        isRefreshing = false
        followUpQueued = false
        dirty = false
    }
}
