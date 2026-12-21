import Foundation
import XCTest

@testable import CaptureCore

/// `%o:<tag>` (grammar 50+; current fixtures are grammar 53): span and row
/// decode, the two-part paint categories, Bob-proved tag expansion plans,
/// and the bounded TAGS menu. Fixtures come from a real Bob through
/// `Scripts/generate-task-tag-fixtures.sh` (built-in catalog: agent (a),
/// off, on, hide); the Mac never decides which tag a query names.
final class CaptureTaskTagTests: XCTestCase {
    // MARK: - Grammar gate

    func testGrammarFiftyGatesTheTagFamily() {
        XCTAssertEqual(CaptureGrammarGate.taskTagRevision, 50)
        XCTAssertFalse(CaptureGrammarGate.supportsTaskTags(nil))
        XCTAssertFalse(CaptureGrammarGate.supportsTaskTags(49))
        XCTAssertTrue(CaptureGrammarGate.supportsTaskTags(50))
        XCTAssertTrue(CaptureGrammarGate.supportsTaskTags(51))
        XCTAssertTrue(CaptureGrammarGate.supportsTaskTags(53))
    }

    // MARK: - Parse decode and paint

    func testNamedTagDecodesTwoPartSpansWithHueAndCanonicalTag() throws {
        let parse = try parseFixture("task-tag-parse-agent.json")
        XCTAssertEqual(parse.grammar, 53)
        XCTAssertEqual(parse.needs, [])
        XCTAssertEqual(
            parse.spans,
            [
                CaptureSpan(start: 7, end: 10, kind: "task_tag_sigil"),
                CaptureSpan(start: 10, end: 15, kind: "task_tag", hue: .violet, tag: "#agent"),
            ]
        )
        XCTAssertEqual(captureSemanticCategory(forSpan: parse.spans[0]), .taskTagSigil)
        XCTAssertEqual(captureSemanticCategory(forSpan: parse.spans[1]), .taskTag(.violet))
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_tag_sigil"), .taskTagSigil)
        XCTAssertEqual(captureSemanticCategory(forSpanKind: "task_tag"), .taskTag(nil))
    }

    func testMutedTagsOmitHueAndPaintMutedInk() throws {
        let hide = try parseFixture("task-tag-parse-hide.json")
        XCTAssertEqual(
            hide.spans[1], CaptureSpan(start: 10, end: 14, kind: "task_tag", tag: "#hide"))
        XCTAssertEqual(captureSemanticCategory(forSpan: hide.spans[1]), .taskTag(nil))

        let pair = try parseFixture("task-tag-parse-off-hide.json")
        XCTAssertEqual(
            pair.spans.map(\.kind),
            [
                "task_tag_sigil", "task_tag", "task_tag_sigil", "task_tag",
            ])
        XCTAssertEqual(pair.spans.compactMap(\.tag), ["#off", "#hide"])
        XCTAssertTrue(pair.spans.allSatisfy { $0.hue == nil })
    }

    func testBareTagDirectivesNeedATagAndBarePercentOOffersTheOffRewrite() throws {
        let sigil = try parseFixture("task-tag-parse-sigil.json")
        XCTAssertEqual(sigil.needs, ["task_tag"])
        XCTAssertEqual(sigil.spans, [CaptureSpan(start: 7, end: 10, kind: "task_tag_sigil")])
        XCTAssertTrue(sigil.diagnostics.isEmpty)

        let bare = try parseFixture("task-tag-parse-bare.json")
        XCTAssertEqual(bare.needs, ["task_tag"])
        let diagnostic = try XCTUnwrap(bare.diagnostics.first)
        XCTAssertEqual(diagnostic.code, "incomplete_task_tag")
        XCTAssertEqual(diagnostic.severity, "info")
        XCTAssertEqual(diagnostic.rewrite?.replacement, "%o:off")
        XCTAssertEqual(diagnostic.rewrite?.start, 7)
        XCTAssertEqual(diagnostic.rewrite?.end, 9)
    }

    func testUnknownTagCarriesNoTagAndANearNameRewrite() throws {
        let parse = try parseFixture("task-tag-parse-agnet.json")
        XCTAssertEqual(parse.spans[1], CaptureSpan(start: 10, end: 15, kind: "task_tag"))
        XCTAssertEqual(captureSemanticCategory(forSpan: parse.spans[1]), .taskTag(nil))
        let diagnostic = try XCTUnwrap(parse.diagnostics.first)
        XCTAssertEqual(diagnostic.code, "tag_not_configured")
        XCTAssertEqual(diagnostic.rewrite?.replacement, "%o:agent")
        XCTAssertTrue(try completionFixture("task-tag-complete-agnet.json").candidates.isEmpty)
    }

    func testMalformedOrMissingSpanHueAndTagDecodeAsAbsent() throws {
        let parse = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: Data(
                """
                {"ok":true,"schema_version":1,"grammar":50,"input":"x %o:a","body":"x",
                 "mode":"task","needs":[],"diagnostics":[],
                 "spans":[{"start":2,"end":5,"kind":"task_tag_sigil"},
                          {"start":5,"end":6,"kind":"task_tag","hue":7,"tag":["#a"]}]}
                """.utf8)
        )
        XCTAssertNil(parse.spans[1].hue)
        XCTAssertNil(parse.spans[1].tag)
        XCTAssertEqual(captureSemanticCategory(forSpan: parse.spans[1]), .taskTag(nil))
    }

    // MARK: - Completion decode

    func testTagsMenuRowsDecodeBobsFields() throws {
        let response = try completionFixture("task-tag-complete-sigil.json")
        XCTAssertEqual(response.context, "task_tag")
        XCTAssertEqual(CaptureCompletionContext(rawContext: response.context), .taskTag)
        XCTAssertTrue(response.opensWithoutSelection)
        XCTAssertEqual(response.replacement, CaptureRange(start: 7, end: 10))
        XCTAssertEqual(
            response.candidates.compactMap(\.tag),
            ["#agent", "#off", "#on", "#hide"]
        )
        XCTAssertEqual(
            response.candidates.compactMap(\.name),
            ["agent", "off", "on", "hide"]
        )
        XCTAssertEqual(
            response.candidates.map(\.hue),
            [.violet, nil, .green, nil]
        )
        XCTAssertEqual(
            response.candidates.map(\.accelerator), ["a", "of", nil, "h"])
        let agent = response.candidates[0]
        XCTAssertEqual(agent.summary, "Tag this task #agent")
        XCTAssertEqual(agent.description, "Ask Bob to hand this task to a SASE agent")
        XCTAssertEqual(agent.origin, "builtin")
        XCTAssertEqual(agent.replacement, "%o:agent")
        XCTAssertEqual(agent.cursorAfter, 15)
        XCTAssertEqual(Set(response.candidates.map(\.id)).count, response.candidates.count)
    }

    func testStageOneTagRowInsertsTheSigilAndChainsIntoTheTagsMenu() throws {
        let response = try completionFixture("task-tag-complete-percent.json")
        XCTAssertEqual(response.context, "directive")
        let tag = try XCTUnwrap(response.candidates.first { $0.token == "%o" })
        XCTAssertEqual(tag.name, "Tag")
        XCTAssertEqual(tag.kind, "task_tag")
        XCTAssertEqual(tag.group, "task")
        XCTAssertEqual(tag.replacement, "%o:")
        XCTAssertEqual(tag.cursorAfter, 10)
        XCTAssertEqual(tag.recordContinuation?.cursor, 10)
        XCTAssertFalse(response.candidates.contains { $0.token == "%a" })
        XCTAssertEqual(
            completionRowContent(for: tag, context: "directive", query: "").category,
            .taskTagSigil
        )
        // Accepting the row lands on the draft Bob answers with the TAGS menu.
        let chained = try completionFixture("task-tag-complete-sigil.json")
        XCTAssertEqual(chained.cursor, tag.recordContinuation?.cursor)
        XCTAssertEqual(chained.context, "task_tag")
    }

    func testRewriteAliasTurnsSemicolonIntoTheTagColon() throws {
        let rewrite = try JSONDecoder().decode(
            CaptureRewriteResponse.self,
            from: Data(contentsOf: fixtureURL("task-tag-rewrite-semicolon.json"))
        )
        XCTAssertEqual(rewrite.text, "Review %o:")
        XCTAssertEqual(rewrite.rule, "expand_sigil_alias")
        XCTAssertEqual(
            rewrite.alias, CaptureRewriteAlias(id: "task_tag_colon", key: ";", sigil: ":"))
        // Before the rewrite lands, Bob already answers `%o;` with the menu.
        XCTAssertEqual(
            try completionFixture("task-tag-complete-semicolon.json").context, "task_tag")
    }

    // MARK: - Expansion plans

    func testAcceleratorExpandsTheWholeTagWithoutATrailingSpace() throws {
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(
                draft: "Review %o:a",
                response: try completionFixture("task-tag-complete-a.json")
            )
        )
        XCTAssertEqual(plan.context, "task_tag")
        XCTAssertEqual(plan.expandedDraft, "Review %o:agent")
        XCTAssertEqual(plan.caretUTF8, 15)
        XCTAssertEqual(plan.caretUTF16, 15)
        XCTAssertEqual(plan.replacementUTF16, NSRange(location: 7, length: 4))
        XCTAssertEqual(plan.appliedSpanUTF16, NSRange(location: 7, length: 8))
        XCTAssertEqual(plan.peelText, "%o:")
        XCTAssertEqual(plan.peeledDraft, "Review %o:")
        XCTAssertEqual(plan.peelCaretUTF16, 10)
        XCTAssertEqual(plan.overtype, "gent")
        XCTAssertEqual(plan.absorbableOvertype, "gent")
        XCTAssertNil(plan.lead)
        XCTAssertNil(plan.routeScope)
        XCTAssertNil(plan.continuation)
        XCTAssertFalse(plan.replacementText.hasSuffix(" "))
    }

    func testSegmentAndPrefixProofsExpandWithBobsPeelAndOvertype() throws {
        let cases: [(String, String, String, String, String)] = [
            ("Review %o:of", "task-tag-complete-of.json", "Review %o:off", "Review %o:o", "f"),
            ("Review %o:h", "task-tag-complete-h.json", "Review %o:hide", "Review %o:", "ide"),
        ]
        for (draft, name, expanded, peeled, overtype) in cases {
            let plan = try XCTUnwrap(
                CaptureTypeExpansionPlan.make(draft: draft, response: try completionFixture(name)),
                draft
            )
            XCTAssertEqual(plan.expandedDraft, expanded, draft)
            XCTAssertEqual(plan.caretUTF8, expanded.utf8.count, draft)
            XCTAssertEqual(plan.peeledDraft, peeled, draft)
            XCTAssertEqual(plan.peelCaretUTF8, peeled.utf8.count, draft)
            XCTAssertEqual(plan.absorbableOvertype, overtype, draft)
        }
    }

    func testObsoletePlanQueriesNeverExpand() throws {
        XCTAssertNil(try completionFixture("task-tag-complete-p.json").autoApply)
        XCTAssertTrue(try completionFixture("task-tag-complete-p.json").candidates.isEmpty)
        XCTAssertNil(
            CaptureTypeExpansionPlan.make(
                draft: "Review %o:p",
                response: try completionFixture("task-tag-complete-p.json")
            )
        )
        XCTAssertNil(try completionFixture("task-tag-complete-agent-p.json").autoApply)
        XCTAssertTrue(try completionFixture("task-tag-complete-agent-p.json").candidates.isEmpty)
    }

    func testRetiredRequestTagsTeachTheRecipeWithoutARewrite() throws {
        for (name, message) in [
            (
                "task-tag-parse-agent-plan.json",
                "`#agent_plan` is retired — write `%o:agent %sase: #plan`"
            ),
            (
                "task-tag-parse-agent-research.json",
                "`#agent_research` is retired — write `%o:agent %sase: #research_swarm`"
            ),
        ] {
            let parse = try parseFixture(name)
            XCTAssertEqual(parse.grammar, 53, name)
            let diagnostic = try XCTUnwrap(parse.diagnostics.first, name)
            XCTAssertEqual(diagnostic.code, "retired_agent_tag", name)
            XCTAssertEqual(diagnostic.severity, "error", name)
            XCTAssertEqual(diagnostic.message, message, name)
            XCTAssertNil(diagnostic.rewrite, name)
            XCTAssertNil(parse.spans.last?.tag, name)
        }
        XCTAssertTrue(try completionFixture("task-tag-complete-agent-plan.json").candidates.isEmpty)
        XCTAssertTrue(
            try completionFixture("task-tag-complete-agent-research.json").candidates.isEmpty)
        XCTAssertNil(try completionFixture("task-tag-complete-agent-plan.json").autoApply)
        XCTAssertNil(try completionFixture("task-tag-complete-agent-research.json").autoApply)
    }

    func testTaughtRecipeReplacementStillPreviewsTheSaseBlock() throws {
        let parse = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: Data(
                contentsOf: fixtureURL("sase-block/parse-agent.json"))
        )
        XCTAssertEqual(parse.input, "@work+preview %o:agent %sase: #plan")
        let grammar = try XCTUnwrap(parse.grammar)
        XCTAssertTrue(CaptureGrammarGate.supportsSaseBlocks(grammar))
        XCTAssertGreaterThanOrEqual(grammar, CaptureGrammarGate.saseBlockRevision)
        XCTAssertEqual(parse.spans.compactMap(\.tag), ["#agent"])
        XCTAssertFalse(parse.diagnostics.contains { $0.code == "retired_agent_tag" })
        XCTAssertFalse(SasePayload.all(in: parse).isEmpty)
    }

    func testGrammarFiftyCatalogStillDecodesWithoutASwiftPolicy() throws {
        let response = try completionFixture("task-tag-grammar-50/task-tag-complete-sigil.json")
        XCTAssertEqual(response.grammar, 50)
        XCTAssertTrue(CaptureGrammarGate.supportsTaskTags(response.grammar))
        XCTAssertEqual(
            response.candidates.compactMap(\.tag),
            ["#agent", "#agent_plan", "#agent_research", "#off", "#on", "#hide"]
        )
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(
                draft: "Review %o:p",
                response: try completionFixture("task-tag-grammar-50/task-tag-complete-p.json")
            )
        )
        XCTAssertEqual(plan.expandedDraft, "Review %o:agent_plan")
        let presentation = try XCTUnwrap(
            CaptureTaskTagMenuPresentation(response: response, selectedIndex: nil)
        )
        XCTAssertEqual(
            presentation.rows.map(\.tag),
            ["#agent", "#agent_plan", "#agent_research", "#off", "#on", "#hide"]
        )
    }

    func testExactAmbiguousAndDisabledQueriesStayMenus() throws {
        // An exact name (`agent`) is never auto-applied, and nothing is
        // preselected so Return submits.
        let exact = try completionFixture("task-tag-complete-agent.json")
        XCTAssertNil(exact.autoApply)
        XCTAssertTrue(exact.opensWithoutSelection)
        XCTAssertNil(CaptureTypeExpansionPlan.make(draft: "Review %o:agent", response: exact))
        XCTAssertNil(try completionFixture("task-tag-complete-o.json").autoApply)
        XCTAssertNil(try completionFixture("task-tag-complete-agent-underscore.json").autoApply)
        XCTAssertTrue(
            try completionFixture("task-tag-complete-agent-underscore.json").candidates.isEmpty)
        // An agent-signed capture disables the agent rows; Bob never offers
        // a disabled target.
        let signed = try completionFixture("task-tag-complete-agent-signed-a.json")
        XCTAssertNil(signed.autoApply)
        XCTAssertTrue(signed.candidates.allSatisfy(CaptureCompletionMenu.isDisabled))
        XCTAssertTrue(signed.candidates.allSatisfy { $0.replacement.isEmpty })
    }

    func testTagOvertypeAbsorbsUnderscoresLikeLetters() throws {
        let response = try decodeCompletionJSON(
            """
            {"ok":true,"schema_version":1,"grammar":50,"cursor":6,
             "replacement":{"start":2,"end":6},"context":"task_tag","query":"f",
             "auto_apply":{"index":0,"peel":{"text":"%o:","cursor_after":5},"overtype":"oo_bar"},
             "candidates":[{"tag":"#foo_bar","name":"foo_bar","replacement":"%o:foo_bar",
               "cursor_after":12,"accelerator":"f","origin":"config"}]}
            """
        )
        let plan = try XCTUnwrap(CaptureTypeExpansionPlan.make(draft: "x %o:f", response: response))
        XCTAssertEqual(plan.expandedDraft, "x %o:foo_bar")
        XCTAssertEqual(plan.absorbableOvertype, "oo_bar")
    }

    func testOlderGrammarNeverAdmitsTheTagContext() throws {
        let raw = try String(contentsOf: fixtureURL("task-tag-complete-a.json"), encoding: .utf8)
        XCTAssertTrue(raw.contains("\"grammar\":53"))
        let older = try decodeCompletionJSON(
            raw.replacingOccurrences(of: "\"grammar\":53", with: "\"grammar\":49"))
        XCTAssertFalse(CaptureTypeExpansionContext.isTaskTag(older))
        XCTAssertFalse(CaptureTypeExpansionContext.admits(older))
        XCTAssertNil(CaptureTypeExpansionPlan.make(draft: "Review %o:a", response: older))
        XCTAssertNil(CaptureTaskTagMenuPresentation(response: older, selectedIndex: nil))
        // The generic list still renders Bob's rows for such a reply.
        XCTAssertEqual(
            completionRowContent(for: older.candidates[0], context: older.context, query: "a")
                .primaryText,
            "#agent"
        )

        let current = try completionFixture("task-tag-complete-a.json")
        XCTAssertTrue(CaptureTypeExpansionContext.isTaskTag(current))
        XCTAssertTrue(CaptureTypeExpansionContext.admits(current))
        XCTAssertFalse(CaptureTypeExpansionContext.contains("task_tag"))
    }

    // MARK: - TAGS menu presentation

    func testMenuRowsShowHueTintedTagsSummariesAndBoundaryUnderlines() throws {
        let presentation = try XCTUnwrap(
            CaptureTaskTagMenuPresentation(
                response: try completionFixture("task-tag-complete-sigil.json"),
                selectedIndex: nil
            )
        )
        XCTAssertEqual(presentation.title, "TAGS")
        XCTAssertNil(presentation.headerCaption)
        XCTAssertEqual(presentation.footer, CaptureCompletionMenu.unselectedFooterHint)
        XCTAssertEqual(presentation.listAccessibilityLabel, "Tag suggestions, 4 results")
        let rows = presentation.rows
        XCTAssertEqual(
            rows.map(\.tag),
            [
                "#agent", "#off", "#on", "#hide",
            ])
        XCTAssertEqual(rows[0].secondaryText, "Tag this task #agent")
        XCTAssertEqual(rows[0].hue, .violet)
        XCTAssertEqual(rows[2].hue, .green)
        XCTAssertNil(rows[1].hue)
        XCTAssertTrue(rows.allSatisfy { !$0.isDisabled && !$0.isPersonal })
        // `#` is offset 0: `a` starts `agent`; `of` starts `off`.
        XCTAssertEqual(rows[0].acceleratorRange, 1..<2)
        XCTAssertEqual(rows[1].acceleratorRange, 1..<3)
        XCTAssertNil(rows[2].acceleratorRange)
        XCTAssertEqual(rows[3].acceleratorRange, 1..<2)
        XCTAssertTrue(rows[0].accessibilityLabel.hasPrefix("Tag #agent, violet"))
        XCTAssertTrue(rows[0].accessibilityLabel.contains("type a to expand"))

        let selected = try XCTUnwrap(
            CaptureTaskTagMenuPresentation(
                response: try completionFixture("task-tag-complete-sigil.json"),
                selectedIndex: 1
            )
        )
        XCTAssertEqual(
            selected.footer, "Keep Pomodoros linked only to this task off the work clock")
    }

    func testQueryEmphasisLandsAtTheSegmentBobRanked() throws {
        let presentation = try XCTUnwrap(
            CaptureTaskTagMenuPresentation(
                response: try completionFixture("task-tag-complete-o.json"),
                selectedIndex: nil
            )
        )
        XCTAssertEqual(presentation.rows.map(\.queryMatchRange), [1..<2, 1..<2])
        let h = try XCTUnwrap(
            CaptureTaskTagMenuPresentation(
                response: try completionFixture("task-tag-complete-h.json"), selectedIndex: 0)
        )
        XCTAssertEqual(h.rows.map(\.queryMatchRange), [1..<2])
    }

    func testDisabledRowsStayVisibleGreyedWithBobsReason() throws {
        let response = try completionFixture("task-tag-complete-off-sigil.json")
        let presentation = try XCTUnwrap(
            CaptureTaskTagMenuPresentation(response: response, selectedIndex: 2)
        )
        let on = presentation.rows[2]
        XCTAssertEqual(on.tag, "#on")
        XCTAssertTrue(on.isDisabled)
        XCTAssertEqual(on.secondaryText, response.candidates[2].disabledReason)
        XCTAssertNil(on.acceleratorRange)
        XCTAssertTrue(on.accessibilityLabel.contains("unavailable: "))
        XCTAssertEqual(presentation.footer, response.candidates[2].disabledReason)
        XCTAssertEqual(presentation.rows.filter(\.isDisabled).map(\.tag), ["#off", "#on"])

        let signed = try XCTUnwrap(
            CaptureTaskTagMenuPresentation(
                response: try completionFixture("task-tag-complete-agent-signed.json"),
                selectedIndex: nil
            )
        )
        XCTAssertEqual(
            signed.rows.filter(\.isDisabled).map(\.tag),
            [
                "#agent"
            ])
        XCTAssertEqual(
            signed.rows[0].secondaryText,
            "agents cannot request agents — ask Bryan to add `#agent`"
        )
    }

    func testPersonalCatalogRowsUnderlineBobsShortestProof() throws {
        let response = try completionFixture("task-tag-complete-catalog-20.json")
        let presentation = try XCTUnwrap(
            CaptureTaskTagMenuPresentation(response: response, selectedIndex: nil)
        )
        XCTAssertEqual(presentation.rows.count, 20)
        XCTAssertEqual(presentation.headerCaption, "20 tags")
        XCTAssertEqual(response.candidates[1].accelerator, "of")
        XCTAssertEqual(presentation.rows[1].acceleratorRange, 1..<3)
        let personal = presentation.rows[4]
        XCTAssertEqual(personal.tag, "#project_001")
        XCTAssertTrue(personal.isPersonal)
        XCTAssertNil(personal.hue)
        XCTAssertEqual(response.candidates[4].accelerator, "001")
        XCTAssertEqual(personal.acceleratorRange, 9..<12)
        XCTAssertTrue(personal.accessibilityLabel.contains("personal"))
    }

    func testGenericRowContentKeepsTagHueAndDisplayName() throws {
        let response = try completionFixture("task-tag-complete-sigil.json")
        let content = completionRowContent(
            for: response.candidates[0], context: "task_tag", query: "")
        XCTAssertEqual(content.category, .taskTag(.violet))
        XCTAssertEqual(content.primaryText, "#agent")
        XCTAssertEqual(content.secondaryText, "Tag this task #agent")
        XCTAssertEqual(content.acceleratorRange, 1..<2)
        XCTAssertEqual(content.contextLabel, "Tag")
    }

    func testSegmentRangeHonorsUnderscoreDashAndNestedSlash() {
        XCTAssertEqual(taskTagSegmentRange(in: "agent_plan", key: "P"), 6..<7)
        XCTAssertEqual(taskTagSegmentRange(in: "deep-work", key: "wo"), 5..<7)
        XCTAssertEqual(taskTagSegmentRange(in: "work/deep", key: "d"), 5..<6)
        XCTAssertEqual(taskTagSegmentRange(in: "hide", key: "h"), 0..<1)
        XCTAssertNil(taskTagSegmentRange(in: "research", key: "e"))
        XCTAssertNil(taskTagSegmentRange(in: "on", key: nil))
        XCTAssertNil(taskTagSegmentRange(in: "on", key: "onward"))
    }

    // MARK: - Bounded layout

    func testLayoutBoundsSixTwentyAndOneHundredTagCatalogs() throws {
        let four = try completionFixture("task-tag-complete-sigil.json")
        let twenty = try completionFixture("task-tag-complete-catalog-20.json")
        let hundred = try completionFixture("task-tag-complete-catalog-100.json")
        XCTAssertEqual(
            [four, twenty, hundred].map(\.candidates.count), [4, 20, 100])

        XCTAssertEqual(CaptureTaskTagMenuLayout.visibleRowCount(rowCount: 4), 4)
        XCTAssertFalse(CaptureTaskTagMenuLayout.scrolls(rowCount: 4))
        let rowsHeight = 6 * 38.0 + 5 * 2.0
        let cardHeight = 12 + 22 + rowsHeight + 28
        for response in [twenty, hundred] {
            let count = response.candidates.count
            XCTAssertEqual(CaptureTaskTagMenuLayout.visibleRowCount(rowCount: count), 6)
            XCTAssertEqual(CaptureTaskTagMenuLayout.rowsViewportHeight(rowCount: count), rowsHeight)
            XCTAssertEqual(CaptureTaskTagMenuLayout.viewportHeight(rowCount: count), cardHeight)
        }
        XCTAssertFalse(CaptureTaskTagMenuLayout.scrolls(rowCount: 6))
        XCTAssertTrue(CaptureTaskTagMenuLayout.scrolls(rowCount: 20))
        XCTAssertTrue(CaptureTaskTagMenuLayout.scrolls(rowCount: 100))
        // Short menus shrink to their rows; an empty reply keeps one row.
        XCTAssertEqual(CaptureTaskTagMenuLayout.rowsViewportHeight(rowCount: 1), 38)
        XCTAssertEqual(CaptureTaskTagMenuLayout.rowsViewportHeight(rowCount: 3), 3 * 38 + 2 * 2)
        XCTAssertEqual(CaptureTaskTagMenuLayout.rowsViewportHeight(rowCount: 0), 38)

        let hundredMenu = try XCTUnwrap(
            CaptureTaskTagMenuPresentation(response: hundred, selectedIndex: 99))
        XCTAssertEqual(hundredMenu.rows.count, 100)
        XCTAssertEqual(hundredMenu.headerCaption, "100 tags")
        XCTAssertEqual(hundredMenu.rows[99].tag, "#project_096")
        XCTAssertEqual(hundredMenu.footer, "Personal tag 96")
    }

    // MARK: - Helpers

    private func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent(name)
    }

    private func parseFixture(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(
            CaptureParseResponse.self, from: Data(contentsOf: fixtureURL(name)))
    }

    private func completionFixture(_ name: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: Data(contentsOf: fixtureURL(name)))
    }

    private func decodeCompletionJSON(_ json: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(CaptureCompletionResponse.self, from: Data(json.utf8))
    }
}
