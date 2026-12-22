import CaptureCore
import XCTest

final class CapturePeekPolicyTests: XCTestCase {
    private typealias Policy = CapturePeekPolicy
    private typealias Output = CapturePeekPolicy.Output

    private let optionDown = Policy.Input.modifiersChanged(option: true, others: false)
    private let optionWithOther = Policy.Input.modifiersChanged(option: true, others: true)
    private let otherAlone = Policy.Input.modifiersChanged(option: false, others: true)
    private let allUp = Policy.Input.modifiersChanged(option: false, others: false)
    private let instantRestore = Policy.Transition(alpha: 1, duration: 0)

    func testHoldingOptionAloneFadesOutAndReleasingFadesBack() {
        var policy = Policy()

        XCTAssertEqual(
            policy.handle(optionDown, at: 10),
            Output(timer: .arm(generation: 1, delay: 0.3))
        )
        XCTAssertEqual(policy.state, .armed(generation: 1))
        XCTAssertEqual(
            policy.handle(.armElapsed(generation: 1), at: 10.3),
            Output(transition: .init(alpha: 0.12, duration: 0.14))
        )
        XCTAssertEqual(policy.state, .peeking)
        XCTAssertEqual(
            policy.handle(allUp, at: 12),
            Output(transition: .init(alpha: 1, duration: 0.09))
        )
        XCTAssertEqual(policy.state, .readable)
    }

    func testEveryInputFromArmed() {
        let cases: [(input: Policy.Input, state: Policy.State, timer: Policy.TimerRequest?)] = [
            (optionDown, .armed(generation: 1), nil),
            (allUp, .readable, .cancel),
            (optionWithOther, .readable, .cancel),
            (otherAlone, .readable, .cancel),
            (.keyDown, .suppressed, .cancel),
            (.pointerDown, .suppressed, .cancel),
            (.markedTextBegan, .suppressed, .cancel),
            (.resignKey, .readable, .cancel),
            (.hide, .readable, .cancel),
            (.submit, .readable, .cancel),
            (.panelSwitch, .readable, .cancel),
            (.show(modifiersHeld: false), .readable, .cancel),
            (.show(modifiersHeld: true), .suppressed, .cancel),
            (.setEnabled(false), .readable, .cancel),
            (.setEnabled(true), .armed(generation: 1), nil),
        ]
        for (input, state, timer) in cases {
            var policy = armedPolicy()
            XCTAssertEqual(policy.handle(input, at: 0.1), Output(timer: timer), "\(input)")
            XCTAssertEqual(policy.state, state, "\(input)")
        }
    }

    func testEveryInputFromPeeking() {
        let fadeBack = Policy.Transition(alpha: 1, duration: 0.09)
        let cases: [(input: Policy.Input, state: Policy.State, transition: Policy.Transition?)] = [
            (optionDown, .peeking, nil),
            (allUp, .readable, fadeBack),
            (optionWithOther, .readable, instantRestore),
            (otherAlone, .readable, instantRestore),
            (.keyDown, .suppressed, instantRestore),
            (.pointerDown, .suppressed, instantRestore),
            (.markedTextBegan, .suppressed, instantRestore),
            (.resignKey, .readable, instantRestore),
            (.hide, .readable, instantRestore),
            (.submit, .readable, instantRestore),
            (.panelSwitch, .readable, instantRestore),
            (.show(modifiersHeld: false), .readable, instantRestore),
            (.show(modifiersHeld: true), .suppressed, instantRestore),
            (.setEnabled(false), .readable, instantRestore),
            (.setEnabled(true), .peeking, nil),
            (.armElapsed(generation: 1), .peeking, nil),
        ]
        for (input, state, transition) in cases {
            var policy = peekingPolicy()
            XCTAssertEqual(
                policy.handle(input, at: 2),
                Output(transition: transition),
                "\(input)"
            )
            XCTAssertEqual(policy.state, state, "\(input)")
        }
    }

    func testRestoringTwiceDoesNothingTheSecondTime() {
        let exits: [Policy.Input] = [
            .keyDown, .pointerDown, .resignKey, .hide, .submit, .panelSwitch,
            .show(modifiersHeld: false), .setEnabled(false),
        ]
        for exit in exits {
            var policy = peekingPolicy()
            XCTAssertEqual(policy.handle(exit, at: 2).transition, instantRestore, "\(exit)")
            XCTAssertEqual(policy.handle(exit, at: 2.01), Output(), "\(exit)")
        }
    }

    func testEveryExitWithOptionStillHeldCannotRearmUntilRelease() {
        let exits: [Policy.Input] = [
            .keyDown, .pointerDown, .markedTextBegan, .resignKey, .hide, .submit, .panelSwitch,
            optionWithOther, .show(modifiersHeld: true),
        ]
        for exit in exits {
            var policy = peekingPolicy()
            _ = policy.handle(exit, at: 2)
            XCTAssertEqual(policy.handle(optionDown, at: 2.1), Output(), "\(exit)")
            _ = policy.handle(allUp, at: 2.2)
            XCTAssertEqual(
                policy.handle(optionDown, at: 2.3).timer,
                .arm(generation: 2, delay: 0.3),
                "\(exit)"
            )
        }
    }

    func testReleasingCommandOutOfAChordNeverArms() {
        var policy = Policy()

        XCTAssertEqual(policy.handle(otherAlone, at: 0), Output())
        XCTAssertEqual(policy.handle(optionWithOther, at: 0.1), Output())
        XCTAssertEqual(policy.handle(optionDown, at: 0.2), Output())
        XCTAssertEqual(policy.state, .readable)
        XCTAssertEqual(policy.handle(allUp, at: 0.3), Output())
        XCTAssertNotNil(policy.handle(optionDown, at: 0.4).timer)
    }

    func testOptionChordWithinTheDelayNeverPeeksAndRepeatsNeverFlicker() {
        var policy = armedPolicy()

        XCTAssertEqual(policy.handle(.keyDown, at: 0.12), Output(timer: .cancel))
        for step in 1...20 {
            XCTAssertEqual(policy.handle(.keyDown, at: 0.12 + Double(step) * 0.03), Output())
        }
        XCTAssertEqual(policy.handle(.armElapsed(generation: 1), at: 0.3), Output())
        XCTAssertEqual(policy.state, .suppressed)
        XCTAssertEqual(policy.handle(allUp, at: 1), Output())
        XCTAssertEqual(policy.state, .readable)
    }

    func testKeysAtRestDoNothingAndLeavePeekAvailable() {
        var policy = Policy()

        XCTAssertEqual(policy.handle(.keyDown, at: 0), Output())
        XCTAssertEqual(policy.handle(.pointerDown, at: 0.1), Output())
        XCTAssertEqual(policy.state, .readable)
        XCTAssertNotNil(policy.handle(optionDown, at: 0.2).timer)
    }

    func testShowWithAModifierHeldStaysSuppressedUntilAllAreReleased() {
        var policy = Policy()

        XCTAssertEqual(policy.handle(.show(modifiersHeld: true), at: 0), Output())
        XCTAssertEqual(policy.handle(optionDown, at: 0.1), Output())
        XCTAssertEqual(policy.state, .suppressed)
        XCTAssertEqual(policy.handle(allUp, at: 0.2), Output())
        XCTAssertNotNil(policy.handle(optionDown, at: 0.3).timer)
    }

    func testShowWithNothingHeldClearsAStaleSuppression() {
        var policy = Policy()
        _ = policy.handle(.show(modifiersHeld: true), at: 0)

        XCTAssertEqual(policy.handle(.show(modifiersHeld: false), at: 1), Output())
        XCTAssertNotNil(policy.handle(optionDown, at: 1.1).timer)
    }

    func testDisabledPolicyNeverArmsAndEnablingWaitsForAFreshPress() {
        var policy = Policy(isEnabled: false)

        XCTAssertEqual(policy.handle(optionDown, at: 0), Output())
        XCTAssertEqual(policy.handle(.setEnabled(true), at: 0.1), Output())
        XCTAssertEqual(policy.handle(optionDown, at: 0.2), Output())
        _ = policy.handle(allUp, at: 0.3)
        XCTAssertNotNil(policy.handle(optionDown, at: 0.4).timer)
    }

    func testStaleArmGenerationIsIgnored() {
        var policy = armedPolicy()
        _ = policy.handle(allUp, at: 0.1)
        XCTAssertEqual(
            policy.handle(optionDown, at: 0.2).timer,
            .arm(generation: 2, delay: 0.3)
        )

        XCTAssertEqual(policy.handle(.armElapsed(generation: 1), at: 0.6), Output())
        XCTAssertEqual(policy.state, .armed(generation: 2))
    }

    func testEarlyTimerRearmsForTheRemainder() throws {
        var policy = armedPolicy()

        guard case .arm(1, let delay) = policy.handle(.armElapsed(generation: 1), at: 0.2).timer
        else {
            return XCTFail("An early timer should ask for the rest of the delay")
        }
        XCTAssertEqual(delay, 0.1, accuracy: 0.000_001)
        XCTAssertEqual(policy.state, .armed(generation: 1))
    }

    func testMarkedTextBlocksTheNextOptionPress() {
        var policy = Policy()

        XCTAssertEqual(policy.handle(.markedTextBegan, at: 0), Output())
        XCTAssertEqual(policy.handle(optionDown, at: 0), Output())
        XCTAssertEqual(policy.state, .suppressed)
        XCTAssertEqual(policy.handle(allUp, at: 0.5), Output())
        XCTAssertNotNil(policy.handle(optionDown, at: 0.6).timer)
    }

    func testReduceMotionMakesBothFadesImmediateButKeepsTheDelay() {
        var policy = Policy()
        policy.reduceMotion = true

        XCTAssertEqual(
            policy.handle(optionDown, at: 0).timer,
            .arm(generation: 1, delay: 0.3)
        )
        XCTAssertEqual(
            policy.handle(.armElapsed(generation: 1), at: 0.3).transition,
            .init(alpha: 0.12, duration: 0)
        )
        XCTAssertEqual(policy.handle(allUp, at: 1).transition, instantRestore)
    }

    func testKeyDuringTheReturnFadeFinishesItImmediately() {
        var policy = peekingPolicy()
        _ = policy.handle(allUp, at: 2)

        XCTAssertEqual(policy.handle(.keyDown, at: 2.05), Output(transition: instantRestore))
        XCTAssertEqual(policy.handle(.keyDown, at: 2.06), Output())

        policy = peekingPolicy()
        _ = policy.handle(allUp, at: 2)
        XCTAssertEqual(policy.handle(.keyDown, at: 2.1), Output())
    }

    private func armedPolicy() -> Policy {
        var policy = Policy()
        _ = policy.handle(optionDown, at: 0)
        XCTAssertEqual(policy.state, .armed(generation: 1))
        return policy
    }

    private func peekingPolicy() -> Policy {
        var policy = armedPolicy()
        _ = policy.handle(.armElapsed(generation: 1), at: 0.3)
        XCTAssertEqual(policy.state, .peeking)
        return policy
    }
}
