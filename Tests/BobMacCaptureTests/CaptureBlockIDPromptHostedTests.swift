import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// The New ID card opens every time `^`, `:`, or `;` asks for it, through real
/// key routing. `fake-bob` answers for the cursor it is given, with real Bob
/// output recorded by `Scripts/generate-block-id-prompt-fixtures.sh`. `|` is the
/// caret.
@MainActor
final class CaptureBlockIDPromptHostedTests: XCTestCase {
    private static let suggestion = "suggestion:answer-gate"

    nonisolated(unsafe) private var records: [URL] = []

    override func tearDownWithError() throws {
        for url in records { try? FileManager.default.removeItem(at: url) }
        records = []
    }

    // MARK: - Beside a complete relation, and at the end

    func testSemicolonBeforeARelationOpensTheCard() async throws {
        let hosted = try await settled("Answer the gate! @file| ~tasks:target")
        defer { hosted.close() }
        hosted.type(";")
        await waitForCard(hosted, selecting: Self.suggestion)

        XCTAssertEqual(hosted.text, "Answer the gate! @file: ~tasks:target")
        XCTAssertNil(hosted.model.completionResponse)
        XCTAssertEqual(hosted.model.statusText, CapturePickerNeed.pomodoroID.statusText)
        XCTAssertEqual(completionCursors(hosted), ["23"], hosted.record)
    }

    func testCaretOpensTheCardAndReturnInsertsTheID() async throws {
        for tail in ["", " ~tasks:target"] {
            let hosted = try await settled("Answer the gate! @file|" + tail)
            defer { hosted.close() }
            hosted.type("^")
            await waitForCard(hosted, selecting: Self.suggestion)

            XCTAssertNil(hosted.model.completionResponse, tail)
            XCTAssertEqual(hosted.model.statusText, CapturePickerNeed.blockID.statusText, tail)
            XCTAssertEqual(completionCursors(hosted), ["23"], hosted.record)

            XCTAssertNil(hosted.route("\r", keyCode: 36), tail)
            XCTAssertEqual(
                hosted.model.plainDraft, "Answer the gate! @file^answer-gate" + tail)
            XCTAssertFalse(hosted.model.pickerVisible, tail)
        }
    }

    func testCaretOpensTheCardAgainAfterEscapeAndBackspace() async throws {
        let hosted = try await settled("Answer the gate! @file|")
        defer { hosted.close() }
        let model = hosted.model
        hosted.type("^")
        await waitForCard(hosted, selecting: Self.suggestion)

        XCTAssertNil(hosted.route("\u{1b}", keyCode: 53))
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.pickerChipVisible)

        if hosted.route("\u{7f}", keyCode: 51) != nil {
            hosted.textView.deleteBackward(nil)
            hosted.sync()
        }
        XCTAssertEqual(hosted.shown, "Answer the gate! @file|")
        await waitUntil { model.analysisBaselineForTesting == "Answer the gate! @file" }
        XCTAssertFalse(model.pickerChipVisible)

        hosted.type("^")
        await waitForCard(hosted, selecting: Self.suggestion)
        XCTAssertEqual(completionCursors(hosted), ["23", "23"], hosted.record)
    }

    func testCaretOnAProjectNoteBulletOpensTheTaskIDCard() async throws {
        let hosted = try await settled("Do it @file^trip@\n- hi |")
        defer { hosted.close() }
        hosted.type("^")
        await waitForCard(hosted, selecting: "suggestion:hi")

        guard case .blockID(let context)? = hosted.model.picker?.source else {
            return XCTFail("expected the block ID card")
        }
        XCTAssertEqual(context.scope, .projectTask)
        XCTAssertEqual(completionCursors(hosted), ["24"], hosted.record)
    }

    // MARK: - Requirements and notes under a task

    func testNestedCaretNamesAndEditsOnlyTheRowBeingTyped() async throws {
        let cases = [
            ("Ship import\n- Why |", "Why", "why"),
            (
                "Ship import @file\n- [ ] Accept an empty file |",
                "Accept an empty file", "accept-empty"
            ),
            ("Ship import @file^ship\n- [ ] Empty file ^empty\n  - Why |", "Why", "why"),
            (
                "@file\n- Ship import ^ship\n  - [ ] Accept an empty file |"
                    + "\n  - Why ^why\n- Write docs ^docs",
                "Accept an empty file", "accept-empty"
            ),
            ("More context @file+sort-papers\n- Why |", "Why", "why"),
            (
                "Take a trip @file^trip@\n- Book train ^train\n  - [ ] Check tickets |",
                "Check tickets", "check-tickets"
            ),
        ]
        for (marked, body, id) in cases {
            let hosted = try await settled(marked)
            defer { hosted.close() }
            hosted.type("^")
            let suggestion = "suggestion:\(id)"
            await waitForCard(hosted, selecting: suggestion)

            let model = hosted.model
            let card = try XCTUnwrap(model.pickerPresentation, marked)
            let status = try XCTUnwrap(card.blockIDStatus, marked)
            XCTAssertEqual(model.picker?.source.scopeCaption, "Block ID", marked)
            XCTAssertEqual(status.body, body, marked)
            XCTAssertNil(status.ownerCaption, marked)
            XCTAssertNil(status.ownerOutcome, marked)
            let row = try XCTUnwrap(card.row(id: suggestion), marked)
            XCTAssertEqual(row.detail.statusText, "“\(body)”", marked)

            XCTAssertNil(hosted.route("\r", keyCode: 36), marked)
            XCTAssertEqual(
                model.plainDraft, marked.replacingOccurrences(of: "|", with: "^\(id)"), marked)
            XCTAssertEqual(model.statusText, "Inserted ^\(id)", marked)
            XCTAssertFalse(model.pickerVisible, marked)
        }
    }

    func testNestedColonStillNamesAndEditsTheOwner() async throws {
        let hosted = try await settled("@file\n- Ship import\n  - Why |")
        defer { hosted.close() }
        hosted.type(":")
        await waitForCard(hosted, selecting: "suggestion:ship-import")

        let model = hosted.model
        XCTAssertEqual(
            model.pickerPresentation?.blockIDStatus?.ownerCaption, "ID for ‘Ship import’")
        XCTAssertNil(hosted.route("\r", keyCode: 36))
        XCTAssertEqual(model.plainDraft, "@file\n- Ship import :ship-import\n  - Why")
        XCTAssertEqual(model.statusText, "Inserted :ship-import on ‘Ship import’")
    }

    // MARK: - Beside a token that is still being picked

    func testCaretOpensTheCardBesideAnUnfinishedRelation() async throws {
        let hosted = try await settled("Answer the gate! @file| ~ta")
        defer { hosted.close() }
        hosted.type("^")
        await waitForCard(hosted, selecting: Self.suggestion)
        XCTAssertEqual(completionCursors(hosted), ["23"], hosted.record)
    }

    func testAWarmParentPoolDoesNotAnswerForALaterBlockID() async throws {
        let hosted = try await settled("First +ta\n\nAnswer the gate! @file|")
        defer { hosted.close() }
        let pool: CaptureCompletionResponse = try fixture("parent-task-complete-full")
        XCTAssertEqual(pool.picker?.parentTaskContext?.isVault, true)
        seed(pool, for: .parentTask, on: hosted.model)

        hosted.type("^")
        await waitForCard(hosted, selecting: Self.suggestion)
        XCTAssertEqual(completionCursors(hosted), ["34"], hosted.record)
    }

    func testAWarmPomodoroNameListDoesNotAnswerForALaterBlockID() async throws {
        let hosted = try await settled("@tasks:target#\n\nAnswer the gate! @file|")
        defer { hosted.close() }
        seed(
            CaptureCompletionResponse(
                ok: true, cursor: 14, replacement: CaptureRange(start: 14, end: 14),
                context: "pomodoro_name",
                candidates: [CaptureCompletionCandidate(replacement: "bugs", name: "BUGS")]),
            for: .pomodoroName, on: hosted.model)

        hosted.type("^")
        await waitForCard(hosted, selecting: Self.suggestion)
        XCTAssertNil(hosted.model.completionResponse)
        XCTAssertEqual(completionCursors(hosted), ["39"], hosted.record)
    }

    // MARK: - In front of an inline recipe

    private static let recipe = " %o:agent %sase: Sort it. #research"

    func testColonBeforeARecipeOpensTheCardAndReturnKeepsTheRecipe() async throws {
        let hosted = try await settled("Answer the gate! @file|" + Self.recipe)
        defer { hosted.close() }
        hosted.type(":")
        await waitForCard(hosted, selecting: Self.suggestion)

        XCTAssertNil(hosted.model.completionResponse)
        XCTAssertEqual(hosted.model.statusText, CapturePickerNeed.pomodoroID.statusText)
        XCTAssertEqual(completionCursors(hosted), ["23"], hosted.record)

        XCTAssertNil(hosted.route("\r", keyCode: 36))
        XCTAssertEqual(
            hosted.model.plainDraft, "Answer the gate! @file:answer-gate" + Self.recipe)
        XCTAssertFalse(hosted.model.pickerVisible)
    }

    func testTildeBeforeARecipeListsTasksAndAPickKeepsTheRecipe() async throws {
        let hosted = try await settled("Answer the gate! @file |" + Self.recipe)
        defer { hosted.close() }
        let model = hosted.model
        let target = "tasks.md|8:6e440da9"
        hosted.type("~")
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        await waitUntil { model.pickerPresentation?.row(id: target) != nil }
        guard case .linksTo? = model.picker?.source else {
            return XCTFail("expected the Links To picker")
        }

        model.acceptPickerRow(id: target, submitAfterInsert: false)
        XCTAssertEqual(
            model.plainDraft, "Answer the gate! @file ~tasks:target" + Self.recipe)
        XCTAssertFalse(model.pickerVisible)
    }

    // MARK: - The status line's need

    func testTheMarkerBeingTypedWinsOverTheRelationshipHint() throws {
        for (name, need) in [
            ("block-id-prompt-parse-caret-related", CapturePickerNeed.blockID),
            ("block-id-prompt-parse-colon-related", .pomodoroID),
            ("task-dependency-parse-target", .dependencyTarget),
        ] {
            let parse: CaptureParseResponse = try fixture(name)
            XCTAssertTrue(parse.needs.contains("dependency_target"), name)
            XCTAssertEqual(CapturePanelModel.pickerNeed(in: parse), need, name)
        }
    }

    // MARK: - Helpers

    /// A hosted editor whose first analysis has landed, so the next key is the
    /// only edit since.
    private func settled(_ marked: String) async throws -> HostedCaptureEditor {
        let record = FileManager.default.temporaryDirectory
            .appendingPathComponent("block-id-prompt-\(UUID().uuidString)")
        records.append(record)
        let hosted = try HostedCaptureEditor(marked, recordURL: record, environment: [:])
        hosted.sync()
        await waitUntil { hosted.model.analysisBaselineForTesting == hosted.text }
        return hosted
    }

    private func waitForCard(
        _ hosted: HostedCaptureEditor, selecting row: String,
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        let model = hosted.model
        await waitUntil(file: file, line: line) { model.pickerVisible }
        await model.waitForPickerPresentationForTests(file: file, line: line)
        await waitUntil(file: file, line: line) { model.picker?.selectedRowID == row }
        guard case .blockID(let context)? = model.picker?.source else {
            return XCTFail("expected the block ID card", file: file, line: line)
        }
        XCTAssertTrue(context.isNewIDMode, file: file, line: line)
    }

    /// The cursors asked about the draft on screen. Probes for other drafts run
    /// in the background, so they do not count.
    private func completionCursors(_ hosted: HostedCaptureEditor) -> [String] {
        hosted.record.components(separatedBy: "argv=").compactMap { call in
            guard call.hasPrefix("capture-complete "),
                call.contains(" -- \(hosted.text)\nHOME="),
                let cursor = call.range(of: "--cursor ")
            else { return nil }
            return String(call[cursor.upperBound...].prefix { $0 != " " })
        }
    }

    private func seed(
        _ response: CaptureCompletionResponse, for kind: CaptureCompletionSnapshotKind,
        on model: CapturePanelModel
    ) {
        guard let client = model.processClient else { return XCTFail("expected a client") }
        let localDay = CaptureTaskTypeMenuPresentation.todayISODate()
        XCTAssertTrue(
            model.completionSnapshotStore.store(
                response, for: kind, bobIdentity: client.identityToken,
                vaultIdentity: client.vaultDirectoryIdentity, localDay: localDay))
        model.completionSnapshotStore.finishRefresh(
            bobIdentity: client.identityToken, vaultIdentity: client.vaultDirectoryIdentity,
            localDay: localDay)
    }

    private func fixture<Response: Decodable>(_ name: String) throws -> Response {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(Response.self, from: Data(contentsOf: url))
    }

    private func waitUntil(
        timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
