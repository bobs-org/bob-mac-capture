import CaptureCore
import Foundation
import XCTest

final class CaptureCompletionSnapshotStoreTests: XCTestCase {
    private func response(for kind: CaptureCompletionSnapshotKind) -> CaptureCompletionResponse {
        CaptureCompletionResponse(
            ok: true,
            cursor: 0,
            replacement: CaptureRange(start: 0, end: 0),
            context: kind.context,
            candidates: []
        )
    }

    func testSnapshotKeyAndRefreshWindowIncludeBobVaultContextAndLocalDay() {
        var store = CaptureCompletionSnapshotStore(refreshInterval: 5)
        let now = Date(timeIntervalSince1970: 100)
        let kind = CaptureCompletionSnapshotKind.taskLink
        let response = response(for: kind)

        XCTAssertTrue(
            store.store(
                response,
                for: kind,
                bobIdentity: "bob-a",
                vaultIdentity: "vault-a",
                localDay: "2026-12-03",
                fetchedAt: now
            )
        )
        store.finishRefresh(
            bobIdentity: "bob-a",
            vaultIdentity: "vault-a",
            localDay: "2026-12-03",
            at: now
        )

        XCTAssertNotNil(
            store.snapshot(
                for: kind,
                bobIdentity: "bob-a",
                vaultIdentity: "vault-a",
                localDay: "2026-12-03"
            )
        )
        XCTAssertNil(
            store.snapshot(
                for: kind,
                bobIdentity: "bob-b",
                vaultIdentity: "vault-a",
                localDay: "2026-12-03"
            )
        )
        XCTAssertNil(
            store.snapshot(
                for: .parentTask,
                bobIdentity: "bob-a",
                vaultIdentity: "vault-a",
                localDay: "2026-12-03"
            )
        )
        XCTAssertFalse(
            store.needsRefresh(
                bobIdentity: "bob-a",
                vaultIdentity: "vault-a",
                localDay: "2026-12-03",
                now: now.addingTimeInterval(4)
            )
        )
        XCTAssertTrue(
            store.needsRefresh(
                bobIdentity: "bob-a",
                vaultIdentity: "vault-a",
                localDay: "2026-12-03",
                now: now.addingTimeInterval(5)
            )
        )
        XCTAssertTrue(
            store.needsRefresh(
                bobIdentity: "bob-a",
                vaultIdentity: "vault-a",
                localDay: "2026-12-04",
                now: now
            )
        )
    }

    func testDirtyInvalidationAndFilteredVaultRelevance() {
        var store = CaptureCompletionSnapshotStore()
        let kind = CaptureCompletionSnapshotKind.taskLink
        XCTAssertTrue(
            store.store(
                response(for: kind),
                for: kind,
                bobIdentity: "bob",
                vaultIdentity: "vault",
                localDay: "2026-12-03"
            )
        )
        store.finishRefresh(
            bobIdentity: "bob",
            vaultIdentity: "vault",
            localDay: "2026-12-03"
        )
        XCTAssertFalse(store.isDirty)

        store.markDirty()
        XCTAssertTrue(store.isDirty)

        let noteChange = VaultChangeBatch(paths: ["/vault/inbox.md"])
        XCTAssertTrue(CaptureCompletionSnapshotStore.isRelevant(noteChange, vaultRoot: "/vault"))
        let hiddenChange = VaultChangeBatch(paths: ["/vault/.obsidian/workspace.json"])
        XCTAssertFalse(
            CaptureCompletionSnapshotStore.isRelevant(hiddenChange, vaultRoot: "/vault")
        )
        let overflow = VaultChangeBatch(flags: [.kernelDropped])
        XCTAssertTrue(CaptureCompletionSnapshotStore.isRelevant(overflow, vaultRoot: "/vault"))

        store.invalidate()
        XCTAssertTrue(store.isDirty)
        XCTAssertTrue(store.isEmpty)
    }

    func testStaleRefreshCannotClearNewerDirtyMark() {
        var store = CaptureCompletionSnapshotStore(refreshInterval: 5)
        let kind = CaptureCompletionSnapshotKind.taskLink
        XCTAssertTrue(
            store.store(
                response(for: kind),
                for: kind,
                bobIdentity: "bob",
                vaultIdentity: "vault",
                localDay: "2026-12-03"
            )
        )
        store.finishRefresh(
            bobIdentity: "bob",
            vaultIdentity: "vault",
            localDay: "2026-12-03"
        )
        XCTAssertFalse(store.isDirty)
        let captured = store.currentInvalidationGeneration
        store.markDirty()
        XCTAssertTrue(store.isDirty)
        // An older in-flight reply carries the pre-event epoch and must not
        // certify the newer dirty mark clean.
        store.finishRefresh(
            bobIdentity: "bob",
            vaultIdentity: "vault",
            localDay: "2026-12-03",
            expectedInvalidationGeneration: captured
        )
        XCTAssertTrue(store.isDirty)
        // The follow-up refresh captures the newer epoch and may go clean.
        let recaptured = store.currentInvalidationGeneration
        store.finishRefresh(
            bobIdentity: "bob",
            vaultIdentity: "vault",
            localDay: "2026-12-03",
            expectedInvalidationGeneration: recaptured
        )
        XCTAssertFalse(store.isDirty)
    }

    func testMismatchedContextIsRejected() {
        var store = CaptureCompletionSnapshotStore()
        let linkResponse = response(for: .taskLink)
        XCTAssertFalse(
            store.store(
                linkResponse,
                for: .taskGoto,
                bobIdentity: "bob",
                vaultIdentity: "vault",
                localDay: "2026-12-03"
            )
        )
        XCTAssertTrue(store.isEmpty)
        XCTAssertTrue(
            store.store(
                response(for: .taskGoto),
                for: .taskGoto,
                bobIdentity: "bob",
                vaultIdentity: "vault",
                localDay: "2026-12-03"
            )
        )
        XCTAssertFalse(store.isEmpty)
    }

    func testStoreNeverExceedsItsEstimatedResidentBudget() {
        var store = CaptureCompletionSnapshotStore(maximumEstimatedResidentBytes: 1_024)

        for kind in CaptureCompletionSnapshotKind.allCases {
            XCTAssertTrue(
                store.store(
                    response(for: kind),
                    for: kind,
                    bobIdentity: "bob",
                    vaultIdentity: "vault",
                    localDay: "2026-12-03"
                )
            )
        }

        XCTAssertLessThanOrEqual(store.estimatedResidentBytes, 1_024)
        let oversized = CaptureCompletionResponse(
            ok: true,
            cursor: 0,
            replacement: CaptureRange(start: 0, end: 0),
            context: CaptureCompletionSnapshotKind.taskLink.context,
            candidates: [],
            warnings: [String](repeating: String(repeating: "x", count: 100), count: 100)
        )
        XCTAssertFalse(
            store.store(
                oversized,
                for: .taskLink,
                bobIdentity: "other-bob",
                vaultIdentity: "vault",
                localDay: "2026-12-03"
            )
        )
        XCTAssertLessThanOrEqual(store.estimatedResidentBytes, 1_024)
    }
}
