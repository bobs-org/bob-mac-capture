import CaptureCore
import XCTest

/// Bob's `question_close`, `question_filed`, and `question_declined` reports and
/// the answer row. The JSON fixtures are real Bob replies from `Scripts/generate-question-fixtures.sh`.
final class CaptureQuestionCloseTests: XCTestCase {
    func testPreviewAndRefusalCarryTheSameEdit() throws {
        let report = try XCTUnwrap(success("question-missing").questionClose)
        XCTAssertEqual(
            report.questions, [CaptureUnfiledQuestion(title: "Which port?", note: "dev.md")])
        XCTAssertEqual(report.form?.missing, [.answer])
        XCTAssertNil(report.formError)
        let edit = try XCTUnwrap(report.draftEdit)
        XCTAssertEqual(edit.applied(to: "!dev:port"), "!dev:port\n- answer:: ")
        XCTAssertEqual(edit.cursorAfter, "!dev:port\n- answer:: ".utf8.count)
        XCTAssertFalse(report.opensRootMenu)

        let refusal = try failure("question-required")
        XCTAssertEqual(refusal.code, CaptureQuestionCloseReport.requiredCode)
        XCTAssertEqual(refusal.questionClose, report)

        let banner = CaptureQuestionClosePresentation(report: report)
        XCTAssertEqual(banner.title, "This question needs an answer")
        XCTAssertEqual(banner.detail, "Return adds it to the draft")
        XCTAssertEqual(banner.primaryActionTitle, "Fill In")
        XCTAssertEqual(banner.nextStep, "Write the answer, then press Return")
    }

    /// Read from Bob's modes, so an ID that is still being typed does not count.
    func testParseKnowsWhichDraftsFinishATask() throws {
        for (name, finishes) in [
            ("question-unread-parse", true),
            ("question-ready-parse", true),
            ("question-ordinary-parse", true),
            ("question-mixed-parse", true),
            ("question-declined-bare-parse", true),
            ("question-declined-typed-parse", true),
            ("task-complete-parse-bang", false),
            ("directive-parse-batch-three-items", false),
        ] {
            XCTAssertEqual(try parse(name).finishesTask, finishes, name)
        }
        XCTAssertEqual(try parse("question-mixed-parse").mode, "task", "only an item says so")
    }

    func testBlankFieldOnlyMovesTheCaret() throws {
        let draft = "!dev:port\n- answer:: "
        let report = try XCTUnwrap(success("question-blank").questionClose)
        let edit = try XCTUnwrap(report.draftEdit)
        XCTAssertEqual(edit.applied(to: draft), draft)
        XCTAssertEqual(edit.cursorAfter, "!dev:port\n- answer:: ".utf8.count)
        let banner = CaptureQuestionClosePresentation(report: report)
        XCTAssertEqual(banner.title, "This question needs an answer")
        XCTAssertEqual(banner.detail, "Return moves to the empty field")
    }

    func testAnAnsweredQuestionInAnInboxNeedsARoot() throws {
        let report = try XCTUnwrap(success("question-root-missing").questionClose)
        let form = try XCTUnwrap(report.form)
        XCTAssertEqual(form.missing, [.root])
        XCTAssertEqual(form.answer?.text, "No, half is free.")
        XCTAssertNil(form.root)
        XCTAssertEqual(
            form.roots,
            [
                .init(link: "[[dev]]", title: "Dev", area: "Dev"),
                .init(link: "[[gateway]]", title: "Gateway", kind: "project", area: "Dev"),
                .init(link: "[[home]]", title: "Home", area: "Home"),
            ])
        XCTAssertEqual(
            report.draftEdit?.applied(to: "!mac_inbox:disk"), "!mac_inbox:disk\n- root:: ")
        XCTAssertTrue(report.opensRootMenu)

        let reason = "mac_inbox is an inbox note — pick an area or a root project"
        XCTAssertEqual(form.rootProblem, reason)
        let banner = CaptureQuestionClosePresentation(report: report)
        XCTAssertEqual(banner.title, "This question needs a root")
        XCTAssertEqual(banner.detail, "\(reason) · Return adds it to the draft")
        XCTAssertEqual(banner.nextStep, "Choose a root, then press Return")

        let both = try XCTUnwrap(success("question-both-missing").questionClose)
        XCTAssertFalse(both.opensRootMenu, "the caret is on the answer")
        let bothBanner = CaptureQuestionClosePresentation(report: both)
        XCTAssertEqual(bothBanner.title, "This question needs an answer and a root")
        XCTAssertEqual(bothBanner.detail, banner.detail)
        XCTAssertEqual(bothBanner.nextStep, "Write the answer, then press Return")
    }

    func testOnlyAnAnswerTheDraftWroteNeedsNoReading() throws {
        let typed = try XCTUnwrap(success("question-ready").questionFiled)
        XCTAssertEqual(typed.form.answer?.source, .input)
        XCTAssertFalse(typed.answerIsFromElsewhere)

        let unread = try XCTUnwrap(success("question-unread").questionFiled)
        XCTAssertEqual(unread.form.answer?.source, .task)
        XCTAssertTrue(unread.answerIsFromElsewhere)
        XCTAssertEqual(
            unread.form.root,
            .init(link: "[[dev]]", note: "dev.md", title: "Dev", source: .task))
        let record = try XCTUnwrap(CaptureQuestionRecordPresentation(filed: unread))
        XCTAssertEqual(record.properties.map(\.resolvedDisplay), ["Dev", "Run `bob pair`."])
        XCTAssertEqual(record.details.map(\.text), ["Pairing is per device."])

        for json in [
            #"{"text":"Yes.","source":"record"}"#, #"{"text":"Yes.","source":"later"}"#,
            #"{"text":"Yes."}"#, "null",
        ] {
            let filed = try JSONDecoder().decode(
                CaptureQuestionFiled.self,
                from: Data(#"{"action":"filed","form":{"answer":\#(json)}}"#.utf8))
            XCTAssertTrue(filed.answerIsFromElsewhere, json)
        }
    }

    func testTwoQuestionsHaveNoEdit() throws {
        let batch = try success("question-batch")
        XCTAssertEqual(batch.normalizedCaptures.count, 2)
        let report = try XCTUnwrap(batch.questionClose)
        XCTAssertNil(report.draftEdit)
        let banner = CaptureQuestionClosePresentation(report: report)
        XCTAssertEqual(banner.title, "2 questions need their answers filed first")
        XCTAssertEqual(banner.detail, "Which port? · How do I pair?")
        XCTAssertNil(banner.primaryActionTitle)
    }

    func testBannerNamesEveryMissingPart() {
        func banner(
            _ missing: [CaptureQuestionForm.Missing], takenBy: String? = nil,
            error: CaptureQuestionFormError? = nil, edit: Bool = true
        ) -> CaptureQuestionClosePresentation {
            CaptureQuestionClosePresentation(
                report: CaptureQuestionCloseReport(
                    questions: [CaptureUnfiledQuestion(title: "Which port?")],
                    form: error == nil
                        ? CaptureQuestionForm(
                            missing: missing, record: .init(title: "Which port?", takenBy: takenBy))
                        : nil,
                    formError: error,
                    draftEdit: edit
                        ? CaptureQuestionDraftEdit(
                            replacementRange: CaptureRange(start: 0, end: 0), replacement: "x",
                            cursorAfter: 1) : nil))
        }
        XCTAssertEqual(
            banner([.answer, .root, .title]).title,
            "This question needs an answer, a root, and another title")
        XCTAssertEqual(
            banner([.title], takenBy: "question/which_port.md").detail,
            "question/which_port.md has its filename · Return adds it to the draft")
        let refused = banner(
            [], error: CaptureQuestionFormError(message: "the album has no root yet"), edit: false)
        XCTAssertEqual(refused.title, "This question needs its answer filed first")
        XCTAssertEqual(refused.detail, "Which port? — the album has no root yet")
        XCTAssertEqual(refused.nextStep, refused.title)
    }

    // MARK: - No record

    func testBothPreviewsOfferToCloseWithoutARecord() throws {
        let bullet = "\n- record:: no"
        for (name, draft, declined) in [
            ("question-missing", "!dev:port", "!dev:port\(bullet)"),
            ("question-blank", "!dev:port\n- answer:: ", "!dev:port\(bullet)"),
            ("question-root-missing", "!mac_inbox:disk", "!mac_inbox:disk\(bullet)"),
        ] {
            let edit = try XCTUnwrap(success(name).questionClose?.declineEdit, name)
            XCTAssertTrue(edit.changes(draft), name)
            XCTAssertEqual(edit.applied(to: draft), declined, name)
            XCTAssertEqual(edit.cursorAfter, declined.utf8.count, name)
        }
        for (name, draft, declined) in [
            ("question-unread", "!dev:pair", "!dev:pair\(bullet)"),
            (
                "question-ready", "!dev:port\n- answer:: Port 8080.\n- Only on the tailnet.",
                "!dev:port\n- answer:: Port 8080.\(bullet)\n- Only on the tailnet."
            ),
            ("question-mixed", "Buy milk\n\n!dev:pair", "Buy milk\n\n!dev:pair\(bullet)"),
        ] {
            let edit = try XCTUnwrap(success(name).questionFiled?.declineEdit, name)
            XCTAssertEqual(edit.applied(to: draft), declined, name)
        }
        XCTAssertNil(try success("question-batch").questionClose?.declineEdit)
    }

    /// The banner shows an answer only when No record would keep one unread.
    func testTheBannerShowsAnAnswerNoRecordWouldKeep() throws {
        let unread = try XCTUnwrap(success("question-root-missing").questionClose)
        XCTAssertEqual(
            CaptureQuestionClosePresentation(report: unread).answer?.text, "No, half is free.")
        XCTAssertNil(try XCTUnwrap(success("question-missing").questionClose).answerToRead)

        func report(_ source: CaptureQuestionForm.AnswerSource?, offered: Bool = true)
            -> CaptureQuestionCloseReport
        {
            CaptureQuestionCloseReport(
                form: CaptureQuestionForm(answer: .init(text: "Yes.", source: source)),
                declineEdit: offered
                    ? CaptureQuestionDraftEdit(
                        replacementRange: CaptureRange(start: 0, end: 0), replacement: "x",
                        cursorAfter: 1) : nil)
        }
        XCTAssertNil(report(.input).answerToRead, "the draft wrote it")
        XCTAssertNil(report(.task, offered: false).answerToRead)
        XCTAssertEqual(report(.task).answerToRead?.text, "Yes.")
        XCTAssertEqual(report(nil).answerToRead?.text, "Yes.")
    }

    func testADeclinedDraftShowsTheAnswerThatStays() throws {
        let bare = try success("question-declined-bare")
        XCTAssertNil(bare.questionClose)
        XCTAssertNil(bare.questionFiled)
        let none = try XCTUnwrap(bare.questionDeclined)
        XCTAssertNil(none.answer)
        XCTAssertFalse(none.answerIsFromElsewhere, "there is nothing to read")
        let empty = CaptureQuestionDeclinedPresentation(declined: none)
        XCTAssertEqual(empty.title, "Closes without a record")
        XCTAssertEqual(empty.answer, "No answer")
        XCTAssertFalse(empty.hasAnswer)
        XCTAssertEqual(empty.accessibilityLabel, "Closes without a record. No answer")

        let typed = try XCTUnwrap(success("question-declined-typed").questionDeclined)
        XCTAssertFalse(typed.answerIsFromElsewhere)
        XCTAssertEqual(CaptureQuestionDeclinedPresentation(declined: typed).answer, "Port 8080.")

        let unread = try XCTUnwrap(success("question-declined-unread").questionDeclined)
        XCTAssertTrue(unread.answerIsFromElsewhere)
        XCTAssertEqual(try success("question-declined-written").questionDeclined, unread)
        let card = CaptureQuestionDeclinedPresentation(declined: unread)
        XCTAssertEqual(card.answer, "Run `bob pair`.")
        XCTAssertEqual(card.details.map(\.text), ["Pairing is per device."])
        XCTAssertEqual(
            card.accessibilityLabel, "Closes without a record. Answer: Run `bob pair`.")

        // Bob reports the same answer before and after the choice.
        let shown = try XCTUnwrap(success("question-unread").questionFiled?.form.answer)
        XCTAssertTrue(try XCTUnwrap(unread.answer).readsLike(shown))
        XCTAssertFalse(try XCTUnwrap(unread.answer).readsLike(nil))
        XCTAssertFalse(shown.readsLike(.init(text: shown.text)), "its notes changed")
    }

    func testARefusedDeclineOffersNoEdit() throws {
        let refused = try success("question-decline-refused")
        XCTAssertNil(refused.questionDeclined)
        let report = try XCTUnwrap(refused.questionClose)
        XCTAssertEqual(report.formError?.code, "answer_filed")
        XCTAssertNil(report.draftEdit)
        XCTAssertNil(report.declineEdit)
        let banner = CaptureQuestionClosePresentation(report: report)
        XCTAssertEqual(banner.title, "This question already has a record")
        XCTAssertNil(banner.primaryActionTitle)
    }

    func testTheChoiceSaysWhatItDoes() {
        typealias Words = CaptureQuestionDeclinedPresentation
        XCTAssertEqual(Words.actionTitle, "No record")
        XCTAssertEqual(Words.actionAccessibilityLabel, "Close without a record")
        XCTAssertEqual(Words.actionAccessibilityHint, "Control-D")
    }

    func testAMalformedDeclineCostsOnlyTheChoice() throws {
        for value in ["7", "null", #"{"replacement":"x"}"#] {
            let filed = try JSONDecoder().decode(
                CaptureQuestionFiled.self,
                from: Data(#"{"action":"filed","form":{},"decline_edit":\#(value)}"#.utf8))
            XCTAssertNil(filed.declineEdit, value)
            let report = try JSONDecoder().decode(
                CaptureQuestionCloseReport.self,
                from: Data(#"{"questions":[],"decline_edit":\#(value)}"#.utf8))
            XCTAssertNil(report.declineEdit, value)
        }
        let nothing = CaptureQuestionDraftEdit(
            replacementRange: CaptureRange(start: 0, end: 1), replacement: "!", cursorAfter: 1)
        XCTAssertFalse(nothing.changes("!dev:pair"), "the draft would still file its answer")
        let split = CaptureQuestionDraftEdit(
            replacementRange: CaptureRange(start: 4, end: 5), replacement: "!", cursorAfter: 5)
        XCTAssertFalse(split.changes("café x"))
    }

    func testEditOffACharacterBoundaryDoesNotApply() {
        func edit(_ start: Int, _ end: Int, cursor: Int) -> CaptureQuestionDraftEdit {
            CaptureQuestionDraftEdit(
                replacementRange: CaptureRange(start: start, end: end), replacement: "!",
                cursorAfter: cursor)
        }
        XCTAssertEqual(edit(5, 5, cursor: 6).applied(to: "café x"), "café! x")
        XCTAssertNil(edit(4, 5, cursor: 5).applied(to: "café x"), "inside é")
        XCTAssertNil(edit(0, 1, cursor: 4).applied(to: "café x"), "caret inside é")
        XCTAssertNil(edit(9, 9, cursor: 10).applied(to: "café x"), "past the end")
    }

    func testReadyDraftPreviewsItsRecord() throws {
        let ready = try success("question-ready")
        XCTAssertNil(ready.questionClose)
        let filed = try XCTUnwrap(ready.questionFiled)
        XCTAssertEqual(try success("question-written").questionFiled, filed)

        let record = try XCTUnwrap(CaptureQuestionRecordPresentation(filed: filed))
        XCTAssertEqual(record.heading, "New question record")
        XCTAssertEqual(record.title, "Which port?")
        XCTAssertEqual(record.path, "question/which_port.md")
        XCTAssertEqual(record.properties.map(\.label), ["Root", "Answer"])
        XCTAssertEqual(
            record.properties.map(\.resolvedDisplay), ["Dev", "Port 8080."])
        XCTAssertEqual(record.details.map(\.text), ["Only on the tailnet."])
        XCTAssertTrue(record.markdown.contains("answer: \"Port 8080.\""), record.markdown)
        XCTAssertEqual(
            record.accessibilityLabel,
            "New question record. Which port?. Path question/which_port.md")
    }

    func testRecordHeadingFollowsTheAction() {
        func record(_ action: String, path: String? = "question/a.md")
            -> CaptureQuestionRecordPresentation?
        {
            CaptureQuestionRecordPresentation(
                filed: CaptureQuestionFiled(
                    action: action,
                    form: CaptureQuestionForm(
                        root: .init(link: "[[pets]]", note: "pets.md", title: "Pets"),
                        record: .init(title: "A?", path: path))))
        }
        XCTAssertEqual(record("updated")?.heading, "Updated question record")
        XCTAssertEqual(record("unchanged")?.heading, "Question record, already filed")
        XCTAssertEqual(record("filed")?.properties.map(\.display), ["Pets"])
        XCTAssertNil(record("filed", path: nil))
    }

    func testOlderOrMalformedRepliesStillDecode() throws {
        let older = try success("question-missing", replacing: ["question_close": nil])
        XCTAssertNil(older.questionClose)
        XCTAssertNil(older.questionFiled)
        XCTAssertNil(older.questionDeclined)
        XCTAssertEqual(older.kind, "task_complete")
        for value: Any in [NSNull(), "broken", [Any]()] {
            let reply = try success(
                "question-ready",
                replacing: [
                    "question_close": value, "question_filed": value, "question_declined": value,
                ])
            XCTAssertNil(reply.questionClose, "\(value)")
            XCTAssertNil(reply.questionDeclined, "\(value)")
            XCTAssertNil(reply.questionFiled, "\(value)")
        }
        let partial = try JSONDecoder().decode(
            CaptureQuestionCloseReport.self,
            from: Data(
                #"""
                {"questions":[7,{"title":"A?"}],"form":{"missing":["answer","later"]},
                 "draft_edit":{"replacement":"x"}}
                """#.utf8))
        XCTAssertEqual(partial.questions.map(\.title), ["A?"])
        XCTAssertEqual(partial.form?.missing, [.answer])
        XCTAssertNil(partial.draftEdit, "an edit Bob did not finish is no edit")

        // A Bob from before roots names a topic. Its edit still applies.
        let topics = try JSONDecoder().decode(
            CaptureQuestionCloseReport.self,
            from: Data(
                #"""
                {"questions":[{"title":"A?"}],
                 "form":{"missing":["topic"],"topic":null,"topics":[{"key":"a","label":"A"}]},
                 "draft_edit":{"replacement_range":{"start":2,"end":2},"replacement":"!",
                  "cursor_after":3}}
                """#.utf8))
        XCTAssertEqual(topics.form?.missing, [])
        XCTAssertNil(topics.form?.root)
        XCTAssertEqual(topics.draftEdit?.applied(to: "ab"), "ab!")
        XCTAssertEqual(
            CaptureQuestionClosePresentation(report: topics).title,
            "This question needs its answer filed first")
    }

    func testAnswerRowDropsTheMarkerItsMarkReplaces() throws {
        let block = try XCTUnwrap(success("question-ready").taskBlocks.first)
        let rows = CaptureTaskBlockPresentation(block: block, dryRun: true).rows
        let answer = try XCTUnwrap(rows.first { $0.answer != nil })
        let text = "**ANSWER:** *2026-12-22 09:30* — Port 8080. · [[question/which_port|❓ record]]"
        XCTAssertEqual(rows.compactMap(\.answer?.text), [text])
        XCTAssertEqual(answer.change, .added)
        XCTAssertEqual(answer.displayText, text)
        XCTAssertEqual(answer.spokenContent, text)
        XCTAssertTrue(answer.content.contains("🅰️"), "the row still holds Bob's exact bytes")
        XCTAssertEqual(answer.answerTokens.map(\.text).joined(), text)
        XCTAssertTrue(rows.last?.answerTokens.isEmpty ?? false)
        XCTAssertEqual(rows.last?.displayText, rows.last?.content)
    }

    func testRootMenuNamesItsRecordType() throws {
        let menu = try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: Data(text("question-root-menu").utf8))
        XCTAssertEqual(menu.context, "record_value")
        XCTAssertEqual(menu.record?.recordType, "question")
        XCTAssertEqual(menu.record?.field, "root")
        XCTAssertEqual(menu.candidates.map(\.replacement), ["dev", "gateway", "home"])
        let rows = menu.candidates.map {
            completionRowContent(for: $0, context: menu.context, query: "")
        }
        XCTAssertEqual(rows.map(\.primaryText), ["Dev", "Gateway", "Home"])
        XCTAssertEqual(rows.map(\.secondaryText), [nil, "Dev › Gateway", nil])
        XCTAssertTrue(menu.candidates.allSatisfy { $0.recordType == nil })
    }

    // MARK: - Helpers

    private func text(_ name: String) throws -> String {
        try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/\(name).json"),
            encoding: .utf8)
    }

    private func success(
        _ name: String, replacing fields: [String: Any?] = [:]
    ) throws -> CaptureCommandSuccess {
        var reply = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(text(name).utf8)) as? [String: Any])
        for (key, value) in fields { reply[key] = value }
        return try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: JSONSerialization.data(withJSONObject: reply))
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(CaptureParseResponse.self, from: Data(text(name).utf8))
    }

    private func failure(_ name: String) throws -> CaptureCommandFailure {
        try JSONDecoder().decode(CaptureCommandFailure.self, from: Data(text(name).utf8))
    }
}
