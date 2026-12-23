import XCTest

@testable import CaptureCore

final class CaptureClosedTaskScopeStateTests: XCTestCase {
    private func candidate(_ ref: String) -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(replacement: "", taskRef: ref)
    }

    func testLatestToggleAppliesScopeAndCandidatesTogether() throws {
        let open = candidate("open")
        let completed = candidate("completed")
        var state = CaptureClosedTaskScopeState()
        state.beginSession(candidates: [open], appliedIncludesClosedTasks: false)

        let show = try XCTUnwrap(state.toggle())
        XCTAssertTrue(state.desiredIncludesClosedTasks)
        XCTAssertFalse(state.appliedIncludesClosedTasks)
        XCTAssertEqual(state.candidates, [open])

        let hide = try XCTUnwrap(state.toggle())
        XCTAssertFalse(state.desiredIncludesClosedTasks)
        XCTAssertFalse(state.isCurrent(show))
        XCTAssertFalse(state.apply(candidates: [completed], for: show))
        XCTAssertFalse(state.fail(show))

        XCTAssertTrue(state.apply(candidates: [open], for: hide))
        XCTAssertEqual(state.candidates, [open])
        XCTAssertFalse(state.appliedIncludesClosedTasks)
        XCTAssertFalse(state.desiredIncludesClosedTasks)
        XCTAssertFalse(state.hasPendingRequest)
    }

    func testLatestFailureRestoresTheAppliedSnapshotScope() throws {
        let open = candidate("open")
        let completed = candidate("completed")
        var state = CaptureClosedTaskScopeState()
        state.beginSession(candidates: [open, completed], appliedIncludesClosedTasks: true)

        let hide = try XCTUnwrap(state.request(includesClosedTasks: false))
        XCTAssertTrue(state.fail(hide))

        XCTAssertEqual(state.candidates, [open, completed])
        XCTAssertTrue(state.appliedIncludesClosedTasks)
        XCTAssertTrue(state.desiredIncludesClosedTasks)
        XCTAssertFalse(state.hasPendingRequest)
    }

    func testChipSnapshotKeepsAppliedAndDesiredScopeProvenance() throws {
        let open = candidate("open")
        let completed = candidate("completed")
        var state = CaptureClosedTaskScopeState()
        state.beginSession(candidates: [open, completed], appliedIncludesClosedTasks: true)
        let request = try XCTUnwrap(state.request(includesClosedTasks: false))

        let snapshot = state.snapshot
        XCTAssertEqual(snapshot.candidates, [open, completed])
        XCTAssertTrue(snapshot.appliedIncludesClosedTasks)
        XCTAssertFalse(snapshot.desiredIncludesClosedTasks)

        state.invalidatePendingRequest()
        XCTAssertEqual(state.snapshot, snapshot)
        XCTAssertFalse(state.isCurrent(request))
        XCTAssertFalse(state.hasPendingRequest)
    }

    func testNewIdenticalDraftSessionRejectsOldResponse() throws {
        let open = candidate("open")
        let completed = candidate("completed")
        var state = CaptureClosedTaskScopeState()
        state.beginSession(candidates: [open], appliedIncludesClosedTasks: false)
        let oldRequest = try XCTUnwrap(state.request(includesClosedTasks: true))

        state.beginSession(candidates: [open], appliedIncludesClosedTasks: false)
        let newRequest = try XCTUnwrap(state.request(includesClosedTasks: true))

        XCTAssertNotEqual(oldRequest, newRequest)
        XCTAssertFalse(state.apply(candidates: [open, completed], for: oldRequest))
        XCTAssertTrue(state.apply(candidates: [open, completed], for: newRequest))
        XCTAssertTrue(state.appliedIncludesClosedTasks)
    }

    func testReturnToggleHitsTheCachedOpenSnapshot() throws {
        let open = candidate("open")
        let closed = candidate("closed")
        var state = CaptureClosedTaskScopeState()
        state.retainOrBeginSession(
            key: sessionKey(),
            candidates: [open],
            appliedIncludesClosedTasks: false,
            omittedClosedTasks: 4
        )

        let outcome = try XCTUnwrap(state.toggleScope())
        guard case .fetch(let request) = outcome else {
            return XCTFail("first Closed press should fetch")
        }
        XCTAssertTrue(state.apply(candidates: [closed], for: request, warnings: ["ok"]))

        let returning = try XCTUnwrap(state.toggleScope())
        guard case .cached(let snapshot) = returning else {
            return XCTFail("return toggle should hit the open cache")
        }
        XCTAssertEqual(snapshot.candidates, [open])
        XCTAssertEqual(snapshot.omittedClosedTasks, 4)
        XCTAssertFalse(state.hasPendingRequest)
        XCTAssertFalse(state.appliedIncludesClosedTasks)
        XCTAssertEqual(state.candidates, [open])
        XCTAssertNil(state.toggle())
    }

    func testSessionKeyChangeInvalidatesBothCacheSlots() throws {
        let open = candidate("open")
        let closed = candidate("closed")
        var state = CaptureClosedTaskScopeState()
        state.retainOrBeginSession(
            key: sessionKey(draft: "a"),
            candidates: [open],
            appliedIncludesClosedTasks: false
        )
        let request = try XCTUnwrap(state.request(includesClosedTasks: true))
        XCTAssertTrue(state.apply(candidates: [closed], for: request))
        XCTAssertNotNil(state.cachedClosedSnapshot)

        state.retainOrBeginSession(
            key: sessionKey(draft: "b"),
            candidates: [open],
            appliedIncludesClosedTasks: false
        )
        XCTAssertNil(state.cachedClosedSnapshot)
        guard case .fetch = try XCTUnwrap(state.toggleScope()) else {
            return XCTFail("a new session key should miss the closed cache")
        }
    }

    func testCachedToggleSupersedesAnInFlightFetch() throws {
        let open = candidate("open")
        let closed = candidate("closed")
        var state = CaptureClosedTaskScopeState()
        state.retainOrBeginSession(
            key: sessionKey(),
            candidates: [open],
            appliedIncludesClosedTasks: false
        )
        let pending = try XCTUnwrap(state.toggle())
        XCTAssertTrue(state.hasPendingRequest)

        let returning = try XCTUnwrap(state.toggleScope())
        guard case .cached = returning else {
            return XCTFail("open snapshot should still be cached during the Closed fetch")
        }
        XCTAssertFalse(state.isCurrent(pending))
        XCTAssertFalse(state.apply(candidates: [closed], for: pending))
        XCTAssertFalse(state.appliedIncludesClosedTasks)
        XCTAssertEqual(state.candidates, [open])
    }

    func testRefreshReplacesOnlyTheHiddenOpenSnapshot() throws {
        let closed = candidate("closed")
        var state = CaptureClosedTaskScopeState()
        state.retainOrBeginSession(
            key: sessionKey(),
            candidates: [candidate("open")],
            appliedIncludesClosedTasks: false
        )
        // Open rows on screen are replaced by presenting them, not here.
        state.refreshOpenSnapshot(
            candidates: [candidate("ignored")], omittedClosedTasks: nil, warnings: [])
        XCTAssertEqual(state.cachedOpenSnapshot?.candidates, [candidate("open")])

        let request = try XCTUnwrap(state.toggle())
        XCTAssertTrue(state.apply(candidates: [closed], for: request))
        state.refreshOpenSnapshot(
            candidates: [candidate("fresh")], omittedClosedTasks: 2, warnings: [])

        XCTAssertEqual(state.candidates, [closed])
        XCTAssertTrue(state.appliedIncludesClosedTasks)
        guard case .cached(let returning) = try XCTUnwrap(state.toggleScope()) else {
            return XCTFail("the refreshed open rows should serve the return toggle")
        }
        XCTAssertEqual(returning.candidates, [candidate("fresh")])
        XCTAssertEqual(returning.omittedClosedTasks, 2)
    }

    private func sessionKey(
        draft: String = "Buy milk",
        identity: String = "bob"
    ) -> CaptureClosedTaskScopeState.SessionKey {
        CaptureClosedTaskScopeState.SessionKey(
            draftSnapshot: draft,
            replacementRange: CaptureRange(start: 0, end: 1),
            sourceKind: .taskGoto,
            bobIdentity: identity
        )
    }
}
