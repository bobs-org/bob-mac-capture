import AppKit
import CaptureCore
import Combine
import Foundation

/// Keeps `bob conflicts` current for the menu-bar badge, the status menu, and the
/// idle band. It asks on its own process lane, so it never delays a capture, and
/// it runs nothing else: a hidden panel starts no walk scan because of it.
@MainActor
final class ConflictStatusStore: ObservableObject {
    enum RefreshReason: Equatable {
        case launch
        case show
        case watcher
        case wake
        case recheck
        case poll
        case retry
        case followUp
    }

    /// What needs Bryan, or nil while sync is healthy and nothing is open.
    @Published private(set) var alarm: ConflictAlarm?
    /// One Settings line about the last check.
    @Published private(set) var diagnostic = ConflictStatus().diagnosticLine()

    /// Replacing the client drops an answer still on its way from the old one.
    /// The last list stays until the new client answers.
    var processClient: BobProcessClient? {
        didSet {
            guard processClient !== oldValue else {
                return
            }
            state.invalidateInFlight()
        }
    }

    /// Another vault has other conflicts, so its first list starts from nothing.
    var vaultRootPath: String {
        didSet {
            guard vaultRootPath != oldValue else {
                return
            }
            state.invalidateInFlight()
            status = ConflictStatus()
            publish()
        }
    }

    private var state = CaptureAgendaRefreshState()
    private var status = ConflictStatus()
    private var pollTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private let pollInterval: TimeInterval
    private let retryInterval: TimeInterval?
    private let now: () -> Date
    private let workspaceCenter: NotificationCenter

    /// `retryInterval` replaces the wait before a retry, for tests.
    init(
        processClient: BobProcessClient? = nil,
        vaultRootPath: String = "",
        pollInterval: TimeInterval = ConflictStatus.pollInterval,
        retryInterval: TimeInterval? = nil,
        now: @escaping () -> Date = { Date() },
        workspaceCenter: NotificationCenter? = nil
    ) {
        self.processClient = processClient
        self.vaultRootPath = vaultRootPath
        self.pollInterval = pollInterval
        self.retryInterval = retryInterval
        self.now = now
        self.workspaceCenter = workspaceCenter ?? NSWorkspace.shared.notificationCenter
    }

    deinit {
        pollTask?.cancel()
        retryTask?.cancel()
        for observer in observers {
            workspaceCenter.removeObserver(observer)
        }
    }

    /// Asks once, then keeps asking while the app runs.
    func start() {
        guard pollTask == nil else {
            return
        }
        for name in [
            NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            observers.append(
                workspaceCenter.addObserver(forName: name, object: nil, queue: .main) {
                    [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.refresh(reason: .wake)
                    }
                })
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
        refresh(reason: .launch)
    }

    func stop() {
        pollTask?.cancel()
        retryTask?.cancel()
    }

    /// Asks again when the conflict journal or a note with a listed conflict changed.
    func vaultDidChange(_ batch: VaultChangeBatch) {
        if ConflictRefreshFilter.isRelevant(
            batch, vaultRoot: vaultRootPath, affectedPaths: status.affectedPaths)
        {
            refresh(reason: .watcher)
        }
    }

    func refresh(reason: RefreshReason) {
        guard let client = processClient else {
            // The glyph already says that bob is missing. An alarm that was lit
            // stays lit, marked as old.
            if alarm != nil {
                finish(.failure(.init(kind: .definite, message: "Bob is not resolved.")))
            }
            return
        }
        switch reason {
        case .poll, .watcher, .retry:
            // A bob without the command gets another chance when the panel
            // shows, after a wake, and on Recheck Bob.
            if status.isUnsupported {
                return
            }
        case .launch, .show, .wake, .recheck, .followUp:
            break
        }
        if reason == .poll, state.isRefreshing {
            return
        }
        guard let generation = state.begin() else {
            return
        }
        retryTask?.cancel()
        Task { [weak self] in
            let outcome: Result<ConflictReport, ConflictFailure>
            do {
                outcome = .success(try await client.conflicts())
            } catch {
                outcome = .failure(ConflictFailure(error))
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

    private func finish(_ outcome: Result<ConflictReport, ConflictFailure>) {
        switch outcome {
        case .success(let report):
            status.succeed(report, at: now())
        case .failure(let failure):
            status.fail(failure)
        }
        publish()
        scheduleRetry()
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        guard processClient != nil, let delay = status.retryDelay else {
            return
        }
        retryTask = Task { [weak self, retryInterval] in
            try? await Task.sleep(for: .seconds(retryInterval ?? delay))
            guard !Task.isCancelled else {
                return
            }
            self?.refresh(reason: .retry)
        }
    }

    /// Publishes only what would be drawn differently, so a check that finds the
    /// same thing redraws nothing.
    private func publish() {
        let alarm = status.alarm()
        if self.alarm != alarm {
            self.alarm = alarm
        }
        let line = status.diagnosticLine()
        if diagnostic != line {
            diagnostic = line
        }
    }
}
