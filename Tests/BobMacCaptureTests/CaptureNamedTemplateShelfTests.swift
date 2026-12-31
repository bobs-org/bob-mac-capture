import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Named templates on the Control-T shelf. Bob's answers are recorded by
/// Scripts/generate-task-template-fixtures.sh.
@MainActor
final class CaptureNamedTemplateShelfTests: XCTestCase {
    private static let dayDraft = "Summarize 2026-12-27 ^day-2026-12-27\n\n@@gtd_daily"

    /// Where fake-bob records its calls.
    private let record = FileManager.default.temporaryDirectory
        .appendingPathComponent("named-template-\(UUID().uuidString)")

    override func tearDown() {
        try? FileManager.default.removeItem(at: record)
        super.tearDown()
    }

    func testShelfListsNamedTemplatesFirstWithTheirOwnLetters() async throws {
        let model = try await loadedModel()

        model.toggleTemplateShelf()

        XCTAssertEqual(
            model.templateShelfEntries.map(\.id),
            [
                "named:day-summary", "named:week-review", "named:walk", "named:rent",
                "3e96cbec7865", "a132f04b26f3", "1a5b06a8bf68",
            ])
        XCTAssertEqual(model.templateShelfKeys, ["D", "W", nil, "P", "1", "2", "3"])
        XCTAssertEqual(model.templateShelfCount, 7)
        XCTAssertEqual(model.selectedTemplateEntry?.id, "named:day-summary")
    }

    func testLetterFillsInTheDraftAsTextAndReturnCapturesIt() async throws {
        let model = try await loadedModel(show: "show-day-ready.json")
        model.toggleTemplateShelf()

        model.useTemplate(at: 0)
        await waitUntil { model.plainDraft == Self.dayDraft }

        XCTAssertFalse(model.isTemplateShelfPresented)
        XCTAssertNil(model.templateOrigin, "a named template is never checked out")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), Self.dayDraft.utf8.count)

        model.submit(openAfterCapture: false)
        await waitUntil { model.plainDraft.isEmpty && !model.isSubmitting }

        let calls = try String(contentsOf: record, encoding: .utf8)
        XCTAssertTrue(calls.contains("argv=templates show --format json -- day-summary"))
        XCTAssertEqual(captures(in: calls), 1)
        XCTAssertFalse(calls.contains("--template-origin"))
        // Probes for other drafts refresh the menu lists after a capture.
        let menus = calls.split(separator: "\n").filter {
            $0.hasPrefix("argv=capture-complete ")
                && $0.hasSuffix("-- Summarize 2026-12-27 ^day-2026-12-27")
        }
        XCTAssertEqual(menus, [], "a menu of notes would take the Return that captures")
    }

    func testReturnBeforeBobAnswersStillCapturesOnce() async throws {
        let model = try await loadedModel(show: "show-day-ready.json")
        model.toggleTemplateShelf()

        model.useTemplate(at: 0)
        model.useSelectedTemplate()
        model.useSelectedTemplate()
        XCTAssertEqual(model.plainDraft, "")

        await waitUntil { model.lastSuccess != nil && !model.isSubmitting }
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(captures(in: try String(contentsOf: record, encoding: .utf8)), 1)
    }

    func testTheSameKeysOpenTheLastTaskWhenEveryTaskExists() async throws {
        let model = try await loadedModel(show: "show-added.json")
        var opened: [URL] = []
        var dismissals = 0
        model.taskGotoOpener = { url, reply in
            opened.append(url)
            reply(true)
        }
        model.panelDismisser = { dismissals += 1 }
        model.toggleTemplateShelf()

        model.useTemplate(at: 1)
        await waitUntil { model.taskTemplatePick?.notice != nil }

        XCTAssertEqual(model.statusText, "Week review · already added · ⏎ opens it")
        XCTAssertEqual(model.plainDraft, "", "no text goes in")
        XCTAssertTrue(model.isTemplateShelfPresented)
        XCTAssertEqual(
            model.selectedTemplateEntry.map(\.id), "named:week-review", "the row is selected")
        guard case .named(let row) = model.selectedTemplateEntry else {
            return XCTFail("expected a named template")
        }
        XCTAssertFalse(row.tasks.contains(where: \.isAdded), "the row takes over the answer")
        XCTAssertTrue(opened.isEmpty)

        model.useSelectedTemplate()

        XCTAssertEqual(
            opened,
            [
                try XCTUnwrap(
                    ObsidianOpenURL.taskGotoURL(
                        path: "/vault/gtd_daily.md", line: 1, ref: nil,
                        blockID: "week-2026-W52"))
            ])
        XCTAssertEqual(dismissals, 1)
        XCTAssertFalse(model.isTemplateShelfPresented)
    }

    /// Opening the shelf reads the list again. Bob's answer about one template can
    /// overtake that read, and the older list must not take the answer back.
    func testAListReadBeforeTheAnswerDoesNotReplaceIt() async throws {
        let named = try await loadedModel().savedTemplateShelf.named
        let row = try XCTUnwrap(named.templates.first { $0.id == "week-review" })
        XCTAssertTrue(row.tasks.contains(where: \.isAdded))
        let answer = CaptureTaskTemplate(
            id: row.id, name: row.name, key: row.key,
            tasks: row.tasks.map { CaptureTaskTemplateTask(title: $0.title, isAdded: false) })

        // Nothing here waits, so the answer is in before the list can be.
        named.refresh()
        named.replaceCacheForTests(templates: [row])
        named.update(answer)
        await waitUntil { named.templates.count == 4 }
        XCTAssertEqual(named.templates.first { $0.id == row.id }, answer)

        named.refresh()
        await waitUntil { named.templates.first { $0.id == row.id } == row }
    }

    func testReturnBeforeTheAlreadyAddedAnswerOpensTheTask() async throws {
        let model = try await loadedModel(show: "show-added.json")
        var opened = 0
        model.taskGotoOpener = { _, reply in
            opened += 1
            reply(true)
        }
        model.toggleTemplateShelf()

        model.useTemplate(at: 1)
        model.useSelectedTemplate()

        await waitUntil { opened == 1 }
        XCTAssertFalse(model.isTemplateShelfPresented)
    }

    func testMovingOnOrClosingDropsTheAnswer() async throws {
        let model = try await loadedModel(show: "show-day-ready.json")
        model.toggleTemplateShelf()

        model.useTemplate(at: 0)
        model.selectNextTemplateEntry()
        XCTAssertNil(model.taskTemplatePick)

        model.useTemplate(at: 0)
        model.escapeTemplateShelf()
        XCTAssertNil(model.taskTemplatePick)

        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertFalse(model.isTemplateShelfPresented)
    }

    func testRefusalKeepsTheShelfAndSaysWhy() async throws {
        let model = try await loadedModel(show: "show-refused.json")
        model.toggleTemplateShelf()

        model.useTemplate(at: 3)
        await waitUntil { model.statusText.hasPrefix("Rent can't be added: line 1:") }

        XCTAssertTrue(model.isTemplateShelfPresented)
        XCTAssertNil(model.taskTemplatePick)
        XCTAssertEqual(model.plainDraft, "")
    }

    func testTypedTextIsNeverMovedToTheTemplatesNote() async throws {
        let model = try await loadedModel(show: "show-day-ready.json")
        model.plainDraft = "Buy milk"
        model.setParsedTemplateForTests(nil, draft: model.plainDraft)
        model.toggleTemplateShelf()

        model.useTemplate(at: 0)

        XCTAssertEqual(
            model.statusText, "Capture or discard this draft before using Day summary")
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertNil(model.taskTemplatePick)
        let calls = try String(contentsOf: record, encoding: .utf8)
        XCTAssertFalse(calls.contains("argv=templates show"))
    }

    func testDeleteLeavesNamedTemplatesAlone() async throws {
        let model = try await loadedModel()
        model.toggleTemplateShelf()

        model.armOrConfirmTemplateDelete()
        model.armOrConfirmTemplateDelete()

        XCTAssertNil(model.armedDeleteTemplateID)
        XCTAssertEqual(model.templateShelfCount, 7)
        XCTAssertEqual(
            model.statusText, "Named templates are in Bob's config · remove it there")
    }

    func testDeletingARecentTemplateSelectsItsNeighbour() async throws {
        let model = try await loadedModel()
        model.toggleTemplateShelf()
        for _ in 0..<5 {
            model.selectNextTemplateEntry()
        }
        XCTAssertEqual(model.selectedTemplateEntry?.id, "a132f04b26f3")

        model.armOrConfirmTemplateDelete()
        model.armOrConfirmTemplateDelete()

        XCTAssertEqual(model.statusText, "Template deleted")
        XCTAssertEqual(model.selectedTemplateEntry?.id, "1a5b06a8bf68")
    }

    func testAnOlderBobShowsOnlyRecentTemplatesAndSaysToUpdate() async throws {
        let model = CapturePanelModel(savedTemplateShelf: SavedTemplateShelf())
        model.processClient = try client(["FAKE_BOB_TASK_TEMPLATES_UNSUPPORTED": "1"])
        let shelf = model.savedTemplateShelf
        await waitUntil { shelf.count == 3 && shelf.named.notice != nil }

        model.toggleTemplateShelf()

        XCTAssertEqual(model.templateShelfKeys, ["1", "2", "3"])
        XCTAssertEqual(model.statusText, "Update bob to use named templates")
    }

    func testNamedTemplatesOpenTheShelfWithoutRecentOnes() async throws {
        let model = CapturePanelModel(savedTemplateShelf: SavedTemplateShelf())
        model.processClient = try client([
            "FAKE_BOB_TEMPLATES_LIST_FIXTURE": "capture-templates-list-empty.json",
            "FAKE_BOB_TASK_TEMPLATES_LIST_FIXTURE": "list.json",
        ])
        await waitUntil { model.savedTemplateShelf.named.templates.count == 4 }

        model.toggleTemplateShelf()

        XCTAssertTrue(model.isTemplateShelfPresented)
        XCTAssertEqual(model.templateShelfKeys, ["D", "W", nil, "P"])
    }

    func testAShowNeverReadsNamedTemplatesAndOpeningTheShelfDoes() async throws {
        let model = try await loadedModel()
        let listCalls = { [record] in
            let calls = (try? String(contentsOf: record, encoding: .utf8)) ?? ""
            return calls.components(separatedBy: "argv=templates list").count - 1
        }
        XCTAssertEqual(listCalls(), 1)

        model.savedTemplateShelf.refresh(reason: .show)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(listCalls(), 1)

        model.savedTemplateShelf.refresh(reason: .submit)
        await waitUntil { listCalls() == 2 }
        try await Task.sleep(for: .milliseconds(100))

        model.toggleTemplateShelf()
        await waitUntil { listCalls() == 3 }
    }

    func testAFailedRefreshKeepsTheLastGoodList() async throws {
        let model = try await loadedModel()
        let named = model.savedTemplateShelf.named

        named.processClient = try client([
            "FAKE_BOB_TASK_TEMPLATES_LIST_FIXTURE": "list-config-invalid.json"
        ])
        named.refresh()
        await waitUntil { named.notice != nil }

        XCTAssertEqual(named.notice, "task_templates in /scratch/broken.yml must be a list")
        XCTAssertEqual(named.templates.count, 4)
    }

    func testDraftGoesInAsOneEditThatUndoTakesBack() async throws {
        let model = try await loadedModel(show: "show-day-ready.json")
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 80),
            styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let textView = NSTextView()
        textView.allowsUndo = true
        window.contentView?.addSubview(textView)
        window.makeFirstResponder(textView)
        model.applyTemplateInsert = { edit in
            CapturePanelController.insertSavedTemplateInEditableTextView(
                edit, firstResponder: textView, model: model)
        }
        model.toggleTemplateShelf()

        model.useTemplate(at: 0)
        await waitUntil { textView.string == Self.dayDraft }

        XCTAssertEqual(model.plainDraft, Self.dayDraft)
        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, "")
    }

    func testRenderShelfWithBothGroups() async throws {
        let model = try await loadedModel()
        model.toggleTemplateShelf()
        model.selectNextTemplateEntry()
        let size = CGSize(width: 520, height: 500)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            try RenderFixtureWriter.writeHosted(
                SavedTemplateShelfPicker(model: model), name: "capture-template-shelf-named",
                size: size, appearance: appearance)
        }
    }

    /// A model whose shelf holds four named templates and three recent ones.
    private func loadedModel(
        show: String = "show-ready.json"
    ) async throws -> CapturePanelModel {
        let model = CapturePanelModel(
            debounceNanoseconds: 0, savedTemplateShelf: SavedTemplateShelf())
        model.agendaStore = CaptureAgendaStore(vaultRootPath: "/vault")
        model.processClient = try client([
            "FAKE_BOB_RECORD_PATH": record.path,
            "FAKE_BOB_TASK_TEMPLATES_LIST_FIXTURE": "list.json",
            "FAKE_BOB_TASK_TEMPLATES_SHOW_FIXTURE": show,
        ])
        let shelf = model.savedTemplateShelf
        await waitUntil { shelf.count == 3 && shelf.named.templates.count == 4 }
        return model
    }

    private func client(_ environment: [String: String]) throws -> BobProcessClient {
        let fakeBob = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
        return BobProcessClient(
            executablePath: fakeBob.path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { $1 }
        )
    }

    /// Captures that wrote, not previews.
    private func captures(in record: String) -> Int {
        record.split(separator: "\n")
            .filter { $0.hasPrefix("argv=capture --") && !$0.contains("--dry-run") }
            .count
    }

    private func waitUntil(
        timeout: Duration = .seconds(5),
        line: UInt = #line,
        predicate: () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        while !predicate(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(predicate(), "Condition not met before timeout", line: line)
    }
}
