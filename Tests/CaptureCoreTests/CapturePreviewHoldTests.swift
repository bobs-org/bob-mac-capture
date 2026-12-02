import XCTest

@testable import CaptureCore

/// Table-driven tests for the last-good preview hold: the card stays until
/// the current draft's answer lands, and the updating cue waits out a
/// short grace so a fast swap never flashes.
final class CapturePreviewHoldTests: XCTestCase {
    func testHoldBeganFromIdleEntersHolding() {
        XCTAssertEqual(
            CapturePreviewHold.next(state: .idle, event: .holdBegan),
            .holding
        )
    }

    func testFurtherEditsKeepTheHoldPhase() {
        XCTAssertEqual(
            CapturePreviewHold.next(state: .holding, event: .holdBegan),
            .holding
        )
        XCTAssertEqual(
            CapturePreviewHold.next(state: .cueVisible, event: .holdBegan),
            .cueVisible
        )
    }

    func testGraceRevealsTheCueOnlyWhileHolding() {
        XCTAssertEqual(
            CapturePreviewHold.next(state: .holding, event: .cueGraceElapsed),
            .cueVisible
        )
        XCTAssertEqual(
            CapturePreviewHold.next(state: .idle, event: .cueGraceElapsed),
            .idle
        )
        XCTAssertEqual(
            CapturePreviewHold.next(state: .cueVisible, event: .cueGraceElapsed),
            .cueVisible
        )
    }

    func testSettleReleasesEveryPhase() {
        let phases: [CapturePreviewHold.State] = [.idle, .holding, .cueVisible]
        for state in phases {
            XCTAssertEqual(
                CapturePreviewHold.next(state: state, event: .settled),
                .idle,
                "\(state) + settled must return to idle"
            )
        }
    }

    func testHoldConstantsMatchThePlan() {
        XCTAssertEqual(CapturePreviewHold.cueGraceNanoseconds, 120_000_000)
        XCTAssertEqual(CapturePreviewHold.dimmedOpacity, 0.55)
        XCTAssertEqual(CapturePreviewHold.dimFadeSeconds, 0.1)
        XCTAssertGreaterThanOrEqual(CapturePreviewHold.cueGraceNanoseconds, 100_000_000)
        XCTAssertLessThanOrEqual(CapturePreviewHold.cueGraceNanoseconds, 150_000_000)
    }
}
