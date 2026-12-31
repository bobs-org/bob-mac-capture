import AppKit
import CaptureCore
import Combine
import Foundation

/// Keeps `bob agents capacity` current for the menu bar, the status menu, and the
/// capture panel's title. It asks on its own process lane, holds the last answer, and by itself turns each
/// machine to its stale form when Bob's deadline for it passes.
@MainActor
final class MachineCapacityStore: ObservableObject {
    enum RefreshReason: Equatable {
        case launch
        case show
        case menuOpen
        case wake
        case unlock
        case settingOn
        case recheck
        case poll
        case followUp
    }

    static let pollInterval: TimeInterval = 60

    /// Bob's machines in order. Empty with no machines, an older bob, or no
    /// answer yet.
    @Published private(set) var rows: [MachineCapacityRow] = []
    /// The total of `rows` at the same moment, for the capture panel's title. Nil
    /// without an answer, and when Bob lists no machines.
    @Published private(set) var fleetLoad: MachineFleetLoad?
    /// One Settings line about the last check.
    @Published private(set) var diagnostic = MachineCapacityCheck.never.line()

    /// Replacing the client drops an answer still on its way from the old one.
    /// The last answer stays until the new client answers or it expires.
    var processClient: BobProcessClient? {
        didSet {
            guard processClient !== oldValue else {
                return
            }
            state.invalidateInFlight()
            wantsFreshAnswer = false
        }
    }

    /// Off stops the timer and the checks after a wake or an unlock. The menu rows and
    /// the panel's total stay, and opening the menu or the panel refreshes them.
    var showsInMenuBar: Bool {
        didSet {
            guard showsInMenuBar != oldValue else {
                return
            }
            updatePolling()
            if showsInMenuBar, isStarted {
                refresh(reason: .settingOn)
            }
        }
    }

    private var state = CaptureAgendaRefreshState()
    private var report: MachineCapacityReport?
    private var check = MachineCapacityCheck.never
    private var isStarted = false
    /// The running request ignores Bob's 20-second cache.
    private var isFetchingFresh = false
    private var wantsFreshAnswer = false
    private var lastPresence: SnoozeWakePresence?
    private var pollTask: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?
    private let presence: SnoozeWakePresenceSource
    private let pollInterval: TimeInterval
    private let now: () -> Date

    init(
        processClient: BobProcessClient? = nil,
        showsInMenuBar: Bool = true,
        pollInterval: TimeInterval = MachineCapacityStore.pollInterval,
        presence: SnoozeWakePresenceSource? = nil,
        now: @escaping () -> Date = { Date() }
    ) {
        self.processClient = processClient
        self.showsInMenuBar = showsInMenuBar
        self.pollInterval = pollInterval
        self.presence = presence ?? SnoozeWakePresenceSource()
        self.now = now
    }

    deinit {
        pollTask?.cancel()
        expiryTask?.cancel()
    }

    var isPolling: Bool {
        pollTask != nil
    }

    /// Asks once, then keeps asking while somebody can see the menu bar.
    func start() {
        guard !isStarted else {
            return
        }
        isStarted = true
        presence.onChange = { [weak self] in
            self?.presenceDidChange()
        }
        presence.start()
        lastPresence = presence.currentPresence()
        updatePolling()
        refresh(reason: .launch)
    }

    func stop() {
        isStarted = false
        presence.stop()
        updatePolling()
        expiryTask?.cancel()
    }

    func refresh(reason: RefreshReason) {
        // A clock change or a long sleep may have passed a deadline.
        publishRows()
        switch reason {
        case .poll where check == .unsupported:
            // A bob without the command gets another chance at the other moments.
            return
        case .wake where !showsInMenuBar, .unlock where !showsInMenuBar:
            return
        default:
            break
        }
        guard let client = processClient else {
            return
        }
        if state.isRefreshing, reason != .menuOpen || isFetchingFresh {
            // The answer on its way is as new as this one would be.
            return
        }
        if reason == .menuOpen {
            wantsFreshAnswer = true
        }
        guard let generation = state.begin() else {
            return
        }
        let fresh = wantsFreshAnswer
        wantsFreshAnswer = false
        isFetchingFresh = fresh
        Task { [weak self] in
            let outcome: Result<MachineCapacityReport, Error>
            do {
                outcome = .success(try await client.machineCapacity(refresh: fresh))
            } catch {
                outcome = .failure(error)
            }
            guard let self else {
                return
            }
            switch self.state.end(generation: generation) {
            case .discarded:
                return
            case .done:
                self.finish(outcome)
            case .followUp:
                self.finish(outcome)
                self.refresh(reason: .followUp)
            }
        }
    }

    private func finish(_ outcome: Result<MachineCapacityReport, Error>) {
        switch outcome {
        case .success(let report):
            self.report = report
            check = .answered(at: now(), machines: report.machines.count)
        case .failure(let error):
            check = MachineCapacityCheck(error)
            if check == .unsupported {
                report = nil
            }
        }
        let line = check.line()
        if diagnostic != line {
            diagnostic = line
        }
        publishRows()
    }

    /// Draws every machine as of now and waits for the next deadline.
    private func publishRows() {
        let date = now()
        let rows = report?.rows(at: date) ?? []
        if self.rows != rows {
            self.rows = rows
        }
        let load = MachineFleetLoad(rows: rows, skipped: report?.skipped ?? 0)
        if fleetLoad != load {
            fleetLoad = load
        }
        expiryTask?.cancel()
        expiryTask = nil
        guard let expiry = report?.nextExpiry(after: date) else {
            return
        }
        // Never zero, so a timer that fires a hair early cannot spin.
        let wait = max(0.05, expiry.timeIntervalSince(date))
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else {
                return
            }
            self?.publishRows()
        }
    }

    private func presenceDidChange() {
        guard isStarted else {
            return
        }
        let current = presence.currentPresence()
        let previous = lastPresence ?? current
        lastPresence = current
        updatePolling()
        if (previous.displaysAsleep && !current.displaysAsleep)
            || (previous.sessionInactive && !current.sessionInactive)
        {
            refresh(reason: .wake)
        } else if previous.screenLocked, !current.screenLocked {
            refresh(reason: .unlock)
        } else {
            publishRows()
        }
    }

    private func updatePolling() {
        let isVisible =
            lastPresence.map { !$0.displaysAsleep && !$0.sessionInactive } ?? true
        guard isStarted, showsInMenuBar, isVisible else {
            pollTask?.cancel()
            pollTask = nil
            return
        }
        guard pollTask == nil else {
            return
        }
        pollTask = Task { [weak self, pollInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(
                    for: .seconds(pollInterval), tolerance: .seconds(pollInterval / 10))
                guard !Task.isCancelled, let self else {
                    return
                }
                self.refresh(reason: .poll)
            }
        }
    }
}
