import AppKit
import CaptureCore
import CoreGraphics
import Foundation

/// macOS presence adapter sampling the four away signals. Ordinary app
/// deactivation is not away and is deliberately absent here. Lock, sleep,
/// session, and clock events arrive through injected centers; idle time
/// is sampled live on every read, and a 2-second poll runs only while
/// work is held.
///
/// Launch samples the initial lock, session, and display-sleep state
/// instead of assuming present, so a wake that arrives while locked or
/// with an inactive session holds from the first evaluation.
@MainActor
final class SnoozeWakePresenceSource {
    static let idlePollInterval: TimeInterval = 2

    /// Fired on every presence-relevant signal: lock/unlock, display
    /// sleep/wake, session resign/active, day/clock change, and each
    /// idle-poll tick while held.
    var onChange: () -> Void = {}
    /// Lifecycle and clock signals clear a bounded retry delay before
    /// `onChange` asks the coordinator to reevaluate.
    var onLifecycleChange: () -> Void = {}

    private let workspaceCenter: NotificationCenter
    private let defaultCenter: NotificationCenter
    private let distributedCenter: DistributedNotificationCenter
    private let idleSampler: () -> TimeInterval
    private let initialStateSampler: () -> (screenLocked: Bool, sessionInactive: Bool, displaysAsleep: Bool)
    private var observers: [NSObjectProtocol] = []
    private var idleTimer: Timer?
    private var idlePolling = false

    private var screenLocked = false
    private var displaysAsleep = false
    private var sessionInactive = false

    init(
        workspaceCenter: NotificationCenter? = nil,
        defaultCenter: NotificationCenter = .default,
        distributedCenter: DistributedNotificationCenter? = nil,
        idleSampler: (() -> TimeInterval)? = nil,
        initialStateSampler: (() -> (screenLocked: Bool, sessionInactive: Bool, displaysAsleep: Bool))? = nil
    ) {
        self.workspaceCenter = workspaceCenter ?? NSWorkspace.shared.notificationCenter
        self.defaultCenter = defaultCenter
        self.distributedCenter = distributedCenter ?? DistributedNotificationCenter.default()
        self.idleSampler = idleSampler ?? { Self.liveIdleSeconds() }
        self.initialStateSampler = initialStateSampler ?? Self.liveInitialState
    }

    /// `kCGAnyInputEventType` (`~0`), which Swift does not import as a
    /// case. Asking for `.null` instead measures time since the last null
    /// event, which never resets on input and reads as idle all day.
    static let anyInputEventType = CGEventType(rawValue: ~0)!

    /// Live idle sample: seconds since the last input event of any kind in
    /// the combined session state.
    static func liveIdleSeconds(
        query: (CGEventSourceStateID, CGEventType) -> CFTimeInterval =
            CGEventSource.secondsSinceLastEventType(_:eventType:)
    ) -> TimeInterval {
        query(.combinedSessionState, anyInputEventType)
    }

    /// Live launch sample: lock and on-console session state from
    /// `CGSessionCopyCurrentDictionary`, plus display-sleep state.
    /// Unknown or unreadable state reports present (false) so a missing
    /// API never holds every wake.
    static func liveInitialState() -> (screenLocked: Bool, sessionInactive: Bool, displaysAsleep: Bool) {
        let dict = CGSessionCopyCurrentDictionary() as? [String: Any]
        let asleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        return initialState(fromSession: dict, displaysAsleep: asleep)
    }

    /// Pure dictionary interpretation for `liveInitialState`, so tests can
    /// drive the real on-console key without the session API.
    static func initialState(
        fromSession dict: [String: Any]?, displaysAsleep asleep: Bool
    ) -> (screenLocked: Bool, sessionInactive: Bool, displaysAsleep: Bool) {
        var locked = false
        var inactive = false
        if let dict {
            // Screen lock: try the known keys across macOS releases.
            for key in [
                "CGSSessionScreenIsLocked", "kCGSSessionScreenIsLocked",
                "ScreenIsLocked", "CGSessionScreenIsLocked",
            ] {
                if let value = dict[key] as? Bool, value {
                    locked = true
                    break
                }
                if let number = dict[key] as? NSNumber, number.boolValue {
                    locked = true
                    break
                }
            }
            // On-console session: false means the session is inactive. The
            // real key is the CoreGraphics constant's value
            // ("kCGSSessionOnConsoleKey"); older spellings stay as fallbacks.
            let onConsoleKeys = [
                kCGSessionOnConsoleKey as String,
                "kCGSSessionOnConsoleKey",
                "kCGSessionOnConsoleKey",
                "CGSessionOnConsole",
                "onConsole",
            ]
            for key in onConsoleKeys {
                if let value = dict[key] as? Bool {
                    inactive = !value
                    break
                }
                if let number = dict[key] as? NSNumber {
                    inactive = !number.boolValue
                    break
                }
            }
        }
        return (screenLocked: locked, sessionInactive: inactive, displaysAsleep: asleep)
    }

    func start() {
        let initial = initialStateSampler()
        screenLocked = initial.screenLocked
        sessionInactive = initial.sessionInactive
        displaysAsleep = initial.displaysAsleep
        stopObservers()
        let workspace = workspaceCenter
        let center = defaultCenter
        let distributed = distributedCenter

        func observe(
            _ notificationCenter: NotificationCenter, _ name: Notification.Name,
            _ update: @escaping () -> Void
        ) {
            observers.append(
                notificationCenter.addObserver(
                    forName: name, object: nil, queue: .main
                ) { [weak self] _ in
                    update()
                    self?.onLifecycleChange()
                    self?.onChange()
                })
        }

        observe(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] in
            self?.displaysAsleep = true
        }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { [weak self] in
            self?.displaysAsleep = false
        }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { [weak self] in
            self?.sessionInactive = true
        }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in
            self?.sessionInactive = false
        }
        observe(center, .NSCalendarDayChanged) {}
        observe(center, .NSSystemClockDidChange) {}

        observers.append(
            distributed.addObserver(
                forName: .screenIsLocked, object: nil, queue: .main
            ) { [weak self] _ in
                self?.screenLocked = true
                self?.onLifecycleChange()
                self?.onChange()
            })
        observers.append(
            distributed.addObserver(
                forName: .screenIsUnlocked, object: nil, queue: .main
            ) { [weak self] _ in
                self?.screenLocked = false
                self?.onLifecycleChange()
                self?.onChange()
            })
    }

    func stop() {
        stopObservers()
        setIdlePollingActive(false)
        screenLocked = false
        displaysAsleep = false
        sessionInactive = false
    }

    /// Starts or stops the 2-second idle poll. The coordinator enables
    /// it only while work is held and disables it when the queue
    /// empties; every tick re-samples idle and fires `onChange`.
    func setIdlePollingActive(_ active: Bool) {
        if active == idlePolling {
            return
        }
        idlePolling = active
        idleTimer?.invalidate()
        idleTimer = nil
        if active {
            let timer = Timer.scheduledTimer(
                withTimeInterval: Self.idlePollInterval, repeats: true
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.onChange()
                }
            }
            idleTimer = timer
        }
    }

    var isIdlePolling: Bool {
        idlePolling
    }

    /// The current presence: stored lock/sleep/session flags plus a
    /// live idle sample.
    func currentPresence() -> SnoozeWakePresence {
        SnoozeWakePresence(
            screenLocked: screenLocked,
            displaysAsleep: displaysAsleep,
            sessionInactive: sessionInactive,
            idleSeconds: max(0, idleSampler())
        )
    }

    /// Test seam: drive one signal without posting a notification.
    func simulateSignalForTests(_ update: (SnoozeWakePresenceSource) -> Void) {
        update(self)
    }

    func setScreenLockedForTests(_ locked: Bool) {
        screenLocked = locked
    }

    func setDisplaysAsleepForTests(_ asleep: Bool) {
        displaysAsleep = asleep
    }

    func setSessionInactiveForTests(_ inactive: Bool) {
        sessionInactive = inactive
    }

    private func stopObservers() {
        for observer in observers {
            workspaceCenter.removeObserver(observer)
            defaultCenter.removeObserver(observer)
            distributedCenter.removeObserver(observer)
        }
        observers = []
    }
}

extension Notification.Name {
    fileprivate static let screenIsLocked = Notification.Name("com.apple.screenIsLocked")
    fileprivate static let screenIsUnlocked = Notification.Name("com.apple.screenIsUnlocked")
}
