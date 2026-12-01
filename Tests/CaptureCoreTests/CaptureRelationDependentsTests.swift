import Foundation
import XCTest

@testable import CaptureCore

final class CaptureRelationDependentsTests: XCTestCase {
    func testOldBobOmitsMovesDependentsAndDependents() throws {
        let span = try JSONDecoder().decode(
            CaptureSpan.self,
            from: Data(#"{"start":40,"end":52,"kind":"relation_label","cancels_source":true}"#.utf8)
        )
        XCTAssertFalse(span.movesDependents)

        let candidate = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data(
                #"{"replacement":"|\"superseded by\"","label":"superseded by","cancels_source":true}"#
                    .utf8
            )
        )
        XCTAssertFalse(candidate.movesDependents)

        let capture = try decodeSuccess(freeCancelJSON)
        XCTAssertNil(capture.relationCancels.first?.dependents)
        XCTAssertEqual(
            CaptureRelationshipPresentation(capture: capture).rows.map(\.text),
            [
                "⊘ would cancel “Sell stocks!” · Todo → Cancelled"
            ]
        )
        XCTAssertEqual(
            CaptureRelationCancelPresentation.movedDependentCount(in: [capture]),
            0
        )
        XCTAssertEqual(
            CaptureRelationCompletePresentation.submitHint(
                cancelCount: 1,
                completeCount: 0,
                movedCount: 0
            ),
            "Capture & cancel 1 task"
        )
    }

    func testMovesDependentsDecodesOnSpanAndCandidate() throws {
        let span = try JSONDecoder().decode(
            CaptureSpan.self,
            from: Data(
                #"{"start":40,"end":54,"kind":"relation_label","cancels_source":true,"moves_dependents":true}"#
                    .utf8
            )
        )
        XCTAssertTrue(span.cancelsSource)
        XCTAssertTrue(span.movesDependents)
        XCTAssertEqual(captureSemanticCategory(forSpan: span), .relationCancelLabel)

        let candidate = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data(
                #"{"replacement":"|\"superseded by\"","label":"superseded by","key":"superseded by","cancels_source":true,"moves_dependents":true,"configured":true}"#
                    .utf8
            )
        )
        XCTAssertTrue(candidate.movesDependents)
        let content = completionRowContent(
            for: candidate,
            context: "relation_label",
            query: "sup"
        )
        XCTAssertEqual(content.badges, ["cancels", "moves dependents"])
        XCTAssertEqual(content.symbolName, "circle.slash")
    }

    func testDependentsDecodeAndRenderMovedAndStayed() throws {
        let capture = try decodeSuccess(movingCancelJSON)
        let dependents = try XCTUnwrap(capture.relationCancels.first?.dependents)
        XCTAssertEqual(dependents.targetVerdict, "accepts")
        XCTAssertEqual(dependents.moved.count, 1)
        XCTAssertEqual(dependents.stayed.count, 1)
        XCTAssertEqual(dependents.moved[0].target.text, "GraphQL API")
        XCTAssertEqual(dependents.stayed[0].reason, "cycle")
        XCTAssertTrue(dependents.movedLines[0].contains("MOVED"))

        let rows = CaptureRelationshipPresentation(capture: capture).rows
        XCTAssertEqual(
            rows.map(\.text),
            [
                "⊘ would cancel “Ship v1 via REST” · Todo → Cancelled · would move 1 dependent to “GraphQL API”",
                "⛓ “Load test” would wait on “GraphQL API”",
                "🔓 “GraphQL API” freed · “GraphQL API” waits on it",
            ]
        )
        XCTAssertEqual(rows.map(\.usesCancelledTint), [true, true, false])
        XCTAssertEqual(rows.map(\.usesMutedTint), [false, false, true])
        XCTAssertEqual(rows.map(\.usesAmberTint), [false, false, false])
        XCTAssertEqual(
            CaptureRelationCancelPresentation.movedDependentCount(in: [capture]),
            1
        )
        XCTAssertEqual(
            CaptureRelationCancelPresentation.submitHint(cancelCount: 1, movedCount: 1),
            "Capture & cancel 1 task · move 1 dependent"
        )
        XCTAssertEqual(
            CaptureRelationCancelPresentation.movedDependentsSuffix(movedCount: 2),
            "· move 2 dependents"
        )
    }

    func testUnavailableTargetRendersAmberSummary() throws {
        let capture = try decodeSuccess(unavailableTargetJSON)
        let rows = CaptureRelationshipPresentation(capture: capture).rows
        XCTAssertEqual(
            rows.map(\.text),
            [
                "⊘ would cancel “Ship v1 via REST” · Todo → Cancelled",
                "“GraphQL API” is Done · nothing to wait on · 1 dependent is freed",
                "🔓 “Load test” freed · “GraphQL API” waits on it",
            ]
        )
        XCTAssertEqual(rows[1].usesAmberTint, true)
        XCTAssertEqual(rows[1].usesCancelledTint, false)
        XCTAssertEqual(rows[2].usesMutedTint, true)
        XCTAssertEqual(
            CaptureRelationCancelPresentation.movedDependentCount(in: [capture]),
            0
        )
    }

    func testPartialDependentsObjectDoesNotFailDecode() throws {
        let capture = try decodeSuccess(partialDependentsJSON)
        let dependents = try XCTUnwrap(capture.relationCancels.first?.dependents)
        XCTAssertEqual(dependents.targetVerdict, "")
        XCTAssertTrue(dependents.moved.isEmpty)
        XCTAssertTrue(dependents.stayed.isEmpty)
        XCTAssertEqual(dependents.message, "")
    }

    func testRealBobMovingFixturesDecode() throws {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)

        let cancelComplete = try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data(
                contentsOf: fixtures.appendingPathComponent(
                    "relation-cancel-complete-moving.json"
                )
            )
        )
        let cancelRow = try XCTUnwrap(
            cancelComplete.candidates.first(where: { $0.key == "superseded by" })
        )
        XCTAssertTrue(cancelRow.cancelsSource)
        XCTAssertTrue(cancelRow.movesDependents)
        XCTAssertEqual(cancelComplete.relationCancel?.verdict, "cancels")
        XCTAssertTrue(
            cancelComplete.relationCancel?.message.contains("moves 1 dependent") == true
        )

        let cancelParse = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: Data(
                contentsOf: fixtures.appendingPathComponent("relation-cancel-parse-moving.json")
            )
        )
        XCTAssertTrue(
            cancelParse.spans.contains {
                $0.kind == "relation_label" && $0.cancelsSource && $0.movesDependents
            }
        )

        let cancelDry = try decodeSuccess(
            String(
                contentsOf: fixtures.appendingPathComponent(
                    "relation-cancel-dry-run-moving.json"
                ),
                encoding: .utf8
            )
        )
        let cancelDependents = try XCTUnwrap(cancelDry.relationCancels.first?.dependents)
        XCTAssertEqual(cancelDependents.targetVerdict, "accepts")
        XCTAssertEqual(cancelDependents.moved.count, 1)
        XCTAssertEqual(cancelDependents.moved[0].text, "Needs stocks")
        let cancelRows = CaptureRelationshipPresentation(capture: cancelDry).rows
        XCTAssertTrue(cancelRows.contains { $0.usesCancelledTint && $0.text.contains("would wait") })
        XCTAssertEqual(
            CaptureRelationCancelPresentation.movedDependentCount(in: [cancelDry]),
            1
        )
        XCTAssertEqual(
            CaptureRelationCompletePresentation.submitHint(
                cancelCount: 1,
                completeCount: 0,
                movedCount: 1
            ),
            "Capture & cancel 1 task · move 1 dependent"
        )

        let completeComplete = try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data(
                contentsOf: fixtures.appendingPathComponent(
                    "relation-complete-complete-moving.json"
                )
            )
        )
        let completeRow = try XCTUnwrap(
            completeComplete.candidates.first(where: { $0.key == "implemented by" })
        )
        XCTAssertTrue(completeRow.completesSource)
        XCTAssertTrue(completeRow.movesDependents)

        let completeParse = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: Data(
                contentsOf: fixtures.appendingPathComponent(
                    "relation-complete-parse-moving.json"
                )
            )
        )
        XCTAssertTrue(
            completeParse.spans.contains {
                $0.kind == "relation_label" && $0.completesSource && $0.movesDependents
            }
        )

        let completeDry = try decodeSuccess(
            String(
                contentsOf: fixtures.appendingPathComponent(
                    "relation-complete-dry-run-moving.json"
                ),
                encoding: .utf8
            )
        )
        let completeDependents = try XCTUnwrap(completeDry.relationCompletes.first?.dependents)
        XCTAssertEqual(completeDependents.targetVerdict, "accepts")
        XCTAssertEqual(completeDependents.moved.count, 2)
        let completeRows = CaptureRelationshipPresentation(capture: completeDry).rows
        XCTAssertTrue(
            completeRows.contains { $0.usesCompletedTint && $0.text.contains("would wait") }
        )
        XCTAssertEqual(
            CaptureRelationCancelPresentation.movedDependentCount(in: [completeDry]),
            2
        )
        XCTAssertEqual(
            CaptureRelationCompletePresentation.submitHint(
                cancelCount: 0,
                completeCount: 1,
                movedCount: 2
            ),
            "Capture & complete 1 task · move 2 dependents"
        )
    }

    func testCompleteMovingRowsKeepCompleteTintBeforeDetails() throws {
        let capture = try decodeSuccess(movingCompleteJSON)
        let rows = CaptureRelationshipPresentation(capture: capture).rows
        XCTAssertEqual(rows.first?.text.contains("would complete"), true)
        XCTAssertEqual(
            rows.map(\.text).contains("⛓ “Announce launch” would wait on “Verify REST”"),
            true
        )
        XCTAssertEqual(
            CaptureRelationCompletePresentation.submitHint(
                cancelCount: 0,
                completeCount: 1,
                movedCount: 1
            ),
            "Capture & complete 1 task · move 1 dependent"
        )
        XCTAssertEqual(
            CaptureRelationCompletePresentation.submitHint(
                cancelCount: 1,
                completeCount: 1,
                movedCount: 2
            ),
            "Capture & close 2 tasks · move 2 dependents"
        )
    }

    private func decodeSuccess(_ json: String) throws -> CaptureCommandSuccess {
        let response = try JSONDecoder().decode(
            CaptureCommandResponse.self,
            from: Data(json.utf8)
        )
        guard case .success(let success) = response else {
            throw DecodeError.expectedSuccess
        }
        return success
    }

    private enum DecodeError: Error {
        case expectedSuccess
    }
}

private let freeCancelJSON = """
{
  "ok": true, "dry_run": true, "routed": false,
  "route_label": "cash.md", "relative_target": "cash.md",
  "target": "/tmp/vault/cash.md", "text": "Sell stocks!",
  "task_line": "- [ ] #task Sell stocks!", "kind": "task",
  "created": "2026-10-28", "placement": "updated",
  "relation_cancels": [{
    "source": {"path": "cash.md", "line": 1, "block_id": "sell", "text": "Sell stocks!"},
    "target": {"path": "invest.md", "block_id": "now", "text": "Sell stocks now!"},
    "labels": ["duplicate of"],
    "action": "added",
    "previous_status": " ",
    "previous_status_name": "Todo",
    "cancel_log": "none",
    "pomodoro_links_removed": 0,
    "recovered": [],
    "message": "⊘ would cancel “Sell stocks!” · Todo → Cancelled"
  }]
}
"""

private let movingCancelJSON = """
{
  "ok": true, "dry_run": true, "routed": false,
  "route_label": "work.md", "relative_target": "work.md",
  "target": "/tmp/vault/work.md", "text": "Ship v1 via REST",
  "task_line": "- [ ] #task Ship v1 via REST", "kind": "task",
  "created": "2026-11-30", "placement": "updated",
  "relation_cancels": [{
    "source": {"path": "work.md", "line": 1, "block_id": "rest", "text": "Ship v1 via REST"},
    "target": {"path": "work.md", "block_id": "graphql", "text": "GraphQL API"},
    "labels": ["superseded by"],
    "action": "added",
    "previous_status": " ",
    "previous_status_name": "Todo",
    "cancel_log": "none",
    "pomodoro_links_removed": 0,
    "recovered": [],
    "message": "⊘ would cancel “Ship v1 via REST” · Todo → Cancelled · would move 1 dependent to “GraphQL API”",
    "dependents": {
      "target_verdict": "accepts",
      "moved": [{
        "path": "work.md",
        "line": 4,
        "block_id": "load",
        "text": "Load test",
        "target": {"path": "work.md", "block_id": "graphql", "text": "GraphQL API"},
        "message": "⛓ “Load test” would wait on “GraphQL API”"
      }],
      "stayed": [{
        "path": "work.md",
        "line": 2,
        "block_id": "graphql",
        "text": "GraphQL API",
        "reason": "cycle",
        "message": "🔓 “GraphQL API” freed · “GraphQL API” waits on it"
      }],
      "moved_lines": ["  - 🧱 **MOVED:** [[#^load]] → [[#^graphql]]"],
      "message": "· would move 1 dependent to “GraphQL API”"
    }
  }]
}
"""

private let unavailableTargetJSON = """
{
  "ok": true, "dry_run": true, "routed": false,
  "route_label": "work.md", "relative_target": "work.md",
  "target": "/tmp/vault/work.md", "text": "Ship v1 via REST",
  "task_line": "- [ ] #task Ship v1 via REST", "kind": "task",
  "created": "2026-11-30", "placement": "updated",
  "relation_cancels": [{
    "source": {"path": "work.md", "line": 1, "block_id": "rest", "text": "Ship v1 via REST"},
    "target": {"path": "work.md", "block_id": "graphql", "text": "GraphQL API"},
    "labels": ["superseded by"],
    "action": "added",
    "previous_status": " ",
    "previous_status_name": "Todo",
    "cancel_log": "none",
    "pomodoro_links_removed": 0,
    "recovered": [],
    "message": "⊘ would cancel “Ship v1 via REST” · Todo → Cancelled",
    "dependents": {
      "target_verdict": "closed",
      "moved": [],
      "stayed": [{
        "path": "work.md",
        "line": 4,
        "block_id": "load",
        "text": "Load test",
        "reason": "target_unavailable",
        "message": "🔓 “Load test” freed · “GraphQL API” waits on it"
      }],
      "moved_lines": [],
      "message": "“GraphQL API” is Done · nothing to wait on · 1 dependent is freed"
    }
  }]
}
"""

private let partialDependentsJSON = """
{
  "ok": true, "dry_run": true, "routed": false,
  "route_label": "work.md", "relative_target": "work.md",
  "target": "/tmp/vault/work.md", "text": "Ship v1 via REST",
  "task_line": "- [ ] #task Ship v1 via REST", "kind": "task",
  "created": "2026-11-30", "placement": "updated",
  "relation_cancels": [{
    "source": {"path": "work.md", "line": 1, "block_id": "rest", "text": "Ship v1 via REST"},
    "target": {"path": "work.md", "block_id": "graphql", "text": "GraphQL API"},
    "labels": ["superseded by"],
    "action": "added",
    "message": "⊘ would cancel “Ship v1 via REST”",
    "dependents": {"unexpected": true}
  }]
}
"""

private let movingCompleteJSON = """
{
  "ok": true, "dry_run": true, "routed": false,
  "route_label": "design.md", "relative_target": "design.md",
  "target": "/tmp/vault/design.md", "text": "Ship retry policy",
  "task_line": "- [ ] #task Ship retry policy", "kind": "task",
  "created": "2026-11-30", "placement": "updated",
  "relation_completes": [{
    "source": {"path": "design.md", "line": 1, "block_id": "ship", "text": "Ship retry policy"},
    "target": {"path": "verify.md", "block_id": "confirm", "text": "Verify REST"},
    "labels": ["implemented by"],
    "action": "added",
    "previous_status": " ",
    "previous_status_name": "Todo",
    "message": "✓ would complete “Ship retry policy” · Todo → Done · would move 1 dependent to “Verify REST”",
    "dependents": {
      "target_verdict": "accepts",
      "moved": [{
        "path": "follow.md",
        "line": 1,
        "block_id": "announce",
        "text": "Announce launch",
        "target": {"path": "verify.md", "block_id": "confirm", "text": "Verify REST"},
        "message": "⛓ “Announce launch” would wait on “Verify REST”"
      }],
      "stayed": [],
      "moved_lines": ["  - 🧱 **MOVED:** [[follow#^announce]] → [[verify#^confirm]]"],
      "message": "· would move 1 dependent to “Verify REST”"
    }
  }]
}
"""
