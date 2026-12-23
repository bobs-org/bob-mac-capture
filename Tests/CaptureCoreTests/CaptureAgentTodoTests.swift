import CaptureCore
import XCTest

/// Bob's `agent_todo` report. The JSON fixtures are real Bob replies from
/// `Scripts/generate-agent-todo-fixtures.sh`.
final class CaptureAgentTodoTests: XCTestCase {
    func testPreviewAndBothRefusalsCarryTheReport() throws {
        let preview = try XCTUnwrap(success("agent-todo-preview").agentTodo)
        XCTAssertTrue(preview.isUsable)
        XCTAssertEqual(preview.title, "Arm #agent with 2 TODOs?")
        XCTAssertEqual(preview.subtitle, "work.md · Ship it")
        XCTAssertEqual(preview.consequence, "Arming keeps the TODOs in the task.")
        XCTAssertEqual(preview.total, 2)
        XCTAssertEqual(preview.armedCount, 1)
        XCTAssertEqual(
            preview.tasks.first?.excerpts, ["TODO: pick a host", "TODO(bryan): name it"])

        let required = try failure("agent-todo-required")
        XCTAssertEqual(required.code, CaptureAgentTodoReport.requiredCode)
        XCTAssertEqual(required.agentTodo, preview)
        let mismatch = try failure("agent-todo-mismatch")
        XCTAssertEqual(mismatch.code, CaptureAgentTodoReport.mismatchCode)
        XCTAssertEqual(mismatch.agentTodo, preview)
    }

    func testBatchReportSitsOnTheBatchAndNamesItsTask() throws {
        let batch = try success("agent-todo-batch-preview")
        XCTAssertEqual(batch.normalizedCaptures.count, 2)
        let report = try XCTUnwrap(batch.agentTodo)
        XCTAssertEqual(report.armedCount, 2)

        let row = try XCTUnwrap(CaptureAgentTodoPresentation(report: report).rows.first)
        XCTAssertEqual(row.title, "Ship it")
        XCTAssertEqual(row.locator, "work.md:7")
    }

    func testEmailRefusalComesFirstAndCarriesOnlyItsOwnReport() throws {
        let first = try failure("agent-todo-mail-first")
        XCTAssertEqual(first.code, "mail_close_confirmation_required")
        XCTAssertNotNil(first.mailClose)
        XCTAssertNil(first.agentTodo)
        XCTAssertNotNil(try failure("agent-todo-after-mail").agentTodo)
        XCTAssertNil(try success("agent-todo-both-written").agentTodo)
    }

    func testAbsentOrMalformedReportNeverFailsTheReply() throws {
        for value in ["", #","agent_todo":null"#, #","agent_todo":"broken""#] {
            XCTAssertNil(try decodedFailure(value).agentTodo, value)
        }
        // No digest means nothing to confirm; no task or title, nothing to read.
        for value in [
            #"{}"#,
            #"{"title":"Arm?","tasks":[{"path":"a.md"}]}"#,
            #"{"digest":"abc","tasks":[{"path":"a.md"}]}"#,
            #"{"digest":"abc","title":"Arm?","tasks":[]}"#,
            #"{"digest":"abc","title":"Arm?","tasks":"broken"}"#,
        ] {
            let report = try XCTUnwrap(
                decodedFailure(#","agent_todo":\#(value)"#).agentTodo, value)
            XCTAssertFalse(report.isUsable, value)
        }
    }

    func testOneTaskShowsMoreTodosThanSeveralDo() {
        let excerpts = (1...12).map { "TODO: point \($0)" }
        let task = CaptureAgentTodoTask(
            path: "work.md", line: 7, title: "Ship it", count: 12, excerpts: excerpts)

        let sole = CaptureAgentTodoPresentation(
            report: CaptureAgentTodoReport(armedCount: 1, tasks: [task]))
        XCTAssertNil(sole.rows.first?.title, "the subtitle already names one armed task")
        XCTAssertNil(sole.rows.first?.locator)
        XCTAssertEqual(sole.rows.first?.excerpts, Array(excerpts.prefix(10)))
        XCTAssertEqual(sole.rows.first?.more, "+2 more")
        XCTAssertNil(sole.moreTasks)

        let several = CaptureAgentTodoPresentation(
            report: CaptureAgentTodoReport(
                armedCount: 7, tasks: Array(repeating: task, count: 7)))
        XCTAssertEqual(several.rows.count, 5)
        XCTAssertEqual(several.rows.first?.excerpts.count, 3)
        XCTAssertEqual(several.rows.first?.more, "+9 more")
        XCTAssertEqual(several.moreTasks, "+2 more tasks")
        XCTAssertEqual(
            several.rows.first?.accessibilityLabel,
            "Ship it. work.md:7. TODO: point 1. TODO: point 2. TODO: point 3. +9 more")
    }

    /// The label pairs of bob-cli's `docs/task-todos.md` wording table.
    func testButtonLabelsFollowTheGestureInBobsTitle() {
        for (title, keep, confirm) in [
            ("Arm #agent with 1 TODO?", "Keep untagged", "Arm anyway"),
            ("Arm #agent on 3 tasks with 5 TODOs?", "Keep untagged", "Arm anyway"),
            ("Carry into an #agent task with 2 TODOs?", "Don't carry", "Carry anyway"),
            ("Carry into 3 #agent tasks with 5 TODOs?", "Don't carry", "Carry anyway"),
            ("Something newer?", "Keep the draft", "Capture anyway"),
        ] {
            let content = CaptureAgentTodoPresentation(report: CaptureAgentTodoReport(title: title))
            XCTAssertEqual(content.keepLabel, keep, title)
            XCTAssertEqual(content.confirmLabel, confirm, title)
        }
    }

    func testDigestsGoOutOnlyWhenGiven() async throws {
        let record = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        let client = BobProcessClient(
            executablePath: fixtureURL("fake-bob").path,
            environment: [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": record.path,
                "FAKE_BOB_CAPTURE_WRITE_STDOUT": try text("agent-todo-both-written"),
            ]
        )
        _ = try await client.capture("draft")
        _ = try await client.capture("draft", agentTodoDigest: "")
        XCTAssertFalse(
            try String(contentsOf: record, encoding: .utf8).contains("--agent-todos"))
        _ = try await client.capture(
            "draft", mailCloseDigest: "c08dbd556627", agentTodoDigest: "1bc6b905d78b")
        let calls = try String(contentsOf: record, encoding: .utf8)
        XCTAssertTrue(
            calls.contains("--mail-close c08dbd556627 --agent-todos 1bc6b905d78b -- draft"), calls)
    }

    // MARK: - Helpers

    private func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
    }

    private func text(_ name: String) throws -> String {
        try String(contentsOf: fixtureURL("\(name).json"), encoding: .utf8)
    }

    private func success(_ name: String) throws -> CaptureCommandSuccess {
        try JSONDecoder().decode(CaptureCommandSuccess.self, from: Data(text(name).utf8))
    }

    private func failure(_ name: String) throws -> CaptureCommandFailure {
        try JSONDecoder().decode(CaptureCommandFailure.self, from: Data(text(name).utf8))
    }

    private func decodedFailure(_ extra: String) throws -> CaptureCommandFailure {
        let json =
            #"{"ok":false,"error":"asks","code":"agent_todo_confirmation_required"\#(extra)}"#
        return try JSONDecoder().decode(CaptureCommandFailure.self, from: Data(json.utf8))
    }
}
