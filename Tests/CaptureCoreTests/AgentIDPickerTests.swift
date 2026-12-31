import XCTest

@testable import CaptureCore

/// Every task picker finds a task by its agent, over the replies that
/// `Scripts/generate-agent-ids-fixtures.sh` records from a real bob. The bead
/// `sase-281` is on tasks whose titles never say it, and each decoy starts
/// with it.
final class AgentIDPickerTests: XCTestCase {
    private static let range = CaptureRange(start: 0, end: 1)

    // MARK: - Every source

    /// Every picker source, one after another. A new source cannot compile
    /// until it has a place here and in `present`.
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

    private typealias Present = (_ candidates: [CaptureCompletionCandidate], _ filter: String) ->
        CapturePickerPresentation

    /// The recorded replies that `source` shows and how it presents them, or
    /// nil for a picker that lists no tasks.
    private func present(_ source: CapturePickerSource) -> (replies: [String], present: Present)? {
        switch source {
        case .activeTask:
            return (
                ["active_task"],
                { ActiveTaskPickerIndex(candidates: $0).presentation(filter: $1) }
            )
        case .taskLink:
            return (
                ["task_link"], { TaskLinkPickerIndex(candidates: $0).presentation(filter: $1) }
            )
        case .taskGoto:
            return (
                ["task_goto", "task_goto_closed"],
                { TaskLinkPickerIndex(candidates: $0, mode: .taskGoto).presentation(filter: $1) }
            )
        case .taskDuplicate:
            return (
                ["task_goto", "task_goto_closed"],
                {
                    TaskLinkPickerIndex(candidates: $0, mode: .taskDuplicate)
                        .presentation(filter: $1)
                }
            )
        case .noteGoto:
            return nil
        case .dependency:
            return (
                ["dependency", "dependency_draft"],
                { DependencyPickerIndex(candidates: $0).presentation(filter: $1) }
            )
        case .blockedTask:
            return (
                ["blocked_task"],
                {
                    DependencyPickerIndex(candidates: $0, direction: .blocks)
                        .presentation(filter: $1)
                }
            )
        case .linksTo:
            return (
                ["links_to", "links_to_closed"],
                {
                    DependencyPickerIndex(candidates: $0, direction: .linksTo)
                        .presentation(filter: $1)
                }
            )
        case .linkedFrom:
            return (
                ["linked_from"],
                {
                    DependencyPickerIndex(candidates: $0, direction: .linkedFrom)
                        .presentation(filter: $1)
                }
            )
        case .taskComplete:
            return (
                ["task_complete"],
                { TaskCompletePickerIndex(candidates: $0).presentation(filter: $1) }
            )
        case .wikilinkTask:
            return (
                ["wikilink", "wikilink_closed", "wikilink_draft"],
                { WikilinkTaskPickerIndex(candidates: $0).presentation(filter: $1) }
            )
        case .blockID:
            return (
                ["block_id_link"],
                {
                    BlockIDPickerIndex(field: nil, candidates: $0, route: "sase")
                        .presentation(filter: $1)
                }
            )
        case .parentTask(let context):
            return (
                ["parent_task", "parent_task_note"],
                { ParentTaskPickerIndex(candidates: $0, context: context).presentation(filter: $1) }
            )
        case .projectTaskMove(let context):
            return (
                ["project_task_move"],
                {
                    ProjectTaskMovePickerIndex(candidates: $0, context: context)
                        .presentation(filter: $1)
                }
            )
        }
    }

    private func forEveryReply(
        _ body: (String, [CaptureCompletionCandidate], Present) throws -> Void
    ) throws {
        var source = source(after: nil)
        var count = 0
        while let current = source {
            if let (replies, present) = present(current) {
                for name in replies {
                    try body(name, candidates(name), present)
                    count += 1
                }
            }
            source = self.source(after: current)
        }
        XCTAssertEqual(count, 20)
    }

    func testTheExactIDLeadsEveryPickerAndReturnTakesIt() throws {
        try forEveryReply { name, candidates, present in
            let tagged = candidates.filter { $0.agentIDs.first == "sase-281" }.count
            XCTAssertGreaterThan(tagged, 0, name)
            for query in ["sase-281", "SASE-281", "🤖 sase-281"] {
                let found = present(candidates, query)
                assertRenderedInOrder(found, name)
                let rows = ordered(found)
                for row in rows.prefix(tagged) {
                    XCTAssertEqual(row.agent?.match?.id, "sase-281", name)
                    XCTAssertEqual(row.agent?.match?.ranges, [0..<8], name)
                    XCTAssertEqual(row.textMatchRanges, [], name)
                    // One robot beside the title, and none left inside it.
                    XCTAssertFalse(row.displayText.contains("🤖"), name)
                    XCTAssertTrue(
                        row.accessibilityLabel.contains(". agent sase-281."),
                        "\(name): \(row.accessibilityLabel)")
                }
                // The child's ID starts with the bead, so it comes next.
                let rest = rows.dropFirst(tagged)
                let children = rest.prefix { $0.agent?.match != nil }
                XCTAssertTrue(children.allSatisfy { $0.agent?.match?.id == "sase-281.1" }, name)
                XCTAssertTrue(
                    rest.dropFirst(children.count).allSatisfy {
                        $0.displayText.hasPrefix("sase-281")
                    }, name)
            }

            // A role or a child of the bead finds it, and no title does.
            for query in ["sase-281--review", "sase-281.9"] {
                let rows = ordered(present(candidates, query))
                XCTAssertEqual(rows.count, tagged, "\(name) \(query)")
                XCTAssertTrue(
                    rows.allSatisfy { $0.agent?.match?.ranges == [0..<8] }, "\(name) \(query)")
            }
        }
    }

    func testAnIDNeverChangesWhatARowInserts() throws {
        try forEveryReply { name, candidates, present in
            let older = present(try olderBob(name), "")
            for query in ["", "sase-281", "sase"] {
                for row in ordered(present(candidates, query)) {
                    let before = try XCTUnwrap(older.row(id: row.id), name)
                    XCTAssertEqual(row.insertion, before.insertion, name)
                    XCTAssertEqual(row.route, before.route, name)
                    XCTAssertEqual(row.blockID, before.blockID, name)
                    XCTAssertEqual(row.fullDisplayText, before.displayText, name)
                }
            }
            // At rest the link's words sit beside the title, with no match.
            for row in ordered(present(candidates, "")) where row.agent != nil {
                XCTAssertNil(row.agent?.match, name)
                XCTAssertEqual(row.agent?.label?.hasPrefix("🤖 "), true, name)
            }
        }
    }

    func testAnOlderBobKeepsTheLinkSearchable() throws {
        try forEveryReply { name, _, present in
            let candidates = try olderBob(name)
            for row in ordered(present(candidates, "sase-281")) {
                XCTAssertNil(row.agent, name)
            }
            let long = ordered(present(candidates, "")).filter { $0.displayText.count > 256 }
            let found = Set(ordered(present(candidates, "sase-281")).map(\.id))
            for row in long {
                XCTAssertTrue(found.contains(row.id), name)
            }
        }
    }

    // MARK: - The search that found nothing

    /// 725 tasks, a 250-character title, and `sase-281`.
    func testTheRecordedSearchFindsItsTask() throws {
        let reply = try rawCandidates("wikilink")
        let decoy = try XCTUnwrap(reply.first { $0["block_id"] as? String == "decoy" })
        let wanted = try XCTUnwrap(reply.first { $0["block_id"] as? String == "cap" })
        var rows = (0..<724).map { index in
            decoy.merging([
                "block_id": "decoy-\(index)", "ref": "\(index):a",
                "text": "Sort 281 ases \(index)",
            ]) { $1 }
        }
        rows.append(wanted)
        for older in [false, true] {
            if older {
                rows[724]["agent_ids"] = nil
            }
            let index = WikilinkTaskPickerIndex(candidates: try decode(rows))
            XCTAssertEqual(index.presentation(filter: "").totalCount, 725)
            let found = index.presentation(filter: "sase-281")
            let first = try XCTUnwrap(ordered(found).first)
            XCTAssertEqual(first.blockID, "cap", "older: \(older)")
            if !older {
                XCTAssertEqual(first.displayText.count, 250)
                XCTAssertEqual(first.agent?.label, "🤖 sase-281")
            }
        }
    }

    // MARK: - Terms

    func testAChildALoggedAgentAndTwoTerms() throws {
        let index = WikilinkTaskPickerIndex(candidates: try candidates("wikilink"))
        func rows(_ filter: String) -> [CapturePickerRow] {
            ordered(index.presentation(filter: filter))
        }
        // The child's own ID, then its parent bead by suffix.
        let child = rows("sase-281.1")
        XCTAssertEqual(child.first?.blockID, "child")
        XCTAssertEqual(child.first?.agent?.match?.ranges, [0..<10])
        XCTAssertEqual(child.dropFirst().first?.agent?.match?.id, "sase-281")

        // The line links m9; sase-150 is an earlier run on the same task.
        for id in ["sase-150", "m9"] {
            let logged = rows(id)
            XCTAssertEqual(logged.map(\.blockID), ["logged"])
            XCTAssertEqual(logged.first?.agent?.match?.id, id)
            XCTAssertEqual(logged.first?.agent?.label, "🤖 m9")
        }

        let two = rows("next sase-281")
        XCTAssertEqual(two.map(\.blockID), ["next"])
        XCTAssertEqual(two.first?.textMatchRanges, [0..<4])
        XCTAssertEqual(two.first?.agent?.match?.id, "sase-281")
        // The strongest ID shows, whatever the order of the terms.
        XCTAssertEqual(rows("k3 sase-28").first?.agent?.match?.id, "k3")
        XCTAssertEqual(rows("sase-281 zebra").count, 0)
    }

    // MARK: - Order

    func testTodayLeadsCompleteUnlessAnAgentIsNamed() throws {
        let index = TaskCompletePickerIndex(candidates: try candidates("task_complete"))
        let named = index.presentation(filter: "sase-281")
        assertRenderedInOrder(named, "complete")
        XCTAssertEqual(
            named.sections.map(\.id),
            ["task-complete-agent", "task-complete-today", "task-complete-all"])
        XCTAssertEqual(named.sections[1].rows.map(\.blockID), ["decoy"])
        XCTAssertEqual(ordered(named).first?.agent?.match?.id, "sase-281")
        for filter in ["281", "sase", "sase-", ""] {
            let ordinary = index.presentation(filter: filter)
            assertRenderedInOrder(ordinary, filter)
            XCTAssertEqual(ordered(ordinary).first?.blockID, "decoy", filter)
        }
    }

    func testDraftRowsLeadTiesAndTheirOwnFilter() throws {
        for name in ["wikilink_draft", "dependency_draft"] {
            let candidates = try candidates(name)
            func rows(_ filter: String) -> [CapturePickerRow] {
                ordered(
                    name == "wikilink_draft"
                        ? WikilinkTaskPickerIndex(candidates: candidates)
                            .presentation(filter: filter)
                        : DependencyPickerIndex(candidates: candidates)
                            .presentation(filter: filter))
            }
            let drafted = "sase-281 in the draft"
            let named = rows("sase-281")
            XCTAssertEqual(named.first?.agent?.match?.id, "sase-281", name)
            XCTAssertEqual(named.first { $0.agent?.match == nil }?.displayText, drafted, name)
            XCTAssertEqual(rows("sase").first?.displayText, drafted, name)
            XCTAssertEqual(rows("^sase-281").map(\.displayText), [drafted], name)
        }
    }

    func testAnExactBlockIDStaysPinned() throws {
        var rows = try rawCandidates("block_id_link")
        rows[1]["block_id"] = "k3"
        let link = BlockIDPickerIndex(field: nil, candidates: try decode(rows), route: "sase")
            .presentation(filter: "k3")
        XCTAssertEqual(ordered(link).first?.blockID, "k3")
        XCTAssertEqual(ordered(link).dropFirst().first?.agent?.match?.id, "k3")

        var field = try gotoField()
        var goto = try XCTUnwrap(field["goto"] as? [String: Any])
        var gotoRows = try XCTUnwrap(goto["rows"] as? [[String: Any]])
        gotoRows[1]["block_id"] = "k3"
        goto["rows"] = gotoRows
        field["goto"] = goto
        let browse = try gotoIndex(field).presentation(filter: "k3")
        XCTAssertEqual(ordered(browse).first?.blockID, "k3")
        XCTAssertEqual(ordered(browse).dropFirst().first?.agent?.match?.id, "k3")
    }

    // MARK: - Separate rows

    func testScopedGoToFindsATaskByItsAgent() throws {
        let index = try gotoIndex(gotoField())
        let found = index.presentation(filter: "sase-281")
        assertRenderedInOrder(found, "goto")
        // No block ID holds the text, so only agents answer.
        XCTAssertEqual(
            ordered(found).map(\.blockID), ["cap", "act", "next", "held", "closed", "child"])
        // An archived task leads when only it has the agent.
        let archived = index.presentation(filter: "sase-160")
        XCTAssertEqual(ordered(archived).map(\.blockID), ["old"])
        XCTAssertEqual(
            ordered(archived).first?.agent?.match,
            CaptureAgentIDMatch(id: "sase-160", ranges: [0..<8]))

        // A row that is not a task keeps no agent.
        var field = try gotoField()
        var goto = try XCTUnwrap(field["goto"] as? [String: Any])
        goto["rows"] = try XCTUnwrap(goto["rows"] as? [[String: Any]]).map {
            $0.merging(["target_kind": "note"]) { $1 }
        }
        field["goto"] = goto
        let notes = try gotoIndex(field).presentation(filter: "sase-281")
        XCTAssertTrue(ordered(notes).allSatisfy { $0.agent == nil })
    }

    func testMoveFindsATaskByItsAgent() throws {
        let choice = try JSONDecoder().decode(
            CaptureMoveChoice.self,
            from: JSONSerialization.data(
                withJSONObject: XCTUnwrap(reply("move_choice")["move_choice"])))
        var state = CaptureMoveChoiceState(slot: try XCTUnwrap(choice.slots.first))
        state.updateFilter("sase-281")
        XCTAssertEqual(
            state.visibleRows.map(\.blockID),
            ["cap", "act", "next", "held", nil, "child", "decoy", "adecoy"])
        XCTAssertEqual(state.sections.flatMap(\.rows), state.visibleRows)
        XCTAssertEqual(state.sections.first?.id, "agent-match")
        XCTAssertEqual(state.currentRow?.blockID, "cap")
        let shown = state.filterRow(for: state.visibleRows[0])
        XCTAssertEqual(shown.title.count, 250)
        XCTAssertEqual(shown.agent?.match?.id, "sase-281")

        // Return moves down the list as drawn.
        XCTAssertTrue(state.answerCurrent(.move))
        XCTAssertEqual(state.currentRow?.blockID, "act")

        state.updateFilter("sase-150")
        XCTAssertEqual(state.visibleRows.map(\.blockID), ["logged"])
        // Each term may match its own field once one of them is an ID.
        state.updateFilter("sase-281 held")
        XCTAssertEqual(state.visibleRows.map(\.blockID), ["held"])
        XCTAssertEqual(state.filterRow(for: state.visibleRows[0]).titleRanges, [0..<4])
        // Otherwise the filter is one phrase, as before.
        state.updateFilter("step held")
        XCTAssertEqual(state.visibleRows.count, 0)
        state.updateFilter("Second pre")
        XCTAssertEqual(state.visibleRows.map(\.blockID), ["second"])
        XCTAssertNil(state.sections.first { $0.id == "agent-match" })
    }

    func testPullInOffersFilterByAgent() throws {
        struct Close: Decodable {
            let unblocked: [TaskCompleteUnblocked]
            let stillBlocked: [TaskCompleteStillBlocked]

            enum CodingKeys: String, CodingKey {
                case unblocked
                case stillBlocked = "still_blocked"
            }
        }
        let close = try JSONDecoder().decode(
            Close.self,
            from: JSONSerialization.data(
                withJSONObject: XCTUnwrap(reply("close")["task_complete"])))
        let next = try XCTUnwrap(close.unblocked.first)
        XCTAssertEqual(next.agentIDs, ["sase-281", "k3", "sase-7"])
        XCTAssertEqual(close.stillBlocked.first?.agentIDs, next.agentIDs)
        var index = AgentFilterIndex()
        index.add(
            key: "next", text: next.text, agentIDs: next.agentIDs, fields: [], styled: true)
        let atRest = index["next", text: ""]
        XCTAssertTrue(atRest.matches)
        XCTAssertNil(atRest.agent?.match)
        index.apply(filter: "sase-9")
        XCTAssertFalse(index["next", text: ""].matches)
        index.apply(filter: "sase-7")
        let row = index["next", text: ""]
        XCTAssertTrue(row.matches)
        XCTAssertEqual(row.title, "Next step")
        XCTAssertEqual(row.agent?.match?.id, "sase-7")
        XCTAssertEqual(row.agent?.label, "🤖 sase-281")
        XCTAssertEqual(row.spokenTitle, "Next step, agent sase-7")
    }

    func testAReasonRowShowsTheAgentThatBobMatched() throws {
        let logged = try XCTUnwrap(candidates("wikilink").first { $0.blockID == "logged" })
        func content(_ query: String) -> PullInTaskRowContent {
            PullInTaskRowContent(
                candidate: logged, action: .insert(link: logged.replacement), query: query)
        }
        XCTAssertEqual(content("").agent?.label, "🤖 m9")
        XCTAssertNil(content("").agent?.match)
        XCTAssertEqual(content("sase-150").agent?.match?.id, "sase-150")
        XCTAssertFalse(content("sase-150").text.contains("🤖"))
        XCTAssertNil(content("logged").agent?.match)
    }

    // MARK: - Fixtures

    private func ordered(_ presentation: CapturePickerPresentation) -> [CapturePickerRow] {
        presentation.orderedRowIDs.compactMap { presentation.row(id: $0) }
    }

    /// Return and the arrow keys follow `orderedRowIDs`, so it must read as
    /// the card is drawn, with no task twice.
    private func assertRenderedInOrder(
        _ presentation: CapturePickerPresentation, _ name: String, line: UInt = #line
    ) {
        XCTAssertEqual(
            presentation.sections.flatMap(\.rows).map(\.id), presentation.orderedRowIDs, name,
            line: line)
        XCTAssertEqual(
            Set(presentation.orderedRowIDs).count, presentation.orderedRowIDs.count, name,
            line: line)
    }

    private static let replies: [String: Any] = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/agent-ids-replies.json")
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
            [CaptureCompletionCandidate].self, from: JSONSerialization.data(withJSONObject: rows))
    }

    private func candidates(_ name: String) throws -> [CaptureCompletionCandidate] {
        try decode(rawCandidates(name))
    }

    private func olderBob(_ name: String) throws -> [CaptureCompletionCandidate] {
        try decode(
            rawCandidates(name).map { row in row.filter { $0.key != "agent_ids" } })
    }

    private func gotoField() throws -> [String: Any] {
        try XCTUnwrap(reply("block_id_goto")["block_id"] as? [String: Any])
    }

    private func gotoIndex(_ field: [String: Any]) throws -> BlockIDPickerIndex {
        BlockIDPickerIndex(
            field: try JSONDecoder().decode(
                CaptureBlockIDField.self, from: JSONSerialization.data(withJSONObject: field)),
            candidates: [], route: "sase")
    }
}
