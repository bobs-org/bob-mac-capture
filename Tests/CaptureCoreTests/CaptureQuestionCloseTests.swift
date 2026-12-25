import CaptureCore
import XCTest

/// Bob's `question_close` and `question_filed` reports and the answer row. The
/// JSON fixtures are real Bob replies from `Scripts/generate-question-fixtures.sh`.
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
        XCTAssertEqual(older.kind, "task_complete")
        for value: Any in [NSNull(), "broken", [Any]()] {
            let reply = try success(
                "question-ready", replacing: ["question_close": value, "question_filed": value])
            XCTAssertNil(reply.questionClose, "\(value)")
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
