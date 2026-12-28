import Foundation
import XCTest

@testable import CaptureCore

final class CaptureRelationCloseAfterTests: XCTestCase {
    func testCloseAfterIsNeutralAndUsesBobsFlagRatherThanTheLabelSpelling() throws {
        let completion = try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data(
                #"""
                {
                  "ok": true, "cursor": 22, "context": "relation_label",
                  "replacement": {"start": 22, "end": 22},
                  "candidates": [
                    {"label": "finished with", "replacement": "|\"finished with\"",
                     "closes_after": true},
                    {"label": "closed after", "replacement": "|\"closed after\""}
                  ],
                  "relation_close_after": {
                    "verdict": "already_closed",
                    "message": "“Build it” is already closed · “Some report” won't close by itself"
                  }
                }
                """#.utf8)
        )
        let candidate = try XCTUnwrap(completion.candidates.first)
        XCTAssertEqual(candidate.relationSourceEffect, .closesAfter)
        XCTAssertFalse(RelationSourceEffect.closesAfter.isClosing)
        XCTAssertNil(RelationSourceEffect.closesAfter.closingVerdict)
        let row = completionRowContent(for: candidate, context: "relation_label", query: "")
        XCTAssertEqual(row.badges, ["completes later"])
        XCTAssertEqual(row.symbolName, "checkmark")
        XCTAssertEqual(row.category, .relationLabel)
        XCTAssertNil(completion.candidates.last?.relationSourceEffect)
        let refreshed = completion.replacingCandidatePool(with: completion)
            .reanchored(replacement: CaptureRange(start: 25, end: 25), cursor: 25)
        XCTAssertEqual(
            refreshed.relationCloseAfter?.message,
            "“Build it” is already closed · “Some report” won't close by itself"
        )

        let span = try JSONDecoder().decode(
            CaptureSpan.self,
            from: Data(#"{"kind":"relation_label","start":22,"end":35,"closes_after":true}"#.utf8)
        )
        XCTAssertTrue(span.closesAfter)
        XCTAssertEqual(captureSemanticCategory(forSpan: span), .relationLabel)
    }

    func testPreviewKeepsTheSentenceBesideItsLink() throws {
        let message = "✓ Completes “Some report” when “Build v2” is done · it replaced “Build”"
        let result = try capture([
            "relation_updates": [
                ["label": "closed after", "close_after_message": message],
                ["label": "see"],
            ]
        ])
        let rows = CaptureRelationshipPresentation(capture: result).rows
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(
            rows.dropFirst().first, CaptureRelationshipRow(text: message, usesMutedTint: true))
        XCTAssertNil(result.closeAfter)
    }

    func testOneBatchNoticeKeepsBobsClosedAndHeldCopy() throws {
        let reason = "“Check” stays open: it is in today's plan"
        let message = "✓ Build · also closed “Read” · \(reason)"
        let result = try capture([
            "captures": [item, item],
            "close_after": [
                "closed": [["title": "Read"]],
                "held": [["reason": "planned_today", "message": reason]],
                "message": message,
            ],
        ])
        XCTAssertEqual(result.closeAfter?.message, message)
        XCTAssertEqual(result.normalizedCaptures.count, 2)
        XCTAssertTrue(result.normalizedCaptures.allSatisfy { $0.closeAfter == nil })

        let cancelled = "“Some report” was waiting for this · still open"
        let held = try capture([
            "close_after": [
                "closed": [], "held": [["reason": "canceled", "message": cancelled]],
                "message": cancelled,
            ]
        ])
        XCTAssertEqual(held.closeAfter?.message, cancelled)
    }

    func testOlderBobAndMalformedAdditionsLeaveOrdinaryCapturesAlone() throws {
        let result = try capture(["relation_updates": [["label": "see"]]])
        XCTAssertNil(result.closeAfter)
        XCTAssertNil(result.relationUpdates.first?.closeAfterMessage)
        XCTAssertEqual(CaptureRelationshipPresentation(capture: result).rows.count, 1)
        let malformed = try capture(["close_after": ["message": false]])
        XCTAssertNil(malformed.closeAfter)

        let completion = try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data(
                #"""
                {
                  "ok": true, "cursor": 22, "context": "relation_label",
                  "replacement": {"start": 22, "end": 22},
                  "candidates": [{"label": "see", "replacement": "|see"}]
                }
                """#.utf8)
        )
        XCTAssertNil(completion.relationCloseAfter)
        XCTAssertEqual(completion.candidates.first?.closesAfter, false)
    }

    private var item: [String: Any] {
        [
            "ok": true, "dry_run": true, "routed": false,
            "route_label": "tasks", "relative_target": "tasks.md", "target": "/vault/tasks.md",
            "text": "Build", "task_line": "- [ ] #task Build", "kind": "task",
            "created": "2026-12-27", "placement": "updated",
        ]
    }

    private func capture(_ fields: [String: Any]) throws -> CaptureCommandSuccess {
        let json = item.merging(fields) { _, new in new }
        return try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
