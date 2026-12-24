import Foundation
import XCTest

@testable import CaptureCore

/// Transfers into records, notebooks, and prose notes, and transfers of
/// readings. Every response comes from
/// `Scripts/generate-transfer-preview-fixtures.sh`.
final class CaptureTransferNoteDestinationTests: XCTestCase {
    private static let disk = "How much longer will the disk last?"
    private static let reading = "How long until athena's root disk fails?"

    // MARK: - Card

    func testBobsCopyNamesTheHeadlineButtonStatusAndNotification() throws {
        let copies: [(String, action: String, preview: String)] = [
            ("note-record", "Merge", "Merge 1 task into ❓ \(Self.disk) › Notes"),
            ("note-notebook", "Merge", "Merge 1 task into 📓 Lab"),
            ("note-bullet", "Merge", "Merge 1 task into 📓 Lab › ^cloning"),
            ("note-prose", "Merge", "Merge 1 task into Essay › Drafts"),
            ("note-mixed", "Merge", "Merge 1 task and link 1 reading into 📓 Lab › Ideas"),
            ("link-record", "Link", "Link 1 reading in ❓ \(Self.disk) › Notes"),
            ("link-area-section", "Link", "Link 1 reading in work › Ideas"),
        ]
        for (name, action, preview) in copies {
            let card = try card(name)
            XCTAssertEqual(card.primaryActionTitle, action, name)
            XCTAssertEqual(card.headline, preview, name)
            XCTAssertEqual(card.statusLineText, preview, name)
            XCTAssertEqual(card.notificationTitle, preview, name)
            XCTAssertTrue(card.previewAccessibilitySummary.hasPrefix(preview + ". "), name)
        }

        let committed = "Linked 1 reading in ❓ \(Self.disk) › Notes"
        XCTAssertEqual(try card("link-committed").statusLineText, committed)
        XCTAssertEqual(try card("link-committed").notificationTitle, committed)
    }

    func testDestinationShowsTheNotesOwnEmojiOrItsKind() throws {
        let record = try card("note-record").destination
        XCTAssertEqual(record.emoji, "❓")
        XCTAssertEqual(record.title.text, Self.disk)
        XCTAssertEqual(record.containerLabel, "› Notes")
        XCTAssertEqual(record.locator, "question/disk_life.md:8")

        let notebook = try card("note-notebook").destination
        XCTAssertEqual(notebook.emoji, "📓")
        XCTAssertEqual(notebook.title.text, "Lab")
        XCTAssertNil(notebook.containerLabel)
        XCTAssertEqual(try card("note-bullet").destination.containerLabel, "› ^cloning")

        // A prose note without an emoji keeps its whole title.
        let prose = try card("note-prose").destination
        XCTAssertNil(prose.emoji)
        XCTAssertEqual(prose.title.text, "Essay")
        XCTAssertEqual(prose.noteSymbolName, "doc.richtext")

        // Tasks and areas keep the status glyph.
        for name in ["merge", "section-merge", "link-area-section"] {
            let destination = try card(name).destination
            XCTAssertNil(destination.emoji, name)
            XCTAssertNil(destination.noteSymbolName, name)
        }
    }

    func testLinkedReadingStaysReadyInsteadOfChangingStatus() throws {
        let link = try card("link-record")
        XCTAssertEqual(link.verb, .link)
        XCTAssertEqual(link.verb.preposition, "in")
        let row = try XCTUnwrap(link.sourceRows.first)
        XCTAssertEqual(row.title.text, Self.reading)
        XCTAssertEqual(row.staysText, "stays Ready")
        XCTAssertNil(row.detailText)
        XCTAssertEqual(link.consequences.map(\.text), ["1 note stays with “\(Self.reading)”"])
        XCTAssertTrue(link.notificationBody.hasPrefix("\(Self.reading) · stays Ready\n"))
        XCTAssertFalse(link.previewAccessibilitySummary.contains("Cancelled"))

        let mixed = try card("note-mixed")
        XCTAssertEqual(mixed.verb, .merge)
        XCTAssertEqual(mixed.sourceRows.map(\.staysText), [nil, "stays Ready"])
        XCTAssertEqual(mixed.sourceRows.map(\.targetStatusName), ["Cancelled", "Ready"])
        XCTAssertEqual(mixed.sourceRows.map(\.detailText), ["2 notes copied", nil])
    }

    func testUnchangedLinkSaysSoAndWritesNothing() throws {
        let card = try card("link-unchanged")
        let already = "Already linked in ❓ \(Self.disk) › Notes"
        XCTAssertEqual(card.state, .alreadyMerged)
        XCTAssertEqual(card.headline, already)
        XCTAssertEqual(card.alreadyMergedText, already)
        XCTAssertEqual(card.statusLineText, already)
        XCTAssertEqual(card.previewAccessibilitySummary, "\(already). Nothing to write")
        XCTAssertEqual(card.notificationTitle, already)
        XCTAssertEqual(card.notificationBody, "\(Self.reading)\nNothing to write")
    }

    func testUnchangedSourceInAMixedLineKeepsBobsWords() throws {
        var object = try json("capture-transfer-note-mixed.json")
        var merges = try XCTUnwrap(object["merges"] as? [[String: Any]])
        merges[1]["outcome"] = "unchanged"
        merges[1]["message"] = "Already linked in “📓 Lab › Ideas”"
        object["merges"] = merges
        let card = try XCTUnwrap(CaptureTransferPresentation(capture: decode(object)))
        XCTAssertEqual(card.state, .planned)
        XCTAssertEqual(card.sourceRows[1].detailText, "Already linked in “📓 Lab › Ideas”")
        XCTAssertNil(card.sourceRows[1].staysText)
    }

    func testOlderResponsesKeepTheComposedCopy() throws {
        let merge = try card("note-record-older-bob")
        XCTAssertEqual(merge.headline, "Merge 1 task")
        XCTAssertEqual(merge.primaryActionTitle, "Merge")
        XCTAssertEqual(merge.destination.title.text, "❓ \(Self.disk)")
        XCTAssertEqual(merge.destination.containerLabel, "§ Notes")
        XCTAssertNil(merge.destination.emoji)
        XCTAssertEqual(
            merge.statusLineText,
            "Would merge 1 task into “❓ \(Self.disk)” · disk_life.md § Notes")

        let link = try card("link-record-older-bob")
        XCTAssertEqual(link.verb, .link)
        XCTAssertEqual(link.headline, "Link 1 reading")
        XCTAssertEqual(link.primaryActionTitle, "Link")
        XCTAssertEqual(link.sourceRows.first?.staysText, "stays Ready")
        XCTAssertEqual(
            link.statusLineText,
            "Would link 1 reading in “❓ \(Self.disk)” · disk_life.md § Notes")
    }

    func testMalformedCopyFallsBackInsteadOfRejectingTheCapture() throws {
        var object = try json("capture-transfer-link-record.json")
        object["transfer_copy"] = "Link"
        XCTAssertNil(try decode(object).transferCopy)
        object["transfer_copy"] = ["action": "Link", "preview": 4]
        let card = try XCTUnwrap(CaptureTransferPresentation(capture: decode(object)))
        XCTAssertEqual(card.primaryActionTitle, "Link")
        XCTAssertEqual(card.headline, "Link 1 reading")
    }

    // MARK: - Landing cards

    func testSectionCardsLandBeforeTheirSourceForEveryTargetKind() throws {
        for name in ["note-record", "note-notebook", "note-bullet", "note-prose", "note-mixed"] {
            let insertions = try insertions(name)
            XCTAssertEqual(insertions.map(\.count), [1, 0], name)
        }
        // A reading leaves no source card, so its section card stands alone.
        XCTAssertEqual(try insertions("link-record").map(\.count), [1])
    }

    func testBatchPlacesEachSectionByItsOwnTarget() throws {
        let batch = try success("note-batch")
        let source = try XCTUnwrap(batch.taskBlocks.first)
        let unrelated = CaptureTaskBlock(
            relativeTarget: "other.md", route: "other", line: 1, roles: ["moved"])
        let insertions = CaptureLandingBlockOrdering.sectionInsertions(
            sections: batch.sectionBlocks,
            taskBlocks: [unrelated, source],
            merges: batch.captures.flatMap(\.merges)
        )
        XCTAssertEqual(
            insertions.map { $0.map(\.relativeTarget) },
            [["question/disk_life.md"], ["lab.md"], []])
    }

    func testBatchIntoOneNotebookKeepsEachCardWithItsOwnSource() throws {
        let unrelated = CaptureTaskBlock(
            relativeTarget: "other.md", route: "other", line: 1, roles: ["moved"])
        for (name, headings) in [
            ("note-batch-one-notebook", ["📓 Lab", "Ideas"]),
            // Bob reports the first bullet's line from before the second merge.
            ("note-batch-bullets", ["Later note", "Cloning"]),
        ] {
            let batch = try success(name)
            XCTAssertEqual(batch.taskBlocks.map(\.blockID), ["pgdump", "noodle"], name)
            let insertions = CaptureLandingBlockOrdering.sectionInsertions(
                sections: batch.sectionBlocks,
                taskBlocks: [unrelated] + batch.taskBlocks,
                merges: batch.captures.flatMap(\.merges)
            )
            XCTAssertEqual(
                insertions.map { $0.map(\.heading) }, [[], [headings[0]], [headings[1]], []], name)
        }
    }

    func testCaptionMarksOnlyRealSections() throws {
        func caption(_ name: String) throws -> CaptureSectionBlockPresentation {
            let block = try XCTUnwrap(success(name).sectionBlocks.first)
            return CaptureSectionBlockPresentation(block: block, dryRun: true)
        }
        XCTAssertEqual(try caption("note-prose").captionText, "§ Drafts · essay.md · line 8")
        XCTAssertEqual(try caption("section-merge").captionText.first, "§")
        XCTAssertEqual(try caption("note-notebook").captionText, "📓 Lab · lab.md · line 7")
        XCTAssertEqual(try caption("note-bullet").captionText, "Cloning · lab.md · line 9")
        XCTAssertTrue(
            try caption("note-bullet").accessibilitySummary.hasPrefix("Cloning, lab.md line 9"))
    }

    // MARK: - Pending and refused

    func testPendingRecordHighlightsTheRecordForm() throws {
        let failure = try failure("pending-record")
        let pending = try XCTUnwrap(
            CaptureTransferPendingPresentation(pending: XCTUnwrap(failure.transferPending)))
        let active = pending.forms.filter(\.active)
        XCTAssertEqual(active.map(\.form), ["@album/record"])
        XCTAssertEqual(active.first?.segments.map(\.part), [.route, .record])
        XCTAssertEqual(active.first?.segments.map(\.range), [0..<6, 6..<13])
    }

    func testRefusedNotesReadCantMergeWhateverModeTheDraftParsedAs() throws {
        // The parse mode Bob reported for each of these drafts.
        let modes = [
            "refusal-album": "incomplete", "refusal-reference": "incomplete",
            "refusal-prose": "incomplete", "refusal-missing-record": "task_merge",
            "refusal-untyped": "task_move",
        ]
        for (name, mode) in modes {
            let failure = try failure(name)
            let card = try XCTUnwrap(
                CaptureTransferRefusalPresentation(failure: failure, parseMode: mode), name)
            XCTAssertEqual(card.verb.title, "Can't merge", name)
            XCTAssertEqual(
                card.message.text, TaskDisplayText(parsing: failure.error).text, name)
        }
    }

    // MARK: - Completion

    func testOnlyRecordsAndSectionsNarrowTheMenuWhileTyping() throws {
        let narrows = [
            "note-any": false, "note-route": false, "note-album": false,
            "note-record-partial": true, "note-record": true, "note-near-section": true,
            "note-new-section": true, "note-bullet": false,
        ]
        for (name, expected) in narrows {
            let parse = try parse(name)
            let end = parse.input.utf8.count
            XCTAssertTrue(parse.transferDestinationContains(cursorUTF8: end), name)
            XCTAssertEqual(parse.transferDestinationNarrowsMenu(cursorUTF8: end), expected, name)
            // The source before the arrow is never a destination.
            XCTAssertFalse(parse.transferDestinationContains(cursorUTF8: 4), name)
            XCTAssertFalse(parse.transferDestinationNarrowsMenu(cursorUTF8: 4), name)
        }
        XCTAssertEqual(try parse("note-album").needs, ["record"])
    }

    func testBatchItemsCarryTheirOwnDestination() throws {
        let item = CaptureParseItem(
            index: 2, range: CaptureRange(start: 10, end: 37), lineStart: 3, lineEnd: 3, body: "",
            mode: "task_merge",
            transfer: CaptureParseTransfer(
                destination: .init(start: 24, end: 37, kind: "section")))
        let parse = CaptureParseResponse(
            ok: true, schemaVersion: 1, input: "", body: "", mode: "task", items: [item])
        XCTAssertTrue(parse.transferDestinationNarrowsMenu(cursorUTF8: 37))
        XCTAssertFalse(parse.transferDestinationNarrowsMenu(cursorUTF8: 30))
    }

    func testMenuClosesOnceTheTypedTextSaysWhatARowWould() throws {
        let partial = try completion("note-record-partial")
        XCTAssertFalse(partial.finishesTransferDestination(typed: "@question/dis"))
        let record = try completion("note-record")
        XCTAssertTrue(record.finishesTransferDestination(typed: "@question/disk_life"))

        let sections = try completion("note-record-sections")
        XCTAssertFalse(sections.finishesTransferDestination(typed: ""))
        XCTAssertFalse(sections.finishesTransferDestination(typed: "evid"))
        XCTAssertTrue(sections.finishesTransferDestination(typed: "evidence"))
        XCTAssertTrue(sections.finishesTransferDestination(typed: "\"Evidence\""))
        // A create row only repeats what was typed.
        let created = try completion("note-new-section")
        XCTAssertTrue(created.finishesTransferDestination(typed: "new-place"))
        // The route menu always leaves a choice.
        XCTAssertFalse(
            try completion("note-any").finishesTransferDestination(typed: "question/"))
    }

    func testRowsShowBobsConsequenceAndSpeakItWithoutTheGlyph() throws {
        let routes = try completion("note-any")
        let outcomes = Dictionary(
            uniqueKeysWithValues: routes.candidates.map {
                ($0.replacement, completionRowContent(for: $0, context: "route", query: ""))
            })
        XCTAssertEqual(outcomes["work"]?.outcomeText, "↪ move")
        XCTAssertEqual(outcomes["lab"]?.outcomeText, "⤵ becomes a note")
        XCTAssertEqual(outcomes["question/"]?.outcomeText, "pick a record ›")
        for (row, spoken) in [("lab", "becomes a note"), ("question/", "pick a record")] {
            let label = try XCTUnwrap(outcomes[row]?.accessibilityLabel)
            XCTAssertTrue(label.hasSuffix(", \(spoken)"), label)
        }

        let record = try XCTUnwrap(completion("note-album").candidates.first)
        let row = completionRowContent(for: record, context: "record_target", query: "")
        XCTAssertEqual(row.outcomeText, "⤵ becomes a note")
        XCTAssertEqual(row.accessibilityHint, "Finishes the destination with this record.")
        XCTAssertNil(record.recordContinuation)
        XCTAssertEqual(record.cursorAfter, 33)

        let plain = CaptureCompletionCandidate(replacement: "work", route: "work", kind: "area")
        XCTAssertNil(completionRowContent(for: plain, context: "route", query: "").outcomeText)
    }

    // MARK: - Fixtures

    private func card(_ name: String) throws -> CaptureTransferPresentation {
        try XCTUnwrap(CaptureTransferPresentation(capture: success(name)), name)
    }

    private func insertions(_ name: String) throws -> [[CaptureSectionBlock]] {
        let capture = try success(name)
        return CaptureLandingBlockOrdering.sectionInsertions(
            sections: capture.sectionBlocks,
            taskBlocks: capture.taskBlocks,
            merges: capture.merges
        )
    }

    private func success(_ name: String) throws -> CaptureCommandSuccess {
        try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: data("capture-transfer-\(name).json"))
    }

    private func failure(_ name: String) throws -> CaptureCommandFailure {
        try JSONDecoder().decode(
            CaptureCommandFailure.self, from: data("capture-transfer-\(name).json"))
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(
            CaptureParseResponse.self, from: data("capture-parse-transfer-\(name).json"))
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: data("capture-complete-transfer-\(name).json"))
    }

    private func json(_ file: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data(file)) as? [String: Any])
    }

    private func decode(_ object: [String: Any]) throws -> CaptureCommandSuccess {
        try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func data(_ file: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/\(file)"))
    }
}
