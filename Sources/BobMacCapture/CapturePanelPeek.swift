import AppKit
import CaptureCore

/// Runs `CapturePeekPolicy` against the capture panel. It owns the arming timer and is the only
/// writer of the panel's `alphaValue`.
@MainActor
final class CapturePanelPeek {
    weak var panel: NSPanel?
    var hasMarkedText: () -> Bool = { false }
    /// Test seams for the clock and the live keyboard state.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var currentModifierFlags: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }

    private var policy = CapturePeekPolicy()
    private var armTask: Task<Void, Never>?
    private let reduceMotion: () -> Bool

    init(reduceMotion: @escaping () -> Bool) {
        self.reduceMotion = reduceMotion
    }

    deinit {
        armTask?.cancel()
    }

    var state: CapturePeekPolicy.State {
        policy.state
    }

    func send(_ input: CapturePeekPolicy.Input) {
        let output = policy.handle(input, at: now())
        switch output.timer {
        case .arm(let generation, let delay):
            scheduleArm(generation: generation, delay: delay)
        case .cancel:
            armTask?.cancel()
            armTask = nil
        case nil:
            break
        }
        if let transition = output.transition {
            apply(transition)
        }
    }

    func modifierFlagsChanged(_ flags: NSEvent.ModifierFlags) {
        policy.reduceMotion = reduceMotion()
        let option = flags.contains(.option)
        let others = !flags.isDisjoint(with: [.command, .control, .shift])
        if option, !others, hasMarkedText() {
            send(.markedTextBegan)
        }
        send(.modifiersChanged(option: option, others: others))
    }

    /// Called before the panel orders front and whenever it becomes key. The panel's event
    /// monitor sees nothing while another window is key, so the held modifiers are read afresh.
    func panelWillShow() {
        let held = !currentModifierFlags().isDisjoint(with: [
            .command, .control, .shift, .option,
        ])
        send(.show(modifiersHeld: held))
        panel?.alphaValue = 1
    }

    /// The arming timer's body, also called by hosted tests that advance `now`.
    func armElapsed(generation: UInt64) {
        // A busy main thread can run this before a queued modifier event. Syncing with the live
        // keyboard first disarms a hold that has already ended, which makes this generation stale.
        modifierFlagsChanged(currentModifierFlags())
        send(.armElapsed(generation: generation))
    }

    private func scheduleArm(generation: UInt64, delay: TimeInterval) {
        armTask?.cancel()
        armTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            } catch {
                return
            }
            guard !Task.isCancelled else {
                return
            }
            self?.armElapsed(generation: generation)
        }
    }

    private func apply(_ transition: CapturePeekPolicy.Transition) {
        guard let panel else {
            return
        }
        // A zero-duration group replaces any fade in flight, so no late frame can leave the
        // panel ghosted. Setting the value directly makes it take effect in this turn.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = transition.duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = transition.alpha
        }
        if transition.duration == 0 {
            panel.alphaValue = transition.alpha
        }
    }
}
