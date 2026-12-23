import CaptureCore
import XCTest

/// Bob's `question_close` and `question_filed` reports and the answer row. The
/// JSON fixtures are real Bob replies from `Scripts/generate-question-fixtures.sh`.
final class CaptureQuestionCloseTests: XCTestCase {
    func testPreviewAndRefusalCarryTheSameEdit() throws {
        let report = try XCTUnwrap(success("question-missing").questionClose)
        XCTAssertEqual(
            report.questions, [CaptureUnfiledQuestion(title: "Which port?", note: "dev.md")])
        XCTAssertEqual(report.form?.missing, [.answer, .topic])
        XCTAssertNil(report.formError)
        let edit = try XCTUnwrap(report.draftEdit)
        XCTAssertEqual(edit.applied(to: "!dev:port"), "!dev:port\n- answer:: \n- topic:: gateway")
        XCTAssertEqual(edit.cursorAfter, "!dev:port\n- answer:: ".utf8.count)
        XCTAssertFalse(report.opensTopicMenu)

        let refusal = try failure("question-required")
        XCTAssertEqual(refusal.code, CaptureQuestionCloseReport.requiredCode)
        XCTAssertEqual(refusal.questionClose, report)

        let banner = CaptureQuestionClosePresentation(report: report)
        XCTAssertEqual(banner.title, "This question needs an answer and a topic")
        XCTAssertEqual(banner.detail, "Return adds it to the draft")
        XCTAssertEqual(banner.primaryActionTitle, "Fill In")
        XCTAssertEqual(banner.nextStep, "Write the answer, then press Return")
    }

    func testBlankFieldOnlyMovesTheCaret() throws {
        let draft = "!dev:port\n- answer:: \n- topic:: gateway"
        let report = try XCTUnwrap(success("question-blank").questionClose)
        let edit = try XCTUnwrap(report.draftEdit)
        XCTAssertEqual(edit.applied(to: draft), draft)
        XCTAssertEqual(edit.cursorAfter, "!dev:port\n- answer:: ".utf8.count)
        let banner = CaptureQuestionClosePresentation(report: report)
        XCTAssertEqual(banner.title, "This question needs an answer")
        XCTAssertEqual(banner.detail, "Return moves to the empty field")
    }

    func testAnAnsweredQuestionNeedsOnlyItsTopic() throws {
        let report = try XCTUnwrap(success("question-topic-missing").questionClose)
        XCTAssertEqual(report.form?.missing, [.topic])
        XCTAssertEqual(report.form?.answer?.text, "Run `bob pair`.")
        XCTAssertEqual(report.draftEdit?.applied(to: "!dev:pair"), "!dev:pair\n- topic:: gateway")
        XCTAssertEqual(
            CaptureQuestionClosePresentation(report: report).nextStep,
            "Check the topic, then press Return")

        let noDefault = CaptureQuestionCloseReport(
            form: CaptureQuestionForm(
                missing: [.topic], topics: [.init(key: "house", label: "House")]))
        XCTAssertTrue(noDefault.opensTopicMenu)
        XCTAssertEqual(
            CaptureQuestionClosePresentation(report: noDefault).nextStep,
            "Choose a topic, then press Return")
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
            banner([.answer, .topicDescription, .title]).title,
            "This question needs an answer, a sentence about its new topic, and another title")
        XCTAssertEqual(
            banner([.title], takenBy: "question/which_port.md").detail,
            "question/which_port.md has its filename · Return adds it to the draft")
        let refused = banner(
            [], error: CaptureQuestionFormError(message: "no topics yet"), edit: false)
        XCTAssertEqual(refused.title, "This question needs its answer filed first")
        XCTAssertEqual(refused.detail, "Which port? — no topics yet")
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
        XCTAssertEqual(record.properties.map(\.label), ["Topic", "Area", "Answer"])
        XCTAssertEqual(
            record.properties.map(\.resolvedDisplay), ["📎 Gateway", "Dev", "Port 8080."])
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
                        topic: .init(key: "pets", label: "Pets", isNew: true),
                        record: .init(title: "A?", path: path))))
        }
        XCTAssertEqual(record("updated")?.heading, "Updated question record")
        XCTAssertEqual(record("unchanged")?.heading, "Question record, already filed")
        XCTAssertEqual(record("filed")?.properties.map(\.display), ["Pets · new topic"])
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

    func testTopicMenuNamesItsRecordType() throws {
        let menu = try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: Data(text("question-topic-menu").utf8))
        XCTAssertEqual(menu.context, "record_value")
        XCTAssertEqual(menu.record?.recordType, "question")
        XCTAssertEqual(menu.record?.field, "topic")
        XCTAssertEqual(menu.candidates.map(\.replacement), ["gateway", "house"])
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

    private func failure(_ name: String) throws -> CaptureCommandFailure {
        try JSONDecoder().decode(CaptureCommandFailure.self, from: Data(text(name).utf8))
    }
}
