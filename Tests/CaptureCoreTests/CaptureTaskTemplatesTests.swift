import Foundation
import XCTest

@testable import CaptureCore

/// Fixtures come from a real bob: Scripts/generate-task-template-fixtures.sh.
final class CaptureTaskTemplatesTests: XCTestCase {
    func testRecordedListDecodesKeysTasksAndProblems() throws {
        let list = try decode(CaptureTaskTemplatesResponse.self, "list.json")

        XCTAssertTrue(list.ok)
        XCTAssertEqual(list.schemaVersion, 1)
        XCTAssertEqual(
            list.templates.map(\.id), ["day-summary", "week-review", "walk", "rent"])
        XCTAssertEqual(list.templates.map(\.key), ["d", "w", nil, "p"])
        XCTAssertEqual(
            list.templates[1].tasks,
            [
                CaptureTaskTemplateTask(title: "Summarize 2026-12-27", isAdded: false),
                CaptureTaskTemplateTask(title: "Draft the 2026-W52 review", isAdded: true),
            ])
        XCTAssertEqual(
            list.templates[2].tasks,
            [CaptureTaskTemplateTask(title: "Take a walk", isAdded: true)],
            "a task without a block ID is new every time")
        XCTAssertEqual(list.templates[3].problems.count, 1)
    }

    func testRecordedShowDecodesDraftAndTheTaskToOpen() throws {
        let ready = try XCTUnwrap(shown("show-ready.json"))
        XCTAssertEqual(
            ready.draft,
            """
            Summarize 2026-12-27 ^day-2026-12-27

            Draft the 2026-W52 review ^week-2026-W52 ~^day-2026-12-27|"starts after"

            @@gtd_daily
            """)
        XCTAssertNil(ready.open)

        let partial = try XCTUnwrap(shown("show-partial.json"))
        XCTAssertTrue(
            partial.draft.hasPrefix("Draft the 2026-W52 review ^week-2026-W52 ~gtd_daily:day-"))

        let added = try XCTUnwrap(shown("show-added.json"))
        XCTAssertEqual(added.template.name, "Week review")
        XCTAssertEqual(added.draft, "")
        XCTAssertEqual(
            added.open,
            CaptureTaskTemplatePlace(path: "gtd_daily.md", blockID: "week-2026-W52"))
    }

    func testRowSaysWhatUsingTheTemplateDoes() throws {
        let list = try decode(CaptureTaskTemplatesResponse.self, "list.json")
        let rows = list.templates.map(CaptureTaskTemplatePresentation.init(template:))

        XCTAssertEqual(rows.map(\.stateText), ["✓", "＋ 1 of 2", "＋ 1", "⊘"])
        XCTAssertEqual(rows.map(\.tone), [.exists, .adds, .adds, .refused])
        XCTAssertEqual(
            rows[1].lines, ["✓ Summarize 2026-12-27", "＋ Draft the 2026-W52 review"])
        XCTAssertEqual(rows[3].lines, list.templates[3].problems)
        XCTAssertEqual(
            rows[1].accessibilityLabel,
            "Template Week review, adds 1 of 2 tasks, "
                + "Summarize 2026-12-27, Draft the 2026-W52 review")
        XCTAssertEqual(rows[1].accessibilityHint, "Press W or Return to fill in its draft.")
        XCTAssertEqual(rows[2].accessibilityHint, "Press Return to fill in its draft.")
        XCTAssertEqual(rows[0].accessibilityHint, "Press D or Return to find its last task.")
    }

    func testRowFoldsTasksBeyondFourLines() {
        func lines(_ count: Int) -> [String] {
            let tasks = (1...count).map {
                CaptureTaskTemplateTask(title: "Task \($0)", isAdded: true)
            }
            return CaptureTaskTemplatePresentation(
                template: CaptureTaskTemplate(id: "many", name: "Many", tasks: tasks)
            ).lines
        }

        XCTAssertEqual(lines(4), ["＋ Task 1", "＋ Task 2", "＋ Task 3", "＋ Task 4"])
        XCTAssertEqual(lines(6), ["＋ Task 1", "＋ Task 2", "＋ Task 3", "3 more tasks"])
    }

    func testNamedTemplatesClaimTheirLettersAndRecentOnesShareTheRest() {
        let keys = CaptureTemplateShelfKeys.keys(named: ["b", nil, "w"], recentCount: 36)

        XCTAssertEqual(keys.prefix(3), ["B", nil, "W"])
        XCTAssertEqual(
            keys.dropFirst(3).prefix(14).map { $0 ?? "none" },
            ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "A", "C", "-", "E"])
        XCTAssertEqual(keys.suffix(3), ["Z", nil, nil], "two letters are taken")
        XCTAssertEqual(keys.count, 39)

        XCTAssertEqual(CaptureTemplateShelfKeys.index(for: "b", in: keys), 0)
        XCTAssertEqual(CaptureTemplateShelfKeys.index(for: "W", in: keys), 2)
        XCTAssertEqual(CaptureTemplateShelfKeys.index(for: "1", in: keys), 3)
        XCTAssertNil(CaptureTemplateShelfKeys.index(for: "d", in: keys))
        XCTAssertNil(CaptureTemplateShelfKeys.index(for: "", in: keys))
        XCTAssertNil(CaptureTemplateShelfKeys.index(for: "12", in: keys))
    }

    func testRecentTemplatesKeepTodaysKeysWithoutNamedOnes() {
        XCTAssertEqual(
            CaptureTemplateShelfKeys.keys(named: [], recentCount: 36),
            (0..<36).map(CapturePickerHelpers.accelerator(for:)))
    }

    func testClientAsksForTheListAndForOneTemplate() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: recordURL) }
        let client = try client([
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_TASK_TEMPLATES_LIST_FIXTURE": "list.json",
        ])

        let list = try await client.taskTemplates()
        let show = try await client.showTaskTemplate(id: "week-review")

        XCTAssertEqual(list.templates.count, 4)
        XCTAssertEqual(show.shown?.template.id, "week-review")
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(record.contains("argv=templates list --format json"))
        XCTAssertTrue(record.contains("argv=templates show --format json -- week-review"))
    }

    func testRefusalsKeepBobsWordsAndAnOlderBobIsUnsupported() async throws {
        let refusing = try client([
            "FAKE_BOB_TASK_TEMPLATES_LIST_FIXTURE": "list-config-invalid.json",
            "FAKE_BOB_TASK_TEMPLATES_SHOW_FIXTURE": "show-refused.json",
        ])
        let list = try await refusing.taskTemplates()
        XCTAssertFalse(list.ok)
        XCTAssertEqual(list.error, "task_templates in /scratch/broken.yml must be a list")
        let show = try await refusing.showTaskTemplate(id: "rent")
        XCTAssertNil(show.shown)
        XCTAssertTrue(show.error?.hasPrefix("Rent can't be added: line 1:") == true)

        let older = try client(["FAKE_BOB_TASK_TEMPLATES_UNSUPPORTED": "1"])
        do {
            _ = try await older.taskTemplates()
            XCTFail("Expected an unsupported command error")
        } catch BobClientError.unsupportedCommand(let command) {
            XCTAssertEqual(command, "templates")
        }
    }

    private func shown(_ name: String) throws -> CaptureShownTaskTemplate? {
        try decode(CaptureTaskTemplateShowResponse.self, name).shown
    }

    private func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        let url = fixtures.appendingPathComponent("task-templates/\(name)")
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    private func client(_ environment: [String: String]) throws -> BobProcessClient {
        BobProcessClient(
            executablePath: fixtures.appendingPathComponent("fake-bob").path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { $1 }
        )
    }

    private var fixtures: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
    }
}
