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
        }
    }

    private var state = CaptureAgendaRefreshState()
    private var lastGoodSnapshot: KeepStatusSnapshot?
    private var lastReadAt: Date?
    private var isPanelVisible = false
    private var dirty = true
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
        case .visibleTimer, .followUp:
            guard state.capability != .unsupported else {
                return
            }
            refreshBob = true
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
            return
        }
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
        return lastGoodSnapshot.localDay == today()
    }

    private func publish(_ fetched: KeepStatusSnapshot) {
        if fetched.configured, fetched.indicator == nil {
            state.capability = .unsupported
            snapshot = nil
            status = .unsupported
            return
        }
        state.capability = .supported
        lastGoodSnapshot = fetched
        guard fetched.configured else {
            snapshot = nil
            status = .unconfigured
            return
        }
        guard let indicator = fetched.indicator else {
            state.capability = .unsupported
            snapshot = nil
            status = .unsupported
            return
        }
        guard indicator.show else {
            snapshot = fetched.localDay == today() ? fetched : nil
            status = makeStatus(for: fetched)
            return
        }
        guard fetched.localDay == today() else {
            snapshot = nil
            status = makeStatus(for: fetched)
            return
        }
        snapshot = fetched
        status = makeStatus(for: fetched)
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
        guard fetched.localDay == today() else {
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
        switch fetch {
        case .unchanged:
            lastReadAt = now()
            lastRefreshedAt = lastReadAt
            if let lastGoodSnapshot, hasCurrentSnapshot {
                status = makeStatus(for: lastGoodSnapshot)
            }
        case .changed(let fetched, let bytes):
            state.lastBytes = bytes
            lastReadAt = now()
            lastRefreshedAt = lastReadAt
            presentationAnimationAllowed = reason == .show || reason == .recheck
            publish(fetched)
        }
        dirty = completion == .followUp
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
            snapshot = lastGoodSnapshot
            status = .stale(message)
        } else {
            snapshot = nil
            status = .failed(message)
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
