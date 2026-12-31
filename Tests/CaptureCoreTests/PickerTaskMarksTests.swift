import XCTest

@testable import CaptureCore

/// Obsidian task marks on every task picker, scoped Go To, Pull-In reason `((`,
/// and the Similar Tasks band (`bob capture-related`), recorded from a real bob
/// by `Scripts/generate-picker-task-marks-fixtures.sh`.
final class PickerTaskMarksTests: XCTestCase {
    private static let range = CaptureRange(start: 0, end: 1)

    // MARK: - Decoding resilience

    func testDecodingToleratesMissingMalformedAndUnknownMarks() throws {
        let candidateJSON = """
            {
              "replacement": "@sase:mix",
              "route": "sase",
              "block_id": "mix",
              "text": "Mixed marks task",
              "status_symbol": "/",
              "status_name": "In Progress",
              "marks": [
                {
                  "kind": "agent",
                  "place": "after",
                  "order": 40,
                  "glyph": "robot",
                  "badge": "dot",
                  "text": "@apollo",
                  "hue": "orange",
                  "label": "sase-901 · Running on apollo · since 09:10"
                },
                {
                  "kind": "agent",
                  "place": "after",
                  "order": 41,
                  "label": ""
                },
                {
                  "kind": "future_badge",
                  "place": "after",
                  "order": 30,
                  "symbol": "sparkles",
                  "tone": "accent",
                  "label": "Future mark"
                },
                {
                  "kind": "undrawable",
                  "place": "after",
                  "order": 45,
                  "glyph": "mystery_glyph",
                  "label": "Cannot draw"
                }
              ]
            }
            """
        let candidate = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data(candidateJSON.utf8)
        )
        // Malformed empty-label mark dropped; both good marks kept; undrawable
        // mark decoded then skipped by resolveForDisplay.
        XCTAssertEqual(candidate.marks.count, 3)
        let row = try XCTUnwrap(
            ActiveTaskPickerIndex(candidates: [candidate])
                .presentation(filter: "")
                .row(id: "@sase:mix")
        )
        XCTAssertEqual(row.marks.map(\.order), [30, 40])
        XCTAssertEqual(row.marks[0].kind, .other("future_badge"))
        XCTAssertEqual(row.marks[1].kind, .agent)
        XCTAssertTrue(row.accessibilityLabel.contains("Future mark"))
        XCTAssertTrue(
            row.accessibilityLabel.contains("sase-901 · Running on apollo · since 09:10"))

        // Older Bob omits `marks`; a malformed `marks` field drops only the list.
        let olderJSON = """
            {
              "replacement": "@sase:old",
              "route": "sase",
              "block_id": "old",
              "text": "Older Bob task"
            }
            """
        let older = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data(olderJSON.utf8)
        )
        XCTAssertTrue(older.marks.isEmpty)

        let badMarksGotoJSON = """
            {
              "block_id": "bad",
              "note_path": "sase.md",
              "target": "/tmp/sase.md",
              "line": 10,
              "ref": "10:abcd",
              "target_kind": "task",
              "text": "Broken marks array",
              "marks": "not-an-array"
            }
            """
        let gotoRow = try JSONDecoder().decode(
            CaptureGotoRow.self,
            from: Data(badMarksGotoJSON.utf8)
        )
        XCTAssertTrue(gotoRow.marks.isEmpty)

        let relatedJSON = """
            {
              "key": "sase.md#mix",
              "band": "possible_duplicate",
              "title": "Mixed marks related",
              "marks": [
                { "kind": "agent", "place": "after", "order": 40, "label": "" },
                {
                  "kind": "agent",
                  "place": "after",
                  "order": 40,
                  "glyph": "robot",
                  "badge": "check",
                  "tone": "good",
                  "text": "@athena",
                  "hue": "blue",
                  "label": "sase-rev · Ready for review · athena"
                }
              ]
            }
            """
        let relatedMatch = try JSONDecoder().decode(
            CaptureRelatedMatch.self,
            from: Data(relatedJSON.utf8)
        )
        XCTAssertEqual(relatedMatch.marks.count, 1)
        XCTAssertEqual(relatedMatch.marks[0].badge, .check)
    }

    // MARK: - Exhaustive picker coverage

    private func source(after source: CapturePickerSource?) -> CapturePickerSource? {
        switch source {
        case nil: return .activeTask
        case .activeTask: return .taskLink
        case .taskLink: return .taskGoto
        case .taskGoto: return .taskDuplicate
        case .taskDuplicate: return .noteGoto
        case .noteGoto: return .dependency
        case .dependency: return .blockedTask
        case .blockedTask: return .linksTo
        case .linksTo: return .linkedFrom
        case .linkedFrom: return .taskComplete
        case .taskComplete:
            return .wikilinkTask(
                WikilinkTaskPickerContext(
                    markerRange: Self.range, triggerRemovalRange: Self.range, query: ""))
        case .wikilinkTask:
            return .blockID(
                BlockIDPickerContext(
                    field: nil, route: "sase", marker: ":", intent: .link, rules: nil))
        case .blockID: return .parentTask(.vault(markerRange: Self.range))
        case .parentTask:
            return .projectTaskMove(
                ProjectTaskMovePickerContext(
                    scopeToken: "^", markerRange: Self.range, triggerRemovalRange: Self.range))
        case .projectTaskMove: return nil
        }
    }

    private typealias Present = (
        _ candidates: [CaptureCompletionCandidate],
        _ filter: String,
        _ now: Date?
    ) -> CapturePickerPresentation

    private func present(_ source: CapturePickerSource) -> (replies: [String], present: Present)? {
        switch source {
        case .activeTask:
            return (
                ["active_task"],
                { ActiveTaskPickerIndex(candidates: $0).presentation(filter: $1, at: $2) }
            )
        case .taskLink:
            return (
                ["task_link"],
                { TaskLinkPickerIndex(candidates: $0).presentation(filter: $1, at: $2) }
            )
        case .taskGoto:
            return (
                ["task_goto"],
                {
                    TaskLinkPickerIndex(candidates: $0, mode: .taskGoto)
                        .presentation(filter: $1, at: $2)
                }
            )
        case .taskDuplicate:
            return (
                ["task_goto"],
                {
                    TaskLinkPickerIndex(candidates: $0, mode: .taskDuplicate)
                        .presentation(filter: $1, at: $2)
                }
            )
        case .noteGoto:
            return nil
        case .dependency:
            return (
                ["dependency"],
                { DependencyPickerIndex(candidates: $0).presentation(filter: $1, at: $2) }
            )
        case .blockedTask:
            return (
                ["blocked_task"],
                {
                    DependencyPickerIndex(candidates: $0, direction: .blocks)
                        .presentation(filter: $1, at: $2)
                }
            )
        case .linksTo:
            return (
                ["links_to"],
                {
                    DependencyPickerIndex(candidates: $0, direction: .linksTo)
                        .presentation(filter: $1, at: $2)
                }
            )
        case .linkedFrom:
            return (
                ["linked_from"],
                {
                    DependencyPickerIndex(candidates: $0, direction: .linkedFrom)
                        .presentation(filter: $1, at: $2)
                }
            )
        case .taskComplete:
            return (
                ["task_complete"],
                { TaskCompletePickerIndex(candidates: $0).presentation(filter: $1, at: $2) }
            )
        case .wikilinkTask:
            return (
                ["wikilink"],
                { WikilinkTaskPickerIndex(candidates: $0).presentation(filter: $1, at: $2) }
            )
        case .blockID:
            return (
                ["block_id_link"],
                {
                    BlockIDPickerIndex(field: nil, candidates: $0, route: "sase")
                        .presentation(filter: $1, at: $2)
                }
            )
        case .parentTask(let context):
            return (
                ["parent_task", "parent_task_note"],
                {
                    ParentTaskPickerIndex(candidates: $0, context: context)
                        .presentation(filter: $1, at: $2)
                }
            )
        case .projectTaskMove(let context):
            return (
                ["project_task_move"],
                {
                    ProjectTaskMovePickerIndex(candidates: $0, context: context)
                        .presentation(filter: $1, at: $2)
                }
            )
        }
    }

    private func forEveryOpenReply(
        _ body: (String, [CaptureCompletionCandidate], Present) throws -> Void
    ) throws {
        var current = source(after: nil)
        var count = 0
        while let src = current {
            if let (replies, presenter) = present(src) {
                for name in replies {
                    try body(name, candidates(name), presenter)
                    count += 1
                }
            }
            current = source(after: src)
        }
        XCTAssertEqual(count, 14)
    }

    func testEveryOpenPickerCarriesAgentMarksAndCleanTitles() throws {
        try forEveryOpenReply { name, candidates, present in
            let grouped = present(candidates, "", nil)
            let rows = ordered(grouped)
            let needsYou = try XCTUnwrap(rows.first { $0.blockID == "needs-you" }, name)
            XCTAssertEqual(needsYou.marks.count, 1, name)
            XCTAssertEqual(needsYou.marks[0].glyph, .robot, name)
            XCTAssertEqual(needsYou.marks[0].badge, .ask, name)
            XCTAssertEqual(needsYou.marks[0].tone, .accent, name)
            XCTAssertEqual(needsYou.marks[0].style, .pill, name)
            XCTAssertEqual(needsYou.marks[0].text, "@apollo", name)
            XCTAssertFalse(needsYou.displayText.contains("🤖"), name)
            XCTAssertNil(needsYou.agent, name)
            XCTAssertTrue(
                needsYou.accessibilityLabel.contains(needsYou.marks[0].label),
                "\(name): \(needsYou.accessibilityLabel)"
            )

            let running = try XCTUnwrap(rows.first { $0.blockID == "running" }, name)
            XCTAssertEqual(running.marks.first?.badge, .dot, name)
            XCTAssertEqual(running.marks.first?.text, "@apollo", name)
            XCTAssertNotNil(running.marks.first?.then, name)
            XCTAssertEqual(running.displayText.count, 250, name)

            if let armed = rows.first(where: { $0.blockID == "armed" }) {
                XCTAssertEqual(armed.marks.count, 1, name)
                XCTAssertNil(armed.marks[0].glyph, name)
                XCTAssertEqual(armed.marks[0].text, "@apollo", name)
                XCTAssertEqual(armed.marks[0].hue, .orange, name)
                XCTAssertFalse(armed.marks[0].hasCollapsibleText, name)
            }
            if let plain = rows.first(where: { $0.blockID == "plain" }) {
                XCTAssertTrue(plain.marks.isEmpty, name)
            }
            if let loggedOnly = rows.first(where: { $0.blockID == "logged-only" }) {
                XCTAssertTrue(loggedOnly.marks.isEmpty, name)
            }
        }
    }

    // MARK: - Search coexistence with bob-cli-1aq

    func testAgentIDsSupersedeLabelSearchAndKeepLiveRobotAndInsertion() throws {
        try forEveryOpenReply { name, candidates, present in
            let atRest = present(candidates, "", nil)
            let byID = present(candidates, "sase-281", nil)
            let first = try XCTUnwrap(ordered(byID).first, name)
            XCTAssertEqual(first.blockID, "running", name)
            XCTAssertEqual(
                first.agent?.match,
                CaptureAgentIDMatch(id: "sase-281", ranges: [0..<8]),
                name
            )
            XCTAssertNil(first.agent?.label, name)
            // Live robot mark stays attached so the view puts the ID after it
            // in place of @apollo, with no duplicate robot.
            XCTAssertEqual(first.marks.first?.glyph, .robot, name)
            XCTAssertEqual(first.marks.first?.badge, .dot, name)
            // Insertion and identity never change.
            let base = try XCTUnwrap(atRest.row(id: first.id), name)
            XCTAssertEqual(first.insertion, base.insertion, name)
            XCTAssertEqual(first.route, base.route, name)
            XCTAssertEqual(first.blockID, base.blockID, name)
            XCTAssertTrue(
                first.accessibilityLabel.contains(". agent sase-281."),
                "\(name): \(first.accessibilityLabel)"
            )
            XCTAssertTrue(
                first.accessibilityLabel.contains(first.marks[0].label),
                "\(name): \(first.accessibilityLabel)"
            )

            // When `agent_ids` is present, label words ("deployment") never
            // fabricate matches on a row that has `agent_ids`.
            let labelWord = present(candidates, "deployment", nil)
            XCTAssertFalse(
                ordered(labelWord).contains { $0.blockID == "needs-you" },
                "\(name): label fallback must not run when agent_ids is non-empty"
            )
        }
    }

    func testLoggedAgentIDWithAndWithoutLiveRobot() throws {
        let index = WikilinkTaskPickerIndex(candidates: try candidates("wikilink"))
        // Logged ID `sase-150` on a task that also has a live `m9` robot:
        // matched ID is `sase-150`, live robot mark for `m9` stays attached,
        // and no raw text label duplicates it.
        let withLive = index.presentation(filter: "sase-150")
        let liveRow = try XCTUnwrap(ordered(withLive).first)
        XCTAssertEqual(liveRow.blockID, "logged-live")
        XCTAssertEqual(liveRow.agent?.match?.id, "sase-150")
        XCTAssertNil(liveRow.agent?.label)
        XCTAssertEqual(liveRow.marks.first?.glyph, .robot)
        XCTAssertEqual(liveRow.marks.first?.badge, .dot)

        // Logged-only task (`sase-155`) has no live robot mark: mark
        // eligibility never filters `agent_ids`, and `marks` stays empty so
        // the view draws a plain robot + `sase-155` without inventing state.
        let loggedOnly = index.presentation(filter: "sase-155")
        let plainRow = try XCTUnwrap(ordered(loggedOnly).first)
        XCTAssertEqual(plainRow.blockID, "logged-only")
        XCTAssertEqual(plainRow.agent?.match?.id, "sase-155")
        XCTAssertTrue(plainRow.marks.isEmpty)
    }

    func testClosedScopeNeverShowsMarksAndPreservesAgentSearchAndScope() throws {
        for (name, present): (String, Present) in [
            (
                "task_goto_closed",
                {
                    TaskLinkPickerIndex(candidates: $0, mode: .taskGoto, includesClosedTasks: true)
                        .presentation(filter: $1, at: $2)
                }
            ),
            (
                "links_to_closed",
                {
                    DependencyPickerIndex(
                        candidates: $0, direction: .linksTo, includesClosedTasks: true
                    ).presentation(filter: $1, at: $2)
                }
            ),
            (
                "wikilink_closed",
                {
                    WikilinkTaskPickerIndex(candidates: $0, includesClosedTasks: true)
                        .presentation(filter: $1, at: $2)
                }
            ),
        ] {
            let list = try candidates(name)
            let grouped = present(list, "", nil)
            XCTAssertTrue(ordered(grouped).allSatisfy { $0.marks.isEmpty }, name)
            let found = present(list, "sase-281", nil)
            let first = try XCTUnwrap(ordered(found).first, name)
            XCTAssertEqual(first.blockID, "closed", name)
            XCTAssertEqual(first.agent?.match?.id, "sase-281", name)
            XCTAssertTrue(first.marks.isEmpty, name)
            let base = try XCTUnwrap(grouped.row(id: first.id), name)
            XCTAssertEqual(first.insertion, base.insertion, name)
        }
    }

    func testOlderReplyWithoutAgentIDsFallsBackToAgentLabelBelowTitleMatches() throws {
        try forEveryOpenReply { name, _, present in
            let withoutIDs = try candidatesWithoutAgentIDs(name)
            let atRest = present(withoutIDs, "", nil)

            // Agent mark label ("k3 · Running on apollo · since 09:10") still
            // finds the row when `agent_ids` is absent, without fabricating IDs.
            let byAgentName = ordered(present(withoutIDs, "k3", nil))
            let running = try XCTUnwrap(byAgentName.first { $0.blockID == "running" }, name)
            XCTAssertNil(running.agent?.match, "\(name): label fallback must never supply IDs")
            XCTAssertEqual(running.marks.first?.glyph, .robot, name)
            // Selection and insertion stay unchanged.
            let base = try XCTUnwrap(atRest.row(id: running.id), name)
            XCTAssertEqual(running.insertion, base.insertion, name)
            XCTAssertEqual(running.id, base.id, name)

            // Unique agent name still finds its task when no title matches.
            let askRows = ordered(present(withoutIDs, "sase-ask", nil))
            XCTAssertEqual(askRows.map(\.blockID), ["needs-you"], name)
            XCTAssertNil(askRows.first?.agent?.match, name)
        }

        // Title matches strictly outrank low-priority agent-label fallback matches.
        let list = try candidatesWithoutAgentIDs("wikilink")
        let titleDecoy = CaptureCompletionCandidate(
            replacement: "[[sase#^title-decoy]]",
            route: "sase",
            blockID: "title-decoy",
            statusSymbol: " ",
            statusName: "Ready",
            text: "Confirm deployment target checklist",
            linkTarget: "sase",
            notePath: "sase.md",
            locator: "sase"
        )
        let ranked = ordered(
            WikilinkTaskPickerIndex(candidates: list + [titleDecoy])
                .presentation(filter: "deployment")
        )
        let decoyIndex = try XCTUnwrap(ranked.firstIndex { $0.blockID == "title-decoy" })
        let labelIndex = try XCTUnwrap(ranked.firstIndex { $0.blockID == "needs-you" })
        XCTAssertLessThan(decoyIndex, labelIndex)
        XCTAssertNil(ranked[labelIndex].agent?.match)
    }

    func testArmedTaskWithoutAgentIDsIsFoundByMachineLabelBelowTitleMatches() throws {
        let index = WikilinkTaskPickerIndex(candidates: try candidates("wikilink"))
        let found = index.presentation(filter: "dispatch")
        let armed = try XCTUnwrap(ordered(found).first { $0.blockID == "armed" })
        XCTAssertNil(armed.agent?.match)
        XCTAssertEqual(armed.marks.first?.text, "@apollo")
        XCTAssertNil(armed.marks.first?.glyph)
    }

    // MARK: - Scoped Go To and Pull-In reason ((

    func testScopedGoToCarriesMarksOnOpenTasksOnlyAndSupportsLabelFallback() throws {
        let field = try gotoField()
        let index = BlockIDPickerIndex(field: field, candidates: [], route: "sase")
        let atRest = index.presentation(filter: "")
        let needsYou = try XCTUnwrap(ordered(atRest).first { $0.blockID == "needs-you" })
        XCTAssertEqual(needsYou.marks.first?.badge, .ask)
        XCTAssertEqual(needsYou.marks.first?.style, .pill)
        XCTAssertFalse(needsYou.displayText.contains("🤖"))
        XCTAssertTrue(needsYou.accessibilityLabel.contains(needsYou.marks[0].label))

        let byID = index.presentation(filter: "sase-281")
        let running = try XCTUnwrap(ordered(byID).first { $0.blockID == "running" })
        XCTAssertEqual(running.agent?.match?.id, "sase-281")
        XCTAssertEqual(running.marks.first?.badge, .dot)

        // Non-task rows never show or search agent marks.
        let archived = index.presentation(filter: "sase-160")
        XCTAssertEqual(ordered(archived).first?.blockID, "archived")
        XCTAssertTrue(ordered(archived).first?.marks.isEmpty == true)

        // Older scoped Go To reply without agent_ids falls back to agent label.
        var rawField = try rawGotoField()
        var goto = try XCTUnwrap(rawField["goto"] as? [String: Any])
        let strippedRows = try XCTUnwrap(goto["rows"] as? [[String: Any]]).map { row in
            row.filter { $0.key != "agent_ids" }
        }
        goto["rows"] = strippedRows
        rawField["goto"] = goto
        let olderField = try JSONDecoder().decode(
            CaptureBlockIDField.self,
            from: JSONSerialization.data(withJSONObject: rawField)
        )
        let olderIndex = BlockIDPickerIndex(field: olderField, candidates: [], route: "sase")
        let fallback = olderIndex.presentation(filter: "sase-ask")
        XCTAssertEqual(ordered(fallback).map(\.blockID), ["needs-you"])
        XCTAssertNil(ordered(fallback).first?.agent?.match)
    }

    func testPullInReasonTaskRowCarriesMarksAndIDMatch() throws {
        let list = try candidates("wikilink")
        let running = try XCTUnwrap(list.first { $0.blockID == "running" })
        let atRest = PullInTaskRowContent(
            candidate: running, action: .insert(link: running.replacement), query: "")
        XCTAssertEqual(atRest.marks.first?.glyph, .robot)
        XCTAssertEqual(atRest.marks.first?.badge, .dot)
        XCTAssertNil(atRest.agent)
        XCTAssertTrue(atRest.accessibilityLabel.contains(atRest.marks[0].label))

        let matched = PullInTaskRowContent(
            candidate: running, action: .insert(link: running.replacement), query: "sase-281")
        XCTAssertEqual(matched.agent?.match?.id, "sase-281")
        XCTAssertEqual(matched.marks.first?.badge, .dot)
    }

    // MARK: - Timed transitions

    func testTimedMarkTransitionOnPickerAndSimilarTasks() throws {
        let before = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-11-02T09:30:00Z"))
        let transition = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-11-02T09:45:00.001Z"))
        let index = WikilinkTaskPickerIndex(candidates: try candidates("wikilink"))

        let pre = index.presentation(filter: "", at: before)
        let preRunning = try XCTUnwrap(ordered(pre).first { $0.blockID == "running" })
        XCTAssertEqual(preRunning.marks.first?.badge, .dot)
        XCTAssertTrue(preRunning.marks.first?.label.contains("Running on apollo") == true)
        XCTAssertEqual(pre.nextMarkTransition(after: before), transition)

        let post = index.presentation(filter: "", at: transition)
        let postRunning = try XCTUnwrap(ordered(post).first { $0.blockID == "running" })
        XCTAssertEqual(postRunning.marks.first?.badge, .dashed)
        XCTAssertTrue(postRunning.marks.first?.label.contains("Checking apollo") == true)

        // Similar tasks transition at the same instant.
        let runningMark = try XCTUnwrap(preRunning.marks.first)
        let row = SimilarTasksBandRow(
            itemIndex: 0,
            rowNumber: 1,
            match: CaptureRelatedMatch(
                key: "sase.md#running",
                band: .possibleDuplicate,
                title: "Running similar task",
                statusSymbol: "/",
                statusName: "In Progress",
                route: "sase",
                locator: "sase",
                notePath: "sase.md",
                marks: [runningMark]
            )
        )
        let state = SimilarTasksBandState(
            items: [SimilarTasksBandItem(index: 0, mode: "task", rows: [row], showsHeader: true)]
        )
        XCTAssertEqual(state.nextMarkTransition(after: before), transition)
        XCTAssertEqual(
            SimilarTasksBandPresentation.displayMarks(for: row, at: before).first?.badge, .dot)
        XCTAssertEqual(
            SimilarTasksBandPresentation.displayMarks(for: row, at: transition).first?.badge,
            .dashed
        )
        XCTAssertTrue(
            SimilarTasksBandPresentation.rowAccessibilityLabel(row, at: transition)
                .contains("Checking apollo")
        )
    }

    // MARK: - Similar tasks band

    func testSimilarTasksDecodesMarksAndLeavesScoresActionsAndHeightUnchanged() throws {
        let data = try JSONSerialization.data(withJSONObject: reply("related_marked"))
        let response = try JSONDecoder().decode(CaptureRelatedResponse.self, from: data)
        let state = SimilarTasksBandPolicy.reduce(response, draftItemCount: response.items.count)
        let rows = state.rows

        let askRow = try XCTUnwrap(rows.first { $0.match.blockID == "needs-you" })
        XCTAssertEqual(askRow.match.marks.count, 1)
        XCTAssertEqual(askRow.match.marks[0].badge, .ask)
        XCTAssertEqual(askRow.match.marks[0].style, .pill)
        XCTAssertTrue(
            SimilarTasksBandPresentation.rowAccessibilityLabel(askRow)
                .contains(askRow.match.marks[0].label)
        )

        let reviewRow = try XCTUnwrap(rows.first { $0.match.blockID == "review" })
        XCTAssertEqual(reviewRow.match.marks.first?.badge, .check)
        XCTAssertEqual(reviewRow.match.marks.first?.tone, .good)

        let armedRow = try XCTUnwrap(rows.first { $0.match.blockID == "armed" })
        XCTAssertEqual(armedRow.match.marks.first?.text, "@apollo")
        XCTAssertNil(armedRow.match.marks.first?.glyph)

        if let closedRow = rows.first(where: { $0.match.blockID == "closed" }) {
            XCTAssertTrue(closedRow.match.marks.isEmpty)
        }

        // Row height, band classification, and actions stay unchanged.
        XCTAssertEqual(SimilarTasksBandMetrics.rowHeight, 22)
        XCTAssertEqual(
            SimilarTasksBandEdits.orderedAvailableActions(for: askRow.match),
            [.relate, .note, .needs, .blocks, .open, .discard]
        )
    }

    func testPullInLinkStateTracksEarliestMarkTransition() throws {
        let rows = try candidates("pull_in_tasks")
        let running = try XCTUnwrap(rows.first { $0.blockID == "running" })
        var state = PullInLinkState()
        state.context = .wikilinkTask
        state.candidates = rows

        let before = try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-11-02T09:30:00Z"))
        // Only visible rows arm the timer; once the running row enters the
        // visible window, its earliest `then.at` transition is scheduled.
        XCTAssertNil(state.nextMarkTransition(after: before))

        state.candidates = [running]
        let transition = try XCTUnwrap(state.nextMarkTransition(after: before))
        XCTAssertEqual(
            transition,
            try XCTUnwrap(CaptureRFC3339Date.date(from: "2026-11-02T09:45:00.001Z"))
        )
        XCTAssertNil(state.nextMarkTransition(after: transition.addingTimeInterval(1)))
    }

    // MARK: - Fixture helpers

    private func ordered(_ presentation: CapturePickerPresentation) -> [CapturePickerRow] {
        presentation.orderedRowIDs.compactMap { presentation.row(id: $0) }
    }

    private static let replies: [String: Any] = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/picker-task-marks.json")
        let object = (try? Data(contentsOf: url)).flatMap {
            try? JSONSerialization.jsonObject(with: $0)
        }
        return object as? [String: Any] ?? [:]
    }()

    private func reply(_ name: String) throws -> [String: Any] {
        try XCTUnwrap(Self.replies[name] as? [String: Any], name)
    }

    private func rawCandidates(_ name: String) throws -> [[String: Any]] {
        try XCTUnwrap(reply(name)["candidates"] as? [[String: Any]], name)
    }

    private func decode(_ rows: [[String: Any]]) throws -> [CaptureCompletionCandidate] {
        try JSONDecoder().decode(
            [CaptureCompletionCandidate].self,
            from: JSONSerialization.data(withJSONObject: rows)
        )
    }

    private func candidates(_ name: String) throws -> [CaptureCompletionCandidate] {
        try decode(rawCandidates(name))
    }

    private func candidatesWithoutAgentIDs(_ name: String) throws -> [CaptureCompletionCandidate] {
        try decode(rawCandidates(name).map { row in row.filter { $0.key != "agent_ids" } })
    }

    private func rawGotoField() throws -> [String: Any] {
        try XCTUnwrap(reply("block_id_goto")["block_id"] as? [String: Any])
    }

    private func gotoField() throws -> CaptureBlockIDField {
        try JSONDecoder().decode(
            CaptureBlockIDField.self,
            from: JSONSerialization.data(withJSONObject: rawGotoField())
        )
    }
}
