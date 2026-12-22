import Foundation

/// Timings and opacity for hold-Option Peek.
public enum CapturePeekDefaults {
    /// How long Option must be held alone. Option chords press their second key well inside this.
    public static let armDelay: TimeInterval = 0.3
    public static let peekAlpha = 0.12
    public static let fadeOutDuration: TimeInterval = 0.14
    public static let returnDuration: TimeInterval = 0.09
}

/// Decides when holding Option alone fades the capture panel so the page behind it can be read.
///
/// Peek is a quasimode: it lasts only while Option is held, and every other input ends it. The
/// policy never consumes a key. The caller supplies monotonic timestamps and runs the one-shot
/// timer that `Output.timer` asks for, so tests need no real clock.
public struct CapturePeekPolicy {
    public enum State: Equatable {
        /// Fully opaque and at rest.
        case readable
        /// Option is down alone and the delay for this generation is running.
        case armed(generation: UInt64)
        case peeking
        /// Fully opaque, and unable to arm until every modifier is released.
        case suppressed
    }

    public enum Input: Equatable {
        /// `others` is true while Command, Control, or Shift is held. Caps Lock and Function
        /// do not count.
        case modifiersChanged(option: Bool, others: Bool)
        case keyDown
        case pointerDown
        case armElapsed(generation: UInt64)
        case resignKey
        case hide
        /// The panel was shown or became key.
        case show(modifiersHeld: Bool)
        case submit
        case panelSwitch
        case markedTextBegan
        case setEnabled(Bool)
    }

    public struct Transition: Equatable {
        public let alpha: Double
        /// Zero means the change must be immediate and must cancel a fade in flight.
        public let duration: TimeInterval

        public init(alpha: Double, duration: TimeInterval) {
            self.alpha = alpha
            self.duration = duration
        }
    }

    public enum TimerRequest: Equatable {
        case arm(generation: UInt64, delay: TimeInterval)
        case cancel
    }

    /// Nil members mean there is nothing to change.
    public struct Output: Equatable {
        public var transition: Transition?
        public var timer: TimerRequest?

        public init(transition: Transition? = nil, timer: TimerRequest? = nil) {
            self.transition = transition
            self.timer = timer
        }
    }

    public private(set) var state: State = .readable
    public private(set) var isEnabled: Bool
    /// Makes both fades immediate. The arming delay stays.
    public var reduceMotion = false

    /// Whether any modifier was down at the last report. Arming needs a press from rest, so
    /// releasing Command out of Command-Option never arms.
    private var modifiersHeld = false
    private var generation: UInt64 = 0
    private var armDeadline: TimeInterval = 0
    private var targetAlpha = 1.0
    /// When the latest fade ends. Until then an immediate restore still has work to do.
    private var fadeEndsAt = -TimeInterval.infinity

    public init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
    }

    public mutating func handle(_ input: Input, at time: TimeInterval) -> Output {
        switch input {
        case .modifiersChanged(let option, let others):
            return modifiersChanged(option: option, others: others, at: time)
        case .armElapsed(let elapsed):
            return armElapsed(generation: elapsed, at: time)
        case .keyDown, .pointerDown, .markedTextBegan:
            // At rest there is no hold to suppress, except for marked text: it blocks the
            // Option press that is about to arrive.
            let suppresses = isArmedOrPeeking || input == .markedTextBegan
            return restore(to: suppresses ? .suppressed : state, at: time)
        case .resignKey, .hide, .submit, .panelSwitch:
            return restore(to: isArmedOrPeeking ? .readable : state, at: time)
        case .show(let held):
            modifiersHeld = held
            return restore(to: held ? .suppressed : .readable, at: time)
        case .setEnabled(let enabled):
            isEnabled = enabled
            guard !enabled else {
                return Output()
            }
            return restore(to: isArmedOrPeeking ? .readable : state, at: time)
        }
    }

    private var isArmedOrPeeking: Bool {
        switch state {
        case .armed, .peeking: true
        case .readable, .suppressed: false
        }
    }

    private mutating func modifiersChanged(
        option: Bool,
        others: Bool,
        at time: TimeInterval
    ) -> Output {
        let wasAtRest = !modifiersHeld
        modifiersHeld = option || others

        switch state {
        case .readable:
            guard isEnabled, wasAtRest, option, !others else {
                return Output()
            }
            generation &+= 1
            armDeadline = time + CapturePeekDefaults.armDelay
            state = .armed(generation: generation)
            return Output(
                timer: .arm(generation: generation, delay: CapturePeekDefaults.armDelay)
            )
        case .armed:
            guard !option || others else {
                return Output()
            }
            return restore(to: .readable, at: time)
        case .peeking:
            if others {
                return restore(to: .readable, at: time)
            }
            guard !option else {
                return Output()
            }
            return restore(
                to: .readable,
                duration: CapturePeekDefaults.returnDuration,
                at: time
            )
        case .suppressed:
            if !modifiersHeld {
                state = .readable
            }
            return Output()
        }
    }

    private mutating func armElapsed(generation elapsed: UInt64, at time: TimeInterval) -> Output {
        guard state == .armed(generation: elapsed) else {
            return Output()
        }
        guard time >= armDeadline else {
            return Output(timer: .arm(generation: elapsed, delay: armDeadline - time))
        }
        state = .peeking
        return Output(
            transition: fade(
                to: CapturePeekDefaults.peekAlpha,
                duration: CapturePeekDefaults.fadeOutDuration,
                at: time
            )
        )
    }

    /// Moves to an opaque state. Repeating it is harmless: a panel that is already opaque, with
    /// no fade in flight, gets no transition.
    private mutating func restore(
        to next: State,
        duration: TimeInterval = 0,
        at time: TimeInterval
    ) -> Output {
        var output = Output()
        if case .armed = state {
            output.timer = .cancel
        }
        state = next
        if targetAlpha != 1 || time < fadeEndsAt {
            output.transition = fade(to: 1, duration: duration, at: time)
        }
        return output
    }

    private mutating func fade(
        to alpha: Double,
        duration: TimeInterval,
        at time: TimeInterval
    ) -> Transition {
        let effective = reduceMotion ? 0 : duration
        targetAlpha = alpha
        fadeEndsAt = effective > 0 ? time + effective : -.infinity
        return Transition(alpha: alpha, duration: effective)
    }
}
