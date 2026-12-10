import Foundation
import XCTest

@testable import CaptureCore

/// Unique-prefix `auto_apply` decode and the client-side plan that applies
/// Bob's row and peel verbatim. Fixtures come from
/// `Scripts/generate-task-type-fixtures.sh` (types BUILD, FIX, FIXUP, PREFIX,
/// DEEP WORK, WRITE).
final class CaptureTypeExpansionTests: XCTestCase {
    // MARK: - Decode

    func testAutoApplyAndAcceleratorDecode() throws {
        let response = try decodeCompletion(
            """
            {"ok":true,"schema_version":1,"cursor":2,
             "replacement":{"start":0,"end":2},"context":"task_type",
             "auto_apply":{"index":0,"peel":{"text":"#","cursor_after":1},"overtype":null},
             "candidates":[{"replacement":"#fix ","cursor_after":5,"accelerator":"f",
               "name":"FIX"}]}
            """
        )
        XCTAssertEqual(
            response.autoApply,
            CaptureCompletionAutoApply(
                index: 0,
                peel: .init(text: "#", cursorAfter: 1),
                overtype: nil
            )
        )
        XCTAssertEqual(response.candidates.first?.accelerator, "f")
    }

    func testOlderBobOmitsAutoApplyAndAccelerator() throws {
        let response = try decodeCompletion(
            """
            {"ok":true,"schema_version":1,"cursor":2,
             "replacement":{"start":0,"end":2},"context":"task_type",
             "candidates":[{"replacement":"#fix ","name":"FIX"}]}
            """
        )
        XCTAssertNil(response.autoApply)
        XCTAssertNil(response.candidates.first?.accelerator)
    }

    func testMalformedAutoApplyAndAcceleratorAreIgnored() throws {
        let response = try decodeCompletion(
            """
            {"ok":true,"schema_version":1,"cursor":2,
             "replacement":{"start":0,"end":2},"context":"task_type",
             "auto_apply":{"index":"zero","peel":{"text":"#"}},
             "candidates":[{"replacement":"#fix ","name":"FIX","accelerator":7}]}
            """
        )
        XCTAssertNil(response.autoApply)
        XCTAssertEqual(response.candidates.first?.name, "FIX")
        XCTAssertNil(response.candidates.first?.accelerator)
    }

    func testFixturesDecodeAutoApplyAndAccelerators() throws {
        let leading = try fixture("task-type-complete-auto-apply-leading.json")
        XCTAssertEqual(leading.autoApply?.index, 0)
        XCTAssertEqual(leading.autoApply?.peel, .init(text: "#", cursorAfter: 1))
        XCTAssertNil(leading.autoApply?.overtype)
        XCTAssertEqual(leading.candidates.first?.accelerator, "b")
        XCTAssertEqual(
            completionAcceleratorRange(
                in: leading.candidates.first?.name ?? "",
                accelerator: leading.candidates.first?.accelerator
            ),
            0..<1
        )

        let start = try fixture("task-type-complete-auto-apply-start.json")
        XCTAssertEqual(start.context, "pomodoro_start_name")
        XCTAssertEqual(start.autoApply?.overtype, "uild")
        XCTAssertEqual(start.autoApply?.peel, .init(text: "", cursorAfter: 1))

        // FIX/FIXUP: `#f` and an exact `#fix` stay a menu, and FIX has no
        // accelerator because FIXUP keeps every FIX prefix ambiguous.
        let exact = try fixture("task-type-complete-auto-apply-exact-nested.json")
        XCTAssertNil(exact.autoApply)
        XCTAssertNil(exact.candidates.first(where: { $0.name == "FIX" })?.accelerator)
        XCTAssertEqual(
            exact.candidates.first(where: { $0.name == "FIXUP" })?.accelerator, "fixu")
        XCTAssertEqual(completionAcceleratorRange(in: "FIXUP", accelerator: "fixu"), 0..<4)
        XCTAssertEqual(completionAcceleratorRange(in: "CLEAN", accelerator: "l"), 1..<2)
        XCTAssertEqual(completionAcceleratorRange(in: "CHORE", accelerator: "c"), 0..<1)
        XCTAssertNil(completionAcceleratorRange(in: "FIX", accelerator: nil))
        XCTAssertNil(completionAcceleratorRange(in: "BUILD", accelerator: "x"))
        XCTAssertNil(completionAcceleratorRange(in: "FIXUP", accelerator: "ixup"))
        XCTAssertEqual(TypeExpansionTiming.returnGrace, 0.35)
        XCTAssertNil(try fixture("task-type-complete-leading.json").autoApply)

        // A no-op `=build` gets no auto_apply.
        XCTAssertNil(try fixture("task-type-complete-auto-apply-start-noop.json").autoApply)
    }

    // MARK: - Plan

    func testLeadingHashPlanAddsTheSpaceAndPeelsToTheMarker() throws {
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(
                draft: "#b",
                response: try fixture("task-type-complete-auto-apply-leading.json")
            )
        )
        XCTAssertEqual(plan.expandedDraft, "#build ")
        XCTAssertEqual(plan.caretUTF8, 7)
        XCTAssertEqual(plan.caretUTF16, 7)
        XCTAssertEqual(plan.replacementUTF16, NSRange(location: 0, length: 2))
        XCTAssertEqual(plan.literalCaretUTF16, 2)
        XCTAssertEqual(plan.appliedSpanUTF16, NSRange(location: 0, length: 7))
        XCTAssertEqual(plan.peelText, "#")
        XCTAssertEqual(plan.peeledDraft, "#")
        XCTAssertEqual(plan.peelCaretUTF16, 1)
        XCTAssertEqual(plan.context, "task_type")
        XCTAssertNil(plan.overtype)
    }

    func testTrailingHashPlanAddsNoSpace() throws {
        let draft = "Fix the parser #w"
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(
                draft: draft,
                response: try fixture("task-type-complete-auto-apply-trailing.json")
            )
        )
        XCTAssertEqual(plan.expandedDraft, "Fix the parser #write")
        XCTAssertEqual(plan.peeledDraft, "Fix the parser #")
        XCTAssertEqual(plan.peelCaretUTF8, 16)
    }

    func testNestedPairExpandsOnlyThePrefixThatIsUnique() throws {
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(
                draft: "#fixu",
                response: try fixture("task-type-complete-auto-apply-nested.json")
            )
        )
        XCTAssertEqual(plan.expandedDraft, "#fixup ")
        XCTAssertEqual(plan.peeledDraft, "#fix")
        XCTAssertEqual(plan.peelCaretUTF16, 4)
        XCTAssertNil(
            CaptureTypeExpansionPlan.make(
                draft: "#fix",
                response: try fixture("task-type-complete-auto-apply-exact-nested.json")
            )
        )
    }

    func testStartAndPastPlansKeepCountsAndAddNoSpace() throws {
        let cases: [(String, String, String, String, String)] = [
            ("=b", "task-type-complete-auto-apply-start.json", "=build", "=", "uild"),
            ("=3b", "task-type-complete-auto-apply-start-count.json", "=3build", "=3", "uild"),
            ("=#b", "task-type-complete-auto-apply-start-hashed.json", "=build", "=#", "uild"),
            ("=fixu", "task-type-complete-auto-apply-start-nested.json", "=fixup", "=fix", "p"),
            ("x=b", "task-type-complete-auto-apply-past.json", "x=build", "x=", "uild"),
            ("x=2b", "task-type-complete-auto-apply-past-count.json", "x=2build", "x=2", "uild"),
        ]
        for (draft, name, expanded, peeled, overtype) in cases {
            let plan = try XCTUnwrap(
                CaptureTypeExpansionPlan.make(draft: draft, response: try fixture(name)),
                draft
            )
            XCTAssertEqual(plan.expandedDraft, expanded, draft)
            XCTAssertEqual(plan.caretUTF8, expanded.utf8.count, draft)
            XCTAssertEqual(plan.peeledDraft, peeled, draft)
            XCTAssertEqual(plan.peelCaretUTF8, peeled.utf8.count, draft)
            XCTAssertEqual(plan.overtype, overtype, draft)
        }
    }

    func testPlanRejectsStaleDraftsBadIndexesAndOtherContexts() throws {
        let response = try fixture("task-type-complete-auto-apply-leading.json")
        // Wrong draft: the replacement range is not on this draft's boundaries.
        XCTAssertNil(CaptureTypeExpansionPlan.make(draft: "", response: response))

        let badIndex = try decodeCompletion(
            """
            {"ok":true,"schema_version":1,"cursor":2,
             "replacement":{"start":0,"end":2},"context":"task_type",
             "auto_apply":{"index":3,"peel":{"text":"#","cursor_after":1},"overtype":null},
             "candidates":[{"replacement":"#fix ","cursor_after":5,"name":"FIX"}]}
            """
        )
        XCTAssertNil(CaptureTypeExpansionPlan.make(draft: "#f", response: badIndex))

        let route = try decodeCompletion(
            """
            {"ok":true,"schema_version":1,"cursor":2,
             "replacement":{"start":0,"end":2},"context":"route",
             "auto_apply":{"index":0,"peel":{"text":"@","cursor_after":1}},
             "candidates":[{"replacement":"@dev ","name":"dev"}]}
            """
        )
        XCTAssertNil(CaptureTypeExpansionPlan.make(draft: "@d", response: route))

        let badPeelCaret = try decodeCompletion(
            """
            {"ok":true,"schema_version":1,"cursor":2,
             "replacement":{"start":0,"end":2},"context":"task_type",
             "auto_apply":{"index":0,"peel":{"text":"#","cursor_after":9}},
             "candidates":[{"replacement":"#fix ","cursor_after":5,"name":"FIX"}]}
            """
        )
        XCTAssertNil(CaptureTypeExpansionPlan.make(draft: "#f", response: badPeelCaret))
    }

    func testPlanConvertsNonASCIIOffsetsToUTF16() throws {
        // "é" is two UTF-8 bytes and one UTF-16 unit; "🧰" is four and two.
        let draft = "é 🧰 #f"
        let start = "é 🧰 ".utf8.count
        let response = try decodeCompletion(
            """
            {"ok":true,"schema_version":1,"cursor":\(start + 2),
             "replacement":{"start":\(start),"end":\(start + 2)},"context":"task_type",
             "auto_apply":{"index":0,"peel":{"text":"#","cursor_after":\(start + 1)}},
             "candidates":[{"replacement":"#fix","cursor_after":\(start + 4),"name":"FIX"}]}
            """
        )
        let plan = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: draft, response: response))
        let utf16Start = ("é 🧰 " as NSString).length
        XCTAssertEqual(plan.expandedDraft, "é 🧰 #fix")
        XCTAssertEqual(plan.replacementUTF16, NSRange(location: utf16Start, length: 2))
        XCTAssertEqual(plan.caretUTF16, utf16Start + 4)
        XCTAssertEqual(plan.appliedSpanUTF16, NSRange(location: utf16Start, length: 4))
        XCTAssertEqual(plan.peeledDraft, "é 🧰 #")
        XCTAssertEqual(plan.peelCaretUTF16, utf16Start + 1)
    }

    func testExpansionContextsAreBobsThreeFields() {
        XCTAssertTrue(CaptureTypeExpansionContext.contains("task_type"))
        XCTAssertTrue(CaptureTypeExpansionContext.contains("pomodoro_start_name"))
        XCTAssertTrue(CaptureTypeExpansionContext.contains("pomodoro_past_name"))
        XCTAssertFalse(CaptureTypeExpansionContext.contains("pomodoro_name"))
        XCTAssertFalse(CaptureTypeExpansionContext.contains(nil))
    }

    // MARK: - Helpers

    private func decodeCompletion(_ json: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(CaptureCompletionResponse.self, from: Data(json.utf8))
    }

    private func fixture(_ name: String) throws -> CaptureCompletionResponse {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
        return try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: Data(contentsOf: url))
    }
}
