import AppKit
import CaptureCore
import Combine
import Foundation

/// Why the independent Google Keep status lane was read.
public enum KeepStatusRefreshReason: Equatable, Sendable {
    case launch
    case show
    case recheck
    case visibleTimer
    case followUp
    case wake
    case unlock
    case dayChanged
    case clockChanged
}

/// Health of the most recent Keep status read. A failed refresh can be
/// stale while the last same-day indicator remains visible.
public enum KeepStatusStoreStatus: Equatable, Sendable {
    case idle
    case loading
    case ready
    case hidden(String)
    case unconfigured
    case stale(String)
    case failed(String)
    case unsupported
}

/// In-memory, date-guarded `bob gkeep status` report. It uses its own
/// non-cancelling process lane and never delays agenda or capture work.
@MainActor
public final class KeepStatusStore: ObservableObject {
    @Published public private(set) var snapshot: KeepStatusSnapshot?
    @Published public private(set) var status: KeepStatusStoreStatus = .idle
    @Published public private(set) var lastRefreshedAt: Date?
    private(set) var presentationAnimationAllowed = false

    /// The client this lane reads from. Replacing it retires in-flight
    /// results; `reset()` then clears the capability verdict and cache.
    public var processClient: BobProcessClient? {
        didSet {
            guard processClient !== oldValue else {
                return
            }
            state.invalidateInFlight()
            pendingFollowUpWantsRefresh = false
        }
    }

    private var state = CaptureAgendaRefreshState()
    private var lastGoodSnapshot: KeepStatusSnapshot?
    private var lastReadAt: Date?
    private var isPanelVisible = false
    private var dirty = true
    private var pendingFollowUpWantsRefresh = false
    private var visibleCheckTask: Task<Void, Never>?
    private let today: @Sendable () -> String
    private let now: @Sendable () -> Date
    private let workspaceCenter: NotificationCenter
    private let defaultCenter: NotificationCenter
    private var observers: [NSObjectProtocol] = []

    public init(
        processClient: BobProcessClient? = nil,
        today: @Sendable @escaping () -> String = CaptureAgendaStore.localToday,
        now: @Sendable @escaping () -> Date = { Date() },
        workspaceCenter: NotificationCenter? = nil,
        defaultCenter: NotificationCenter = .default
    ) {
        self.processClient = processClient
        self.today = today
        self.now = now
        self.workspaceCenter = workspaceCenter ?? NSWorkspace.shared.notificationCenter
        self.defaultCenter = defaultCenter
        state.today = today
        startObservers()
    }

    deinit {
        visibleCheckTask?.cancel()
        for observer in observers {
            workspaceCenter.removeObserver(observer)
            defaultCenter.removeObserver(observer)
        }
    }

    /// The panel reports visibility through CapturePanelModel. A show
    /// refreshes only when dirty, unread, or past the 10-second threshold
    /// (10 minutes while unconfigured). Hiding cancels the visible timer.
    public func panelVisibilityDidChange(_ visible: Bool) {
        guard visible != isPanelVisible else {
            return
        }
        isPanelVisible = visible
        if visible {
            refresh(reason: .show)
        } else {
            cancelVisibleCheck()
        }
    }

    /// Reads the cache on launch and Recheck Bob. A panel show or the
    /// visible Bob timer may request `-r`; lifecycle notifications only
    /// mark the cache dirty and never start network work.
    public func refresh(reason: KeepStatusRefreshReason) {
        presentationAnimationAllowed = false
        switch reason {
        case .wake, .unlock, .clockChanged:
            dirty = true
            cancelVisibleCheck()
            return
        case .dayChanged:
            dirty = true
            snapshot = nil
            status = .hidden("unknown")
            cancelVisibleCheck()
            return
        case .launch, .recheck, .show, .visibleTimer, .followUp:
            break
        }

        guard let client = processClient else {
            return
        }

        let refreshBob: Bool
        switch reason {
        case .show:
            guard state.capability != .unsupported else {
                return
            }
            guard KeepStatusRefreshPolicy.shouldRefreshOnShow(
                dirty: dirty,
                lastRead: lastReadAt,
                now: now(),
                configured: lastGoodSnapshot?.configured ?? false
            ) else {
                scheduleVisibleCheck()
                return
            }
            refreshBob = true
        case .visibleTimer:
            guard state.capability != .unsupported else {
                return
            }
            // A visible timer only fires while visible (scheduled only
            // then), so it is a network refresh.
            guard isPanelVisible else {
                return
            }
            refreshBob = true
        case .followUp:
            guard state.capability != .unsupported else {
                pendingFollowUpWantsRefresh = false
                return
            }
            // Coalesced intent from triggers that arrived mid-flight:
            // a queued visible refresh wants `-r`, a queued
            // launch/recheck stays cache-only.
            refreshBob = pendingFollowUpWantsRefresh
            // Presence gate: never start queued network work while
            // hidden; keep dirty for the next show. An already-started
            // request finishes without cancellation.
            if refreshBob, !isPanelVisible {
                dirty = true
                pendingFollowUpWantsRefresh = false
                return
            }
        case .launch, .recheck:
            guard reason == .recheck || state.capability != .unsupported else {
                return
            }
            refreshBob = false
        case .wake, .unlock, .dayChanged, .clockChanged:
            return
        }

        cancelVisibleCheck()
        guard let generation = state.begin() else {
            // One flight with at most one pending: remember whether the
            // queued trigger wants network (`-r`) or stays cache-only.
            // A refresh intent wins over cache-only and survives until
            // the follow-up starts; cache-only never downgrades it.
            switch reason {
            case .show, .visibleTimer, .followUp:
                pendingFollowUpWantsRefresh = true
            case .launch, .recheck:
                break
            case .wake, .unlock, .dayChanged, .clockChanged:
                break
            }
            return
        }
        // Consume the trigger and any coalesced intent: lifecycle
        // dirtying that arrives during the flight sets `dirty` again
        // and is preserved by the finish path.
        if reason == .followUp {
            pendingFollowUpWantsRefresh = false
        }
        dirty = false
        if !hasCurrentSnapshot {
            status = .loading
        }
        let previous = state.lastBytes
        Task { [weak self] in
            do {
                let fetch = try await client.keepStatus(refresh: refreshBob, previous: previous)
                await MainActor.run {
                    self?.finish(fetch, generation: generation, reason: reason)
                }
            } catch let error as BobClientError {
                await MainActor.run {
                    self?.finish(error, generation: generation, reason: reason)
                }
            } catch {
                await MainActor.run {
                    self?.finishFailure(String(describing: error), generation: generation)
                }
            }
        }
    }

    /// Clears the cached report and capability verdict before Recheck Bob.
    /// The immediate read is cache-only; network checks remain presence-gated.
    public func reset() {
        cancelVisibleCheck()
        state.reset()
        pendingFollowUpWantsRefresh = false
        snapshot = nil
        lastGoodSnapshot = nil
        lastReadAt = nil
        lastRefreshedAt = nil
        dirty = true
        status = .idle
        refresh(reason: .recheck)
    }

    /// One-line Settings diagnostic for the latest status and Bob check.
    public func diagnosticLine() -> String {
        Self.diagnosticLine(
            status: status,
            snapshot: snapshot,
            lastRefreshedAt: lastRefreshedAt
        )
    }

    public static func diagnosticLine(
        status: KeepStatusStoreStatus,
        snapshot: KeepStatusSnapshot?,
        lastRefreshedAt: Date?
    ) -> String {
        switch status {
        case .unsupported:
            return "Upgrade bob for the Keep mark"
        case .unconfigured:
            return "Google Keep isn't set up on this host — run bob gkeep login"
        case .hidden(let reason):
            return "Keep mark hidden: \(reason)"
        case .stale(let message), .failed(let message):
            return "Keep mark couldn't refresh: \(message)"
        case .loading:
            return "Loading Keep mark…"
        case .idle:
            return "Keep mark hasn't refreshed yet"
        case .ready:
            guard let lastRefreshedAt else {
                return "Keep mark is ready"
            }
            let refreshed = clockFormatter.string(from: lastRefreshedAt)
            guard let checkedAt = snapshot?.checkedAt else {
                return "Keep mark refreshed \(refreshed)"
            }
            let checked = clockFormatter.string(from: checkedAt)
            return "Keep mark refreshed \(refreshed) · Keep checked \(checked)"
        }
    }

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    /// Test-visible timer state for asserting the visible-only lifecycle.
    var hasVisibleCheck: Bool {
        visibleCheckTask != nil
    }

    /// Consumed by the panel model for the next snapshot publication only.
    func consumePresentationAnimationPermission() -> Bool {
        defer { presentationAnimationAllowed = false }
        return presentationAnimationAllowed
    }

    private var hasCurrentSnapshot: Bool {
        guard let lastGoodSnapshot else {
            return false
        }
        return lastGoodSnapshot.readDay == today()
    }

    /// Assign snapshot and status only when they differ, so
    /// byte-identical renewals do not rebuild the agenda through
    /// `$snapshot.combineLatest($status)`.
    private func setSnapshotAndStatus(
        _ newSnapshot: KeepStatusSnapshot?, _ newStatus: KeepStatusStoreStatus
    ) {
        if snapshot != newSnapshot {
            snapshot = newSnapshot
        }
        if status != newStatus {
            status = newStatus
        }
    }

    private func publish(_ fetched: KeepStatusSnapshot) {
        if fetched.configured, fetched.indicator == nil {
            state.capability = .unsupported
            setSnapshotAndStatus(nil, .unsupported)
            return
        }
        state.capability = .supported
        lastGoodSnapshot = fetched
        guard fetched.configured else {
            setSnapshotAndStatus(nil, .unconfigured)
            return
        }
        guard let indicator = fetched.indicator else {
            state.capability = .unsupported
            setSnapshotAndStatus(nil, .unsupported)
            return
        }
        guard indicator.show else {
            let visible = fetched.readDay == today() ? fetched : nil
            setSnapshotAndStatus(visible, makeStatus(for: fetched))
            return
        }
        // Bob's `indicator.show` is the visibility rule; `checked_at`
        // age never hides a validated same-day read, so auth with old
        // or absent observation still paints sign-in and fresh/stale
        // counts observed yesterday paint when read today.
        guard fetched.readDay == today() else {
            setSnapshotAndStatus(nil, makeStatus(for: fetched))
            return
        }
        setSnapshotAndStatus(fetched, makeStatus(for: fetched))
    }

    private func makeStatus(for fetched: KeepStatusSnapshot) -> KeepStatusStoreStatus {
        guard fetched.configured else {
            return .unconfigured
        }
        guard let indicator = fetched.indicator else {
            return .unsupported
        }
        guard indicator.show else {
            return .hidden(indicator.reason)
        }
        guard fetched.readDay == today() else {
            return .hidden("unknown")
        }
        return .ready
    }

    private func finish(
        _ fetch: KeepStatusFetch,
        generation: UInt64,
        reason: KeepStatusRefreshReason
    ) {
        let completion = state.end(generation: generation)
        guard completion != .discarded else {
            return
        }
        // A request that starts before midnight and completes after it
        // stamps the completion day, so the new day's read validates
        // even when the observation is yesterday's.
        let readDay = today()
        switch fetch {
        case .unchanged:
            lastReadAt = now()
            lastRefreshedAt = lastReadAt
            if let lastGoodSnapshot {
                // Renew read-day validity even for byte-identical
                // stdout; publish only if the visual output differs so
                // background renewals do not rebuild the agenda. A
                // successful unchanged read still clears a prior error,
                // restores a legitimately hidden/current-day mark, and
                // rearms the visible timer, without animation.
                let renewed = lastGoodSnapshot.withReadDay(readDay)
                publish(renewed)
            } else {
                // No validated report yet: still rearm the timer.
            }
        case .changed(let fetched, let bytes):
            state.lastBytes = bytes
            lastReadAt = now()
            lastRefreshedAt = lastReadAt
            // User-initiated shows and Recheck animate; background
            // timer and follow-up renewals never animate.
            if reason == .show || reason == .recheck {
                presentationAnimationAllowed = true
            }
            publish(fetched.withReadDay(readDay))
        }
        // Preserve lifecycle dirtying that arrived during the flight;
        // a queued follow-up keeps dirty until it runs.
        if completion == .followUp {
            dirty = true
        }
        if completion == .followUp {
            refresh(reason: .followUp)
        } else {
            scheduleVisibleCheck()
        }
    }

    private func finish(
        _ error: BobClientError,
        generation: UInt64,
        reason: KeepStatusRefreshReason
    ) {
        guard state.isCurrentGeneration(generation) else {
            return
        }
        if case .unsupportedCommand("gkeep status") = error {
            let completion = state.end(generation: generation)
            guard completion != .discarded else {
                return
            }
            state.capability = .unsupported
            snapshot = nil
            status = .unsupported
            dirty = true
            cancelVisibleCheck()
            return
        }
        finishFailure(String(describing: error), generation: generation)
    }

    private func finishFailure(_ message: String, generation: UInt64) {
        let completion = state.end(generation: generation)
        guard completion != .discarded else {
            return
        }
        dirty = true
        if hasCurrentSnapshot, let lastGoodSnapshot {
            // A failed refresh never revives yesterday's cache: only a
            // same-read-day report holds while stale.
            setSnapshotAndStatus(lastGoodSnapshot, .stale(message))
        } else {
            setSnapshotAndStatus(nil, .failed(message))
        }
        if completion == .followUp {
            refresh(reason: .followUp)
        } else {
            scheduleVisibleCheck()
        }
    }

    private func scheduleVisibleCheck() {
        cancelVisibleCheck()
        guard isPanelVisible,
            state.capability != .unsupported,
            let nextCheckAt = lastGoodSnapshot?.nextCheckAt,
            let delay = KeepStatusRefreshPolicy.visibleCheckDelay(
                nextCheckAt: nextCheckAt,
                now: now()
            )
        else {
            return
        }
        visibleCheckTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            } catch {
                return
            }
            guard let self, self.isPanelVisible else {
                return
            }
            self.visibleCheckTask = nil
            self.refresh(reason: .visibleTimer)
        }
    }

    private func cancelVisibleCheck() {
        visibleCheckTask?.cancel()
        visibleCheckTask = nil
    }

    private func startObservers() {
        observers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refresh(reason: .wake)
                }
            }
        )
        observers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.sessionDidBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refresh(reason: .unlock)
                }
            }
        )
        observers.append(
            defaultCenter.addObserver(
                forName: .NSCalendarDayChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refresh(reason: .dayChanged)
                }
            }
        )
        observers.append(
            defaultCenter.addObserver(
                forName: .NSSystemClockDidChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refresh(reason: .clockChanged)
                }
            }
        )
    }
}
