import CaptureCore
import XCTest

/// The File under card for a task tagged `#agent`. Every reply is a real Bob
/// answer from `Scripts/generate-agent-home-fixtures.sh`, looked up by draft, so
/// a request only gets one when the card built the draft Bob would see.
final class CaptureAgentHomeTests: XCTestCase {
    private static let task = "Fix the nightly sync %o:agent"

    // MARK: Decoding

    func testReplyCarriesNeedsAndLinks() throws {
        let need = try XCTUnwrap(handoff(Self.task).needs.first)
        XCTAssertEqual(need.title, "Fix the nightly sync")
        XCTAssertTrue(need.needsHome && need.needsName)
        XCTAssertNil(need.home)
        XCTAssertEqual(need.text, "🤖 Needs a home and a name")
        XCTAssertEqual(
            need.splice?.applied(id: "dev^x", to: Self.task)?.draft, "\(Self.task) @dev^x")

        let link = try XCTUnwrap(handoff("\(Self.task) @sase_bob^mine").dayLinks.first)
        XCTAssertEqual(link.task, "sase_bob:mine")
        XCTAssertEqual(link.home, "sase_bob")
        XCTAssertEqual(link.outcome, "linked")

        let refusal = try failure("write", Self.task)
        XCTAssertEqual(refusal.code, CaptureAgentHomeRequired.code)
        XCTAssertEqual(refusal.agentHomeRequired?.items, [need])
        XCTAssertEqual(
            CaptureAgentPresentation.refusalText(refusal.error),
            "\"Fix the nightly sync\" needs a home and a name before an agent can take it — "
                + "add `@<area-or-project>^fix-nightly-sync`")
    }

    func testOlderOrMalformedReplyNeverFailsTheCapture() throws {
        for value in ["", #","agent_handoff":null"#, #","agent_handoff":"broken""#] {
            XCTAssertNil(try success(adding: value).agentHandoff, value)
        }
        let handoff = try XCTUnwrap(
            success(
                adding: #","agent_handoff":{"supported":true,"needs":[7,{"missing":["home"]}],"#
                    + #""day_links":[{"task":"a:b","outcome":"later"},"x"]}"#
            ).agentHandoff)
        XCTAssertEqual(handoff.needs.map(\.missing), [["home"]])
        XCTAssertFalse(handoff.needs[0].canAnswer(in: "anything"))
        XCTAssertEqual(handoff.dayLinks.map(\.outcome), ["later"])
        XCTAssertEqual(CaptureAgentPresentation.linkLines(handoff.dayLinks), [])
    }

    // MARK: Preview lines

    func testNeedLinesSayWhatIsMissingAndHintOnlyWhereReturnAsks() throws {
        XCTAssertEqual(
            try needLines(Self.task), ["🤖 Needs a home and a name · ↩ choose"])
        XCTAssertEqual(
            try needLines(Self.batch),
            ["🤖 Needs a home and a name · Plan the trip · ↩ choose", "🤖 Needs a name · Call Ada"])
        // Bob offers no edit for a template, so Return cannot ask.
        XCTAssertEqual(
            try needLines(Self.template),
            ["🤖 Needs a name · Fix this", "🤖 Needs a name · Fix that"])
    }

    func testLinkLinesUseBobsWordsAndDimTheQuietOnes() throws {
        XCTAssertEqual(
            try linkLines("@sase_bob+fix-nightly-sync %o:agent"),
            [CaptureAgentLine(text: "🍅 links under FIX")])
        XCTAssertEqual(
            try linkLines("Ship it %s3 %o:agent @sase_bob^ship-it"),
            [CaptureAgentLine(text: "🍅 links in when the agent starts", isDimmed: true)])
        let written = try XCTUnwrap(success("write", Self.batchDone).agentHandoff)
        XCTAssertEqual(
            CaptureAgentPresentation.linkLines(written.dayLinks).map(\.text),
            ["🍅 linked under READ · 3 tasks"])
        let mixed = [
            CaptureAgentDayLink(task: "a:x", outcome: "linked", text: "🍅 links under FIX"),
            CaptureAgentDayLink(task: "a:y", outcome: "blocked", text: "🍅 links in later"),
            CaptureAgentDayLink(task: "a:z", outcome: "closed"),
        ]
        XCTAssertEqual(
            CaptureAgentPresentation.linkLines(mixed),
            [
                CaptureAgentLine(text: "🍅 links under FIX · a:x"),
                CaptureAgentLine(text: "🍅 links in later · a:y", isDimmed: true),
            ])
    }

    // MARK: Home and name

    func testCardAsksForTheHomeFirstAndNamesTheTaskThere() throws {
        var card = try card(Self.task, lastUsedHome: "sase_bob")
        XCTAssertEqual(card.agent?.headerTitle, "Give this task a home")
        XCTAssertEqual(card.contextLine, "Fix the nightly sync")
        // No inbox, and the last agent home leads.
        XCTAssertEqual(card.orderedTargets.map(\.route), ["sase_bob", "books", "dev", "sase"])
        XCTAssertEqual(card.homeDetails["sase_bob"], "project · dev › sase")
        XCTAssertEqual(card.homeDetails["sase"], "project · dev")
        XCTAssertEqual(card.homeDetails["dev"], "area")
        XCTAssertEqual(card.agentReadiness, .waiting)

        try settle(&card)
        XCTAssertEqual(card.agent?.name, "fix-nightly-sync-2")
        XCTAssertEqual(card.agentReadiness, .ready(answer: "sase_bob^fix-nightly-sync-2"))
        XCTAssertEqual(
            card.agentStatusLine, .init(text: "🍅 links under FIX · plan 11 → 12 of 13"))
        XCTAssertEqual(
            card.agentDraft(answer: "sase_bob^fix-nightly-sync-2")?.draft,
            "\(Self.task) @sase_bob^fix-nightly-sync-2")
    }

    func testOldNameStaysWhileTheNextHomeLoads() throws {
        var card = try card(Self.task, lastUsedHome: "sase_bob")
        try settle(&card)
        card.moveAgentHighlight(by: 1)
        XCTAssertEqual(card.agentHome, "books")
        XCTAssertEqual(card.agent?.name, "fix-nightly-sync-2")
        XCTAssertTrue(card.isAgentNameStale)
        XCTAssertEqual(card.agentReadiness, .waiting)
        XCTAssertEqual(card.agentStatusLine?.isDimmed, true)
        XCTAssertEqual(card.agentStatusLine?.text, "🍅 links under FIX · plan 11 → 12 of 13")

        try settle(&card)
        XCTAssertEqual(card.agent?.name, "fix-nightly-sync")
        XCTAssertFalse(card.isAgentNameStale)
        XCTAssertEqual(card.agentStatusLine?.text, "🍅 links under READ · plan 11 → 12 of 13")

        // A home seen before needs no second answer.
        card.moveAgentHighlight(by: -1)
        XCTAssertEqual(card.agent?.name, "fix-nightly-sync-2")
        XCTAssertNil(card.agentRequest)
    }

    func testAUsedNameShowsBobsRowAndHoldsReturn() throws {
        var card = try card(Self.task, lastUsedHome: "sase_bob")
        try settle(&card)
        card.applyAgentName("fix-nightly-sync")
        guard case .held(let reason) = card.agentReadiness else {
            return XCTFail("a used name must hold Return")
        }
        XCTAssertTrue(
            reason.hasPrefix("^fix-nightly-sync is already used — Fix the nightly sync · line "),
            reason)
        XCTAssertEqual(card.agentStatusLine, .init(text: reason, isProblem: true))
        XCTAssertNil(card.agentRequest)

        card.applyAgentName("not a name")
        guard case .held(let rule) = card.agentReadiness else { return XCTFail("not held") }
        XCTAssertTrue(rule.contains("A-Z, a-z, 0-9 or '-'"), rule)
        card.applyAgentName("")
        XCTAssertEqual(card.agentReadiness, .held("Type a name for this task"))
        card.applyAgentName("mine")
        XCTAssertEqual(card.agentReadiness, .ready(answer: "sase_bob^mine"))
    }

    func testATypedNameSurvivesANewHomeAndTabGoesBackToBobsIdeas() throws {
        var card = try card(Self.task, lastUsedHome: "sase_bob")
        try settle(&card)
        XCTAssertTrue(card.cycleAgentName(by: 1))
        XCTAssertEqual(card.agent?.name, "fix-nightly")
        XCTAssertTrue(card.cycleAgentName(by: 1))
        XCTAssertEqual(card.agent?.name, "fix-nightly-sync-2")
        XCTAssertTrue(card.cycleAgentName(by: -1))
        XCTAssertEqual(card.agent?.name, "fix-nightly")

        card.applyAgentName("mine")
        card.highlightAgentHome("dev")
        XCTAssertEqual(card.agent?.name, "mine")
        XCTAssertFalse(card.isAgentNameStale)
        card.highlightAgentHome("sase_bob")
        XCTAssertTrue(card.cycleAgentName(by: 1))
        XCTAssertEqual(card.agent?.name, "fix-nightly-sync-2")
    }

    func testCaretAndAtMoveBetweenTheFields() throws {
        var card = try card(Self.task, lastUsedHome: nil)
        XCTAssertEqual(card.agent?.field, .home)
        card.applyAgentHomeFilter("sase_^mine")
        XCTAssertEqual(card.filterText, "sase_")
        XCTAssertEqual(card.agentHome, "sase_bob")
        XCTAssertEqual(card.agent?.field, .name)
        XCTAssertEqual(card.agent?.name, "mine")

        card.applyAgentName("mine@boo")
        XCTAssertEqual(card.agent?.name, "mine")
        XCTAssertEqual(card.agent?.field, .home)
        XCTAssertEqual(card.agentHome, "books")

        card.applyAgentHomeFilter("nowhere")
        XCTAssertEqual(card.agentReadiness, .held("No matching homes"))
        XCTAssertNil(card.agentRequest)
    }

    // MARK: Only one part missing

    func testAMissingNameNeedsOneFieldAndNoWait() throws {
        let draft = "\(Self.task) @sase_bob"
        var card = try card(draft, lastUsedHome: "dev")
        XCTAssertEqual(card.agent?.headerTitle, "Give this task a name")
        XCTAssertEqual(card.orderedTargets, [])
        XCTAssertEqual(card.agent?.field, .name)
        XCTAssertEqual(card.agentHome, "sase_bob")
        // Bob's own idea is free, so Return works at once.
        XCTAssertEqual(card.agentReadiness, .ready(answer: "fix-nightly-sync-2"))
        XCTAssertEqual(
            card.agentDraft(answer: "fix-nightly-sync-2")?.draft, "\(draft)^fix-nightly-sync-2")

        // The arrows have no homes to move through, so they step the names.
        card.moveAgentHighlight(by: 1)
        XCTAssertEqual(card.agent?.name, "fix-nightly")
        // A typed name has to be checked against the names in use.
        card.applyAgentName("fix-nightly-sync")
        XCTAssertEqual(card.agentReadiness, .waiting)
        try settle(&card)
        guard case .held = card.agentReadiness else { return XCTFail("not held") }
    }

    func testAMissingHomeKeepsTheNameTheDraftHas() throws {
        var card = try card("@mac_inbox^mail-rules Write mail rules %o:agent", lastUsedHome: "dev")
        XCTAssertEqual(card.agentReadiness, .ready(answer: "dev"))
        XCTAssertFalse(card.cycleAgentName(by: 1))
        card.applyAgentHomeFilter("dev^other")
        XCTAssertEqual(card.agent?.field, .home)
        XCTAssertEqual(card.agentReadiness, .ready(answer: "dev"))
        try settle(&card)
        XCTAssertEqual(card.agentStatusLine?.text, "🍅 links under READ · plan 11 → 12 of 13")
        XCTAssertEqual(
            card.agentDraft(answer: "dev")?.draft, "@dev^mail-rules Write mail rules %o:agent")
    }

    func testBobsRefusalOfThisAnswerHoldsReturn() throws {
        var card = try card(Self.task, lastUsedHome: "sase_bob")
        try settle(&card)
        // Someone else took the name after Bob listed the free ones.
        let refused = try response("preview", "\(Self.task) @sase_bob^fix-nightly-sync")
        card.acceptAgentOutcome(
            card.agentOutcome(from: refused), answer: "sase_bob^fix-nightly-sync-2")
        guard case .held(let reason) = card.agentReadiness else { return XCTFail("not held") }
        XCTAssertTrue(reason.contains("^fix-nightly-sync already exists"), reason)
    }

    // MARK: Several tasks

    func testSeveralTasksAreAskedInDraftOrder() throws {
        var card = try card(Self.batch, lastUsedHome: "dev")
        XCTAssertEqual(card.contextLine, "Plan the trip · 1 more after this")
        try settle(&card)
        // The line is about this task, not about the one that was ready.
        XCTAssertEqual(card.agentStatusLine?.text, "🍅 links under READ · plan 11 → 13 of 13")
        let next = try XCTUnwrap(card.agentDraft(answer: "dev^plan-trip")?.draft)

        var second = try self.card(next, lastUsedHome: "dev")
        XCTAssertEqual(second.contextLine, "Call Ada")
        XCTAssertEqual(second.agent?.headerTitle, "Give this task a name")
        try settle(&second)
        XCTAssertEqual(second.agentDraft(answer: "call-ada")?.draft, Self.batchDone)
    }

    func testAListItemMovesOutWithBobsWholeEdit() throws {
        let draft = "@mac_inbox\n- Sweep the porch %o:agent\n- Buy milk"
        var card = try card(draft, lastUsedHome: "dev")
        try settle(&card)
        XCTAssertEqual(
            card.agentDraft(answer: "dev^sweep-porch")?.draft,
            "@mac_inbox\n- Buy milk\n\nSweep the porch %o:agent @dev^sweep-porch")
    }

    func testNoAnswerWhereBobOffersNoEditOrReadsOtherBytes() throws {
        let needs = try handoff(Self.template).needs
        XCTAssertNil(CaptureAgentPresentation.firstAnswerable(needs, in: Self.template))
        let refusal = CaptureAgentPresentation.refusalText(
            try failure("write", Self.template).error)
        XCTAssertTrue(refusal.contains("add `^fix-2`"), refusal)
        XCTAssertFalse(refusal.contains("bob capture"), refusal)

        // macOS decomposes process arguments, so Bob's offsets do not fit `é`.
        let need = CaptureAgentNeed(
            missing: ["home"],
            splice: CaptureBlockIDSplice(range: CaptureRange(start: 0, end: 0)))
        XCTAssertTrue(need.canAnswer(in: "cafe"))
        XCTAssertFalse(need.canAnswer(in: "caf\u{E9}"))
    }

    // MARK: Inbox card

    func testATaskForAnAgentCannotStayInItsInbox() throws {
        let route = try XCTUnwrap(
            success("preview", "@mac_inbox+sort-mail %o:agent").inboxRoute)
        XCTAssertEqual(route.candidates.map(\.required), [true])
        // Its status does not change, so the line does not claim that it does.
        XCTAssertEqual(
            CaptureInboxRoutePresentation.previewSummary(candidates: route.candidates),
            "Inbox · Sort the mail · ↩ choose where it goes")
        var choice = CaptureInboxRouteChoiceState(
            candidates: route.candidates, destinations: route.destinations ?? [])
        XCTAssertTrue(choice.currentMustMove)
        XCTAssertFalse(choice.destinations.contains { $0.route == "mac_inbox" })
        choice.answerKeepCurrent()
        XCTAssertFalse(choice.isComplete)
        choice.answerMoveCurrent(destination: "sase.md")
        XCTAssertTrue(choice.isComplete)

        XCTAssertFalse(CaptureInboxRouteCandidate(key: "a").required)
    }

    // MARK: Helpers

    private static let batch =
        "Plan the trip %o:agent\n\nPay the bill %o:agent @books^bill\n\nCall Ada %o:agent @dev"
    private static let batchDone =
        "Plan the trip %o:agent @dev^plan-trip\n\nPay the bill %o:agent @books^bill\n\n"
        + "Call Ada %o:agent @dev^call-ada"
    private static let template = "Fix {0} @books %o:agent %t\n\nthis\nthat"

    /// The card as Return opens it on `draft`.
    private func card(
        _ draft: String, lastUsedHome: String?
    ) throws -> CaptureRefParentPickerState {
        let handoff = try handoff(draft)
        let first = try XCTUnwrap(
            CaptureAgentPresentation.firstAnswerable(handoff.needs, in: draft))
        return CaptureRefParentPickerState(
            agent: CaptureAgentHomeState(
                need: first.need, moreAfter: first.moreAfter,
                linkedBefore: Set(handoff.dayLinks.map(\.task))),
            draft: draft,
            targets: try decode(CaptureTargetsResponse.self, "named", "targets").targets,
            lastUsedHome: lastUsedHome)
    }

    /// Answers the card from the recording until it has nothing left to ask.
    private func settle(
        _ card: inout CaptureRefParentPickerState,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        for _ in 0..<4 {
            switch card.agentRequest {
            case .names(let home, let draft, let cursor):
                let reply = try decode(CaptureCompletionResponse.self, "complete", draft)
                XCTAssertEqual(reply.cursor, cursor, file: file, line: line)
                card.acceptAgentNames(CaptureAgentNames(field: reply.blockID), home: home)
            case .outcome(let answer, let draft):
                card.acceptAgentOutcome(
                    card.agentOutcome(from: try response("preview", draft)), answer: answer)
            case nil:
                return
            }
        }
        XCTFail("the card kept asking", file: file, line: line)
    }

    private func needLines(_ draft: String) throws -> [String] {
        CaptureAgentPresentation.needLines(try handoff(draft).needs, in: draft).map(\.text)
    }

    private func linkLines(_ draft: String) throws -> [CaptureAgentLine] {
        CaptureAgentPresentation.linkLines(try handoff(draft).dayLinks)
    }

    private func handoff(_ draft: String) throws -> CaptureAgentHandoff {
        try XCTUnwrap(success("preview", draft).agentHandoff)
    }

    private func success(_ command: String, _ draft: String) throws -> CaptureCommandSuccess {
        guard case .success(let success) = try response(command, draft) else {
            throw ReplyError(description: "Bob refused \(draft)")
        }
        return success
    }

    private func failure(_ command: String, _ draft: String) throws -> CaptureCommandFailure {
        guard case .failure(let failure) = try response(command, draft) else {
            throw ReplyError(description: "Bob accepted \(draft)")
        }
        return failure
    }

    private func response(_ command: String, _ draft: String) throws -> CaptureCommandResponse {
        try decode(CaptureCommandResponse.self, command, draft)
    }

    /// A recorded dry run with other text at its end.
    private func success(adding text: String) throws -> CaptureCommandSuccess {
        var reply = try Self.reply("preview", Self.task)
        reply["agent_handoff"] = nil
        let data = try JSONSerialization.data(withJSONObject: reply)
        let json = String(decoding: data, as: UTF8.self).dropLast() + text + "}"
        return try JSONDecoder().decode(CaptureCommandSuccess.self, from: Data(json.utf8))
    }

    private func decode<Reply: Decodable>(
        _ type: Reply.Type, _ command: String, _ draft: String
    ) throws -> Reply {
        let data = try JSONSerialization.data(withJSONObject: Self.reply(command, draft))
        return try JSONDecoder().decode(type, from: data)
    }

    private static func reply(_ command: String, _ draft: String) throws -> [String: Any] {
        let root = try XCTUnwrap(try replies.get()[command] as? [String: Any])
        return try XCTUnwrap(root[draft] as? [String: Any], "no \(command) for \(draft)")
    }

    nonisolated(unsafe) private static let replies = Result {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/agent-home-replies.json")
        return try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }
}

private struct ReplyError: Error, CustomStringConvertible {
    let description: String
}
