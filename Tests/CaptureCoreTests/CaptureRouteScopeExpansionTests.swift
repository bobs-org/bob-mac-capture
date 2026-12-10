import Foundation
import XCTest

@testable import CaptureCore

/// Route-scope (`@<digit>`) `auto_apply` plans and accelerator emphasis.
/// Fixtures (`Tests/Fixtures/route-scope-expand-*.json`) come from a real
/// Bob with `route_scope_expand: unique` through
/// `Scripts/generate-route-scope-fixtures.sh`; the Mac applies Bob's bytes
/// and never decides uniqueness itself.
final class CaptureRouteScopeExpansionTests: XCTestCase {
    // MARK: - Allowlist

    func testScopedRouteResponsesAreAdmittedAndBareRouteIsNot() throws {
        let album = try completion("route-scope-expand-complete-album-z.json")
        XCTAssertTrue(CaptureTypeExpansionContext.admits(album))
        XCTAssertTrue(
            CaptureTypeExpansionContext.isRouteScope(
                try completion("route-scope-expand-complete-notebook-py.json"))
        )
        // A bare `@` menu carries no `route_scope`, so it never expands even
        // when a malformed reply sends `auto_apply`.
        let bare = try decodeCompletionJSON(
            """
            {"ok":true,"schema_version":1,"grammar":48,"cursor":2,
             "replacement":{"start":1,"end":2},"context":"route",
             "auto_apply":{"index":0,"peel":{"text":"","cursor_after":1}},
             "candidates":[{"replacement":"dev","route":"dev","kind":"project"}]}
            """
        )
        XCTAssertFalse(CaptureTypeExpansionContext.admits(bare))
        XCTAssertNil(CaptureTypeExpansionPlan.make(draft: "@d", response: bare))
        // `route_scope` before grammar 46 is not a scope this client knows.
        let oldGrammar = try decodeCompletionJSON(
            """
            {"ok":true,"schema_version":1,"grammar":45,"cursor":3,
             "replacement":{"start":1,"end":3},"context":"route",
             "route_scope":{"key":"1","kind":"album","label":"Albums"},
             "auto_apply":{"index":0,"peel":{"text":"1","cursor_after":2}},
             "candidates":[{"replacement":"zettel/","route":"zettel/","kind":"record"}]}
            """
        )
        XCTAssertFalse(CaptureTypeExpansionContext.admits(oldGrammar))
        XCTAssertNil(CaptureTypeExpansionPlan.make(draft: "@1z", response: oldGrammar))
        // The type allowlist itself stays Bob's three fields.
        XCTAssertFalse(CaptureTypeExpansionContext.contains("route"))
    }

    func testMenusWithoutAutoApplyNeverPlan() throws {
        for (draft, name) in [
            ("@1", "route-scope-expand-complete-album-bare.json"),
            ("@1s", "route-scope-expand-complete-album-s.json"),
            ("@2p", "route-scope-expand-complete-notebook-p.json"),
            ("@2vim", "route-scope-expand-complete-notebook-vim.json"),
            ("@3", "route-scope-expand-complete-prose-bare.json"),
        ] {
            let response = try completion(name)
            XCTAssertNil(response.autoApply, draft)
            XCTAssertNil(CaptureTypeExpansionPlan.make(draft: draft, response: response), draft)
        }
    }

    // MARK: - Plans

    func testAlbumPlanKeepsCaretAfterSlashAndContinuesIntoTheRecordMenu() throws {
        let response = try completion("route-scope-expand-complete-album-z.json")
        let plan = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: "@1z", response: response))
        XCTAssertEqual(plan.expandedDraft, "@sase_blog_zettel/")
        XCTAssertEqual(plan.caretUTF8, 18)
        XCTAssertEqual(plan.caretUTF16, 18)
        XCTAssertEqual(plan.replacementUTF16, NSRange(location: 1, length: 2))
        XCTAssertEqual(plan.appliedSpanUTF16, NSRange(location: 1, length: 17))
        XCTAssertEqual(plan.peelText, "1")
        XCTAssertEqual(plan.peeledDraft, "@1")
        XCTAssertEqual(plan.peelCaretUTF16, 2)
        XCTAssertEqual(plan.context, "route")
        XCTAssertEqual(plan.routeScope?.kind, "album")
        XCTAssertEqual(plan.continuation?.cursor, 18)
        XCTAssertNil(plan.lead)
        XCTAssertNil(plan.overtype)
        XCTAssertEqual(plan.absorbableOvertype, "")
    }

    func testTrailingAlbumPlanUsesBobOffsets() throws {
        let response = try completion("route-scope-expand-complete-trailing-album.json")
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(draft: "Title @1sa", response: response))
        XCTAssertEqual(plan.expandedDraft, "Title @sase_blog_zettel/")
        XCTAssertEqual(plan.caretUTF16, 24)
        XCTAssertEqual(plan.peeledDraft, "Title @1s")
        XCTAssertEqual(plan.peelCaretUTF16, 9)
        XCTAssertEqual(plan.continuation?.cursor, 24)
    }

    func testNotebookPlanAbsorbsBobsOvertypeAndOpensNoMenu() throws {
        let response = try completion("route-scope-expand-complete-notebook-py.json")
        let plan = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: "@2py", response: response))
        XCTAssertEqual(plan.expandedDraft, "@python")
        XCTAssertEqual(plan.caretUTF16, 7)
        XCTAssertEqual(plan.peeledDraft, "@2p")
        XCTAssertEqual(plan.peelCaretUTF16, 3)
        XCTAssertEqual(plan.routeScope?.kind, "notebook")
        XCTAssertNil(plan.continuation)
        XCTAssertEqual(plan.overtype, "thon")
        XCTAssertEqual(plan.absorbableOvertype, "thon")
    }

    func testProsePlanContinuesIntoTheSectionMenu() throws {
        let response = try completion("route-scope-expand-complete-prose-s.json")
        let plan = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: "@3s", response: response))
        XCTAssertEqual(plan.expandedDraft, "@sase_blog_contents#")
        XCTAssertEqual(plan.caretUTF16, 20)
        XCTAssertEqual(plan.peeledDraft, "@3")
        XCTAssertEqual(plan.continuation?.cursor, 20)
        XCTAssertEqual(plan.absorbableOvertype, "")

        let longer = try completion("route-scope-expand-complete-prose-sa.json")
        let peelsToUnique = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(draft: "@3sa", response: longer))
        XCTAssertEqual(peelsToUnique.peeledDraft, "@3s")
        XCTAssertEqual(peelsToUnique.peelCaretUTF16, 3)
    }

    func testOvertypeEligibilityIsRowHasNoContinuationNotKind() throws {
        // A continuation always wins: its menu filters the next letters.
        let continued = try decodeCompletionJSON(
            """
            {"ok":true,"schema_version":1,"grammar":48,"cursor":3,
             "replacement":{"start":1,"end":3},"context":"route",
             "route_scope":{"key":"1","kind":"album","label":"Albums"},
             "auto_apply":{"index":0,"peel":{"text":"1","cursor_after":2},"overtype":"ettel"},
             "candidates":[{"replacement":"zettel/","route":"zettel/","kind":"record",
               "continuation":{"cursor":8,"next_missing_field":false}}]}
            """
        )
        let album = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: "@1z", response: continued))
        XCTAssertEqual(album.overtype, "ettel")
        XCTAssertEqual(album.absorbableOvertype, "")
        // A future continuation-less kind absorbs whatever Bob sent, segment
        // matches included; no kind table gates it.
        let leaf = try decodeCompletionJSON(
            """
            {"ok":true,"schema_version":1,"grammar":48,"cursor":5,
             "replacement":{"start":1,"end":5},"context":"route",
             "route_scope":{"key":"4","kind":"leaf","label":"Leaf projects"},
             "auto_apply":{"index":0,"peel":{"text":"4mo","cursor_after":4},"overtype":"itor"},
             "candidates":[{"replacement":"sase_monitor","route":"sase_monitor",
               "kind":"project","match_kind":"segment"}]}
            """
        )
        let home = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: "@4mon", response: leaf))
        XCTAssertEqual(home.expandedDraft, "@sase_monitor")
        XCTAssertNil(home.continuation)
        XCTAssertEqual(home.absorbableOvertype, "itor")
    }

    func testScopedRowsNeverCarryALead() throws {
        let response = try decodeCompletionJSON(
            """
            {"ok":true,"schema_version":1,"grammar":48,"cursor":4,
             "replacement":{"start":1,"end":4},"context":"route",
             "route_scope":{"key":"2","kind":"notebook","label":"Notebooks"},
             "auto_apply":{"index":0,"peel":{"text":"2p","cursor_after":3},"overtype":"thon"},
             "candidates":[{"replacement":"python","route":"python","kind":"notebook",
               "lead":{"text":"Write","insertion":"Write ","insert_at":7,"cursor_after":13}}]}
            """
        )
        XCTAssertNotNil(response.candidates[0].lead)
        let plan = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: "@2py", response: response))
        XCTAssertNil(plan.lead)
    }

    func testTypeFieldPlansKeepTheirBehavior() throws {
        let response = try completion("task-type-complete-auto-apply-start.json")
        let plan = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: "=b", response: response))
        XCTAssertNil(plan.routeScope)
        XCTAssertNil(plan.continuation)
        XCTAssertEqual(plan.absorbableOvertype, plan.overtype ?? "")

        let hash = try completion("task-type-complete-auto-apply-leading.json")
        let hashPlan = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: "#b", response: hash))
        XCTAssertNil(hashPlan.routeScope)
        XCTAssertEqual(hashPlan.absorbableOvertype, "")
    }

    // MARK: - Accelerators

    func testScopeKeyRangeBeginsAtTheStemOrTheFirstMatchingSegment() {
        XCTAssertEqual(routeScopeKeyRange(in: "sase_blog_zettel", key: "b"), 5..<6)
        XCTAssertEqual(routeScopeKeyRange(in: "sase_blog_zettel", key: "Z"), 10..<11)
        XCTAssertEqual(routeScopeKeyRange(in: "sase_blog_zettel", key: "sa"), 0..<2)
        XCTAssertEqual(routeScopeKeyRange(in: "subscriptions", key: "su"), 0..<2)
        XCTAssertEqual(routeScopeKeyRange(in: "vim_plugins", key: "pl"), 4..<6)
        XCTAssertEqual(routeScopeKeyRange(in: "my-notes_two", key: "n"), 3..<4)
        // A stem prefix wins over a matching segment.
        XCTAssertEqual(routeScopeKeyRange(in: "sase_sandbox", key: "sa"), 0..<2)
        // Mid-segment text is never emphasized.
        XCTAssertNil(routeScopeKeyRange(in: "sase_blog_zettel", key: "lo"))
        XCTAssertNil(routeScopeKeyRange(in: "vim", key: "vimx"))
        XCTAssertNil(routeScopeKeyRange(in: "vim", key: nil))
        XCTAssertNil(routeScopeKeyRange(in: "vim", key: ""))
    }

    func testScopedRowsLeadWithTheStemAndUnderlineBobsAccelerator() throws {
        let albums = try completion("route-scope-expand-complete-album-bare.json")
        let zettel = completionRowContent(
            for: albums.candidates[0], context: "route", query: "", routeScoped: true)
        XCTAssertEqual(zettel.primaryText, "sase_blog_zettel")
        XCTAssertEqual(zettel.secondaryText, "New zettel · 1 · Zettel · body")
        XCTAssertEqual(albums.candidates[0].accelerator, "b")
        XCTAssertEqual(zettel.acceleratorRange, 5..<6)
        let subscriptions = completionRowContent(
            for: albums.candidates[1], context: "route", query: "", routeScoped: true)
        XCTAssertEqual(subscriptions.primaryText, "subscriptions")
        XCTAssertEqual(subscriptions.acceleratorRange, 0..<2)

        let notebooks = try completion("route-scope-expand-complete-notebook-p.json")
        let python = completionRowContent(
            for: notebooks.candidates[0], context: "route", query: "p", routeScoped: true)
        XCTAssertEqual(python.primaryText, "python")
        XCTAssertEqual(python.secondaryText, "Python · body")
        XCTAssertEqual(python.badges, ["Notebook"])
        XCTAssertEqual(python.primaryMatchRange, 0..<1)
        XCTAssertEqual(python.acceleratorRange, 0..<2)
        let plugins = completionRowContent(
            for: notebooks.candidates[1], context: "route", query: "p", routeScoped: true)
        XCTAssertEqual(plugins.primaryText, "vim_plugins")
        // The query emphasis follows Bob's segment match, not a substring.
        XCTAssertEqual(plugins.primaryMatchRange, 4..<5)
        XCTAssertEqual(plugins.acceleratorRange, 4..<6)

        let prose = try completion("route-scope-expand-complete-prose-bare.json")
        let contents = completionRowContent(
            for: prose.candidates[0], context: "route", query: "", routeScoped: true)
        XCTAssertEqual(contents.primaryText, "sase_blog_contents")
        XCTAssertEqual(contents.secondaryText, "sase_blog_contents.md")
        XCTAssertEqual(contents.badges, ["Prose"])
        XCTAssertEqual(contents.acceleratorRange, 0..<1)
    }

    func testExactButAmbiguousRowHasNoAccelerator() throws {
        let response = try completion("route-scope-expand-complete-notebook-vim.json")
        let vim = completionRowContent(
            for: response.candidates[0], context: "route", query: "vim", routeScoped: true)
        XCTAssertEqual(response.candidates[0].matchKind, "exact")
        XCTAssertEqual(vim.primaryText, "vim")
        XCTAssertNil(vim.acceleratorRange)
        XCTAssertEqual(vim.primaryMatchRange, 0..<3)
    }

    func testUnscopedRouteRowsKeepTheirPresentation() throws {
        let albums = try completion("route-scope-expand-complete-album-bare.json")
        let zettel = completionRowContent(
            for: albums.candidates[0], context: "route", query: "")
        XCTAssertEqual(zettel.primaryText, "New zettel · 1")
        XCTAssertEqual(zettel.secondaryText, "Zettel · body")
    }

    // MARK: - Helpers

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
        return try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: Data(contentsOf: url))
    }

    private func decodeCompletionJSON(_ json: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(CaptureCompletionResponse.self, from: Data(json.utf8))
    }
}
