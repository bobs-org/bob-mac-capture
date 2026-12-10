import XCTest

@testable import CaptureCore

/// Route-scope (`@<digit>`) wire and presentation coverage. Fixtures
/// (`Tests/Fixtures/route-scope-*.json`) come from a real Bob through
/// `Scripts/generate-route-scope-fixtures.sh`; see
/// `route-scope-fixtures-README.md` for the vault and config.
final class CaptureRouteScopeTests: XCTestCase {
    private func fixtureText(_ name: String) throws -> String {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        return try String(contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8)
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data(try fixtureText(name).utf8)
        )
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(CaptureParseResponse.self, from: Data(try fixtureText(name).utf8))
    }

    private func decodeCompletionJSON(_ json: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(CaptureCompletionResponse.self, from: Data(json.utf8))
    }

    // MARK: - Grammar gate

    func testGrammarGateAdmitsRouteScopesFromRevision46() {
        XCTAssertEqual(CaptureGrammarGate.routeScopeRevision, 46)
        XCTAssertFalse(CaptureGrammarGate.supportsRouteScopes(nil))
        XCTAssertFalse(CaptureGrammarGate.supportsRouteScopes(45))
        XCTAssertTrue(CaptureGrammarGate.supportsRouteScopes(46))
        XCTAssertTrue(CaptureGrammarGate.supportsRouteScopes(48))
    }

    // MARK: - Parse spans

    func testScopedParseReportsRouteScopeSpanAndRouteNeed() throws {
        let bare = try parse("route-scope-parse-album-bare.json")
        XCTAssertEqual(bare.grammar, 48)
        XCTAssertEqual(bare.needs, ["route"])
        XCTAssertEqual(bare.spans.map(\.kind), ["route_scope"])
        XCTAssertEqual(bare.spans.first?.start, 0)
        XCTAssertEqual(bare.spans.first?.end, 2)

        let trailing = try parse("route-scope-parse-trailing-album.json")
        let span = try XCTUnwrap(trailing.spans.first { $0.kind == "route_scope" })
        XCTAssertEqual(span.start, 6)
        XCTAssertEqual(span.end, 10)
    }

    func testUnconfiguredDigitParsesAsOrdinaryRoute() throws {
        let unconfigured = try parse("route-scope-parse-unconfigured.json")
        XCTAssertFalse(unconfigured.spans.contains { $0.kind == "route_scope" })
        XCTAssertEqual(unconfigured.spans.first?.kind, "route")
        XCTAssertEqual(unconfigured.route, "1")
    }

    func testRouteScopeSpanPaintsAsRoute() {
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "route_scope"), .route)
    }

    // MARK: - Completion decoding

    func testAlbumScopeDecodesRouteScopeAndRecordContinuations() throws {
        let response = try completion("route-scope-complete-album-bare.json")
        XCTAssertEqual(response.context, "route")
        XCTAssertEqual(
            response.routeScope,
            CaptureCompletionRouteScope(key: "1", kind: "album", label: "Albums")
        )
        XCTAssertEqual(response.replacement, CaptureRange(start: 1, end: 2))
        XCTAssertEqual(response.candidates.map(\.route), ["sase_blog_zettel/", "subscriptions/"])
        let zettel = try XCTUnwrap(response.candidates.first)
        XCTAssertEqual(zettel.kind, "record")
        // Scoped album rows insert `dir/` with no trailing space and ask
        // for the record menu right after the slash.
        XCTAssertEqual(zettel.replacement, "sase_blog_zettel/")
        XCTAssertEqual(
            zettel.recordContinuation,
            CaptureRecordContinuation(cursor: 18, nextMissingField: false)
        )
    }

    func testProseScopeDecodesUnknownRouteKindAndSectionContinuation() throws {
        let response = try completion("route-scope-complete-prose-s.json")
        XCTAssertEqual(response.routeScope?.kind, "prose")
        XCTAssertEqual(response.routeScope?.label, "Prose notes")
        let row = try XCTUnwrap(response.candidates.first)
        XCTAssertEqual(row.kind, "prose")
        XCTAssertEqual(row.matchKind, "prefix")
        XCTAssertEqual(row.replacement, "sase_blog_contents#")
        XCTAssertEqual(
            row.recordContinuation,
            CaptureRecordContinuation(cursor: 20, nextMissingField: false)
        )
    }

    func testNotebookScopeRowsCarryNoContinuation() throws {
        let response = try completion("route-scope-complete-notebook-py.json")
        XCTAssertEqual(response.routeScope?.label, "Notebooks")
        let row = try XCTUnwrap(response.candidates.first)
        XCTAssertEqual(row.kind, "notebook")
        XCTAssertEqual(row.replacement, "python")
        XCTAssertNil(row.recordContinuation)
    }

    func testEmptyScopeDecodesZeroRowsWithHeader() throws {
        let response = try completion("route-scope-complete-album-empty.json")
        XCTAssertTrue(response.candidates.isEmpty)
        XCTAssertTrue(response.opensWithoutSelection)
        XCTAssertEqual(response.query, "q")
        XCTAssertEqual(response.routeScope?.key, "1")
    }

    func testOlderAndMalformedRouteScopeDecodeAsNil() throws {
        let older = try decodeCompletionJSON(
            #"{"ok":true,"cursor":2,"replacement":{"start":1,"end":2},"context":"route","candidates":[]}"#
        )
        XCTAssertNil(older.routeScope)
        let malformed = try decodeCompletionJSON(
            #"{"ok":true,"grammar":48,"cursor":2,"replacement":{"start":1,"end":2},"#
                + #""context":"route","candidates":[],"route_scope":5}"#
        )
        XCTAssertNil(malformed.routeScope)
        let labelless = try decodeCompletionJSON(
            #"{"ok":true,"grammar":48,"cursor":2,"replacement":{"start":1,"end":2},"#
                + #""context":"route","candidates":[],"route_scope":{"key":"4","kind":"future"}}"#
        )
        XCTAssertEqual(
            labelless.routeScope,
            CaptureCompletionRouteScope(key: "4", kind: "future", label: "")
        )
    }

    func testCandidatePoolAndReanchorKeepRouteScope() throws {
        let response = try completion("route-scope-complete-album-bare.json")
        XCTAssertEqual(
            response.reanchored(replacement: CaptureRange(start: 1, end: 2), cursor: 2).routeScope,
            response.routeScope
        )
        XCTAssertEqual(
            response.replacingCandidatePool(with: response).routeScope,
            response.routeScope
        )
    }

    // MARK: - Presentation

    func testScopedMenuPresentsBobLabelAsKindHeader() throws {
        let presentation = try XCTUnwrap(
            CaptureRouteScopeMenuPresentation(
                response: try completion("route-scope-complete-album-bare.json")
            )
        )
        XCTAssertEqual(presentation.title, "Albums")
        XCTAssertEqual(presentation.kind, "album")
        XCTAssertEqual(presentation.key, "1")
        XCTAssertEqual(presentation.rowCount, 2)
        XCTAssertFalse(presentation.isEmpty)
        XCTAssertNil(presentation.emptyStateText)
        XCTAssertEqual(presentation.accessibilityLabel, "Albums menu, 2 results")
    }

    func testEmptyScopeNamesTheQuery() throws {
        let presentation = try XCTUnwrap(
            CaptureRouteScopeMenuPresentation(
                response: try completion("route-scope-complete-album-empty.json")
            )
        )
        XCTAssertTrue(presentation.isEmpty)
        XCTAssertEqual(presentation.emptyStateText, "No albums match “q”")
        XCTAssertEqual(presentation.accessibilityLabel, "Albums menu, No albums match “q”")
    }

    func testEmptyDomainAndLabellessScopeFallBack() throws {
        let emptyDomain = try decodeCompletionJSON(
            #"{"ok":true,"grammar":48,"cursor":2,"replacement":{"start":1,"end":2},"#
                + #""context":"route","candidates":[],"query":"","#
                + #""route_scope":{"key":"3","kind":"prose","label":"Prose notes"}}"#
        )
        XCTAssertEqual(
            CaptureRouteScopeMenuPresentation(response: emptyDomain)?.emptyStateText,
            "No prose notes in this vault"
        )
        let labelless = try decodeCompletionJSON(
            #"{"ok":true,"grammar":48,"cursor":2,"replacement":{"start":1,"end":2},"#
                + #""context":"route","candidates":[],"route_scope":{"key":"4","kind":"future"}}"#
        )
        XCTAssertEqual(CaptureRouteScopeMenuPresentation(response: labelless)?.title, "@4")
    }

    func testPresentationIsGatedOnGrammarAndRouteContext() throws {
        let scope = CaptureCompletionRouteScope(key: "1", kind: "album", label: "Albums")
        func response(grammar: Int?, context: String?) -> CaptureCompletionResponse {
            CaptureCompletionResponse(
                ok: true,
                grammar: grammar,
                cursor: 2,
                replacement: CaptureRange(start: 1, end: 2),
                context: context,
                candidates: [],
                routeScope: scope
            )
        }
        func presentation(
            _ grammar: Int?,
            _ context: String
        ) -> CaptureRouteScopeMenuPresentation? {
            let scoped = response(grammar: grammar, context: context)
            return CaptureRouteScopeMenuPresentation(response: scoped)
        }
        XCTAssertNotNil(presentation(46, "route"))
        XCTAssertNil(presentation(45, "route"))
        XCTAssertNil(presentation(nil, "route"))
        XCTAssertNil(presentation(48, "section"))
        let unscoped = try completion("route-scope-complete-prose-accepted.json")
        XCTAssertNil(CaptureRouteScopeMenuPresentation(response: unscoped))
    }

    func testProseRowsShowDocumentIconAndProseBadge() throws {
        let response = try completion("route-scope-complete-prose-s.json")
        let row = try XCTUnwrap(response.candidates.first)
        let content = completionRowContent(for: row, context: response.context, query: "s")
        XCTAssertEqual(content.category, .route)
        XCTAssertEqual(content.symbolName, "doc.richtext")
        XCTAssertEqual(content.primaryText, "sase_blog_contents")
        XCTAssertEqual(content.badges, ["Prose"])
        XCTAssertEqual(
            content.accessibilityHint,
            "Sets the prose note destination, then lists its sections."
        )
    }

    func testScopedNotebookAndAlbumRowsKeepTheirRouteRendering() throws {
        let notebook = try XCTUnwrap(
            try completion("route-scope-complete-notebook-py.json").candidates.first
        )
        let notebookContent = completionRowContent(for: notebook, context: "route", query: "py")
        XCTAssertEqual(notebookContent.symbolName, "book.closed")
        XCTAssertEqual(notebookContent.badges, ["Notebook"])

        let album = try XCTUnwrap(
            try completion("route-scope-complete-album-z.json").candidates.first
        )
        let albumContent = completionRowContent(for: album, context: "route", query: "z")
        XCTAssertEqual(albumContent.symbolName, "signpost.right")
        XCTAssertEqual(albumContent.primaryText, "New zettel · 1")
        XCTAssertEqual(albumContent.badges, ["record"])
    }
}
