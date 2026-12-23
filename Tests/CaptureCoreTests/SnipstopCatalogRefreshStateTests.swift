import Foundation
import XCTest

@testable import CaptureCore

final class SnipstopCatalogRefreshStateTests: XCTestCase {
    private func snapshot(revision: String = "sha256:demo") -> SnipstopCatalogSnapshot {
        let entry = SnipstopExportEntry(
            trigger: "demo",
            canonical: "demo",
            match: .word,
            text: "hello",
            stopsUTF16: [],
            exitUTF16: 5,
            directTab: true,
            description: nil
        )
        return SnipstopCatalogSnapshot(
            entries: [entry],
            tabMode: .all,
            revision: revision,
            source: .snipstop
        )
    }

    func testFirstBeginStartsRefresh() {
        var state = SnipstopCatalogRefreshState()
        let generation = state.begin()
        XCTAssertNotNil(generation)
        XCTAssertTrue(state.isRefreshing)
        XCTAssertFalse(state.followUpQueued)
    }

    func testBeginDuringRefreshQueuesExactlyOneFollowUp() {
        var state = SnipstopCatalogRefreshState()
        XCTAssertNotNil(state.begin())
        XCTAssertNil(state.begin())
        XCTAssertNil(state.begin())
        XCTAssertEqual(
            state.complete(
                generation: state.generation,
                revision: "sha256:demo",
                snapshot: snapshot()),
            .followUp)
        XCTAssertFalse(state.isRefreshing)
        XCTAssertFalse(state.followUpQueued)
        XCTAssertNotNil(state.begin())
        XCTAssertEqual(
            state.complete(
                generation: state.generation,
                revision: "sha256:demo2",
                snapshot: snapshot(revision: "sha256:demo2")),
            .done(publish: true))
    }

    func testCompleteWithCurrentGenerationPublishes() {
        var state = SnipstopCatalogRefreshState()
        let generation = state.begin()!
        XCTAssertEqual(
            state.complete(
                generation: generation,
                revision: "sha256:demo",
                snapshot: snapshot()),
            .done(publish: true))
        XCTAssertFalse(state.isRefreshing)
    }

    func testCompleteWithStaleGenerationDiscardsWithoutTouchingFlags() {
        var state = SnipstopCatalogRefreshState()
        let first = state.begin()!
        state.reset()
        XCTAssertEqual(
            state.complete(
                generation: first, revision: "sha256:demo", snapshot: snapshot()),
            .discarded)
        XCTAssertFalse(state.isRefreshing)
        XCTAssertFalse(state.followUpQueued)
        let second = state.begin()!
        XCTAssertEqual(
            state.complete(
                generation: second,
                revision: "sha256:demo",
                snapshot: snapshot()),
            .done(publish: true))
    }

    func testDuplicateRevisionCompletesWithoutPublishing() {
        var state = SnipstopCatalogRefreshState()
        let first = state.begin()!
        XCTAssertEqual(
            state.complete(
                generation: first,
                revision: "sha256:demo",
                snapshot: snapshot()),
            .done(publish: true))
        let second = state.begin()!
        XCTAssertEqual(
            state.complete(
                generation: second,
                revision: "sha256:demo",
                snapshot: snapshot()),
            .done(publish: false))
        XCTAssertEqual(state.lastRevision, "sha256:demo")
    }

    func testFailureRetainsLastGoodSnapshot() {
        var state = SnipstopCatalogRefreshState()
        let first = state.begin()!
        let good = snapshot()
        XCTAssertEqual(
            state.complete(
                generation: first, revision: "sha256:demo", snapshot: good),
            .done(publish: true))
        let second = state.begin()!
        XCTAssertEqual(
            state.complete(generation: second, revision: nil, snapshot: nil),
            .done(publish: false))
        XCTAssertEqual(state.lastGood, good)
        XCTAssertEqual(state.lastRevision, "sha256:demo")
    }

    func testResetClearsRevisionButRetainsLastGood() {
        var state = SnipstopCatalogRefreshState()
        let first = state.begin()!
        let good = snapshot()
        XCTAssertEqual(
            state.complete(
                generation: first, revision: "sha256:demo", snapshot: good),
            .done(publish: true))
        state.reset()
        XCTAssertNil(state.lastRevision)
        XCTAssertEqual(state.lastGood, good)
        XCTAssertFalse(state.isRefreshing)
    }

    func testInvalidateInFlightKeepsRevisionAndLastGood() {
        var state = SnipstopCatalogRefreshState()
        let first = state.begin()!
        let good = snapshot()
        XCTAssertEqual(
            state.complete(
                generation: first, revision: "sha256:demo", snapshot: good),
            .done(publish: true))
        _ = state.begin()
        state.invalidateInFlight()
        XCTAssertEqual(state.lastRevision, "sha256:demo")
        XCTAssertEqual(state.lastGood, good)
        XCTAssertFalse(state.isRefreshing)
    }

    func testMarkDirtyQueuesFollowUpDuringFlight() {
        var state = SnipstopCatalogRefreshState()
        XCTAssertNotNil(state.begin())
        state.markDirty()
        XCTAssertTrue(state.followUpQueued)
        XCTAssertEqual(
            state.complete(
                generation: state.generation,
                revision: "sha256:demo",
                snapshot: snapshot()),
            .followUp)
    }

    func testARunningRefreshCannotAnswerForAChangeMadeAfterItStarted() {
        var state = SnipstopCatalogRefreshState()
        let idle = state.nextGeneration
        XCTAssertEqual(state.begin(), idle)

        let queued = state.nextGeneration
        XCTAssertNil(state.begin())
        XCTAssertGreaterThan(queued, idle)
        XCTAssertEqual(
            state.complete(generation: idle, revision: "sha256:demo", snapshot: snapshot()),
            .followUp)
        XCTAssertEqual(state.begin(), queued)

        let afterReset = state.nextGeneration
        state.reset()
        XCTAssertGreaterThanOrEqual(state.begin() ?? 0, afterReset)
    }
}
