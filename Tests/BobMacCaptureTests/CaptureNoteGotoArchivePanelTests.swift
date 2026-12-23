import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// Command-X Archive scope on Go To Notes: toggle, races, scope switches,
/// accept, old bob, and the no-capture contract.
@MainActor
final class CaptureNoteGotoArchivePanelTests: XCTestCase {
    func testCommandXShowsAndHidesArchivedNotesWithExactArgv() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openNotes()
        await fixture.filter("a")

        model.toggleGotoArchivedNotes()
        await showsArchive(fixture)
        XCTAssertEqual(model.picker?.filterText, "a")
        XCTAssertNotNil(model.pickerPresentation?.row(id: "done/a_done.md"))
        XCTAssertEqual(model.statusText, "Showing archived notes, 6 notes")
        XCTAssertFalse(
            model.pickerPresentation?.orderedRowIDs.contains { $0.hasPrefix("recent:") } ?? true
        )

        model.toggleGotoArchivedNotes()
        await showsLiving(fixture)
        XCTAssertEqual(model.statusText, "Showing notes, 5 notes")
        XCTAssertEqual(model.picker?.filterText, "a")
        XCTAssertNil(model.pickerPresentation?.row(id: "done/a_done.md"))
        XCTAssertNotNil(model.pickerPresentation?.row(id: "Areas/cash.md"))
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.archivedNotes), 1)
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    func testSecondToggleWinsOverAnEarlierSlowArchiveSnapshot() async throws {
        let fixture = try GotoPanelFixture(environment: [
            "FAKE_BOB_GOTO_NOTES_DELAY_SECONDS": "0.4"
        ])
        let model = fixture.model
        await fixture.openNotes()

        model.toggleGotoArchivedNotes()
        await waitForGoto { fixture.count(of: GotoPanelFixture.archivedNotes) == 1 }
        model.toggleGotoArchivedNotes()
        await waitForGoto { model.statusText == "Showing notes, 5 notes" }
        await waitForLateGotoReply()

        XCTAssertFalse(model.picker?.includesArchivedNotes ?? true)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.noteRowCount)
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    func testLateLivingResponseCannotReplaceArchive() async throws {
        let fixture = try GotoPanelFixture(environment: [
            "FAKE_BOB_GOTO_NOTES_DELAY_SECONDS": "0.4"
        ])
        let model = fixture.model
        await fixture.openNotes()
        model.toggleGotoArchivedNotes()
        await showsArchive(fixture)
        model.noteGotoSnapshotStore.invalidate()
        let living = fixture.count(of: GotoPanelFixture.livingNotes)

        model.toggleGotoArchivedNotes()
        await waitForGoto { fixture.count(of: GotoPanelFixture.livingNotes) > living }
        model.toggleGotoArchivedNotes()
        await waitForGoto {
            model.picker?.includesArchivedNotes == true
                && model.statusText == "Showing archived notes, 6 notes"
        }
        await waitForLateGotoReply()

        XCTAssertTrue(model.picker?.includesArchivedNotes ?? false)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.archivedNoteRowCount)
    }

    func testArchiveResponseLeavesTheWarmLivingStoreUntouched() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openNotes()
        let identity = try XCTUnwrap(model.processClient?.identityToken)
        let livingPaths = model.noteGotoSnapshotStore.rows(bobIdentity: identity)?
            .candidates.map(\.notePath)
        XCTAssertEqual(
            livingPaths,
            [
                "2026/20261114.md", "mac_inbox.md", "Areas/cash.md", "Other/money.md",
                "Views/Monthly.base",
            ]
        )

        model.toggleGotoArchivedNotes()
        await showsArchive(fixture)
        let warm = model.noteGotoSnapshotStore.rows(bobIdentity: identity)
        XCTAssertEqual(warm?.candidates.map(\.notePath), livingPaths)
        XCTAssertEqual(warm?.noteGoto.archived, false)
    }

    func testArchiveSettingSurvivesScopeSwitchesAndEndsWithTheCard() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openNotes()
        model.toggleGotoArchivedNotes()
        await showsArchive(fixture)

        await fixture.switchScope(to: .tasks)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        await fixture.switchScope(to: .notes)
        XCTAssertTrue(model.picker?.includesArchivedNotes ?? false)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.archivedNoteRowCount)
        XCTAssertEqual(model.statusText, "Go To Notes, 6 notes")
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.archivedNotes), 1)

        model.escapePicker()
        await fixture.openNotes()
        XCTAssertFalse(model.picker?.includesArchivedNotes ?? true)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.noteRowCount)
    }

    func testAcceptingArchiveRowOpensDonePathAndRecordsNoRecentEvent() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = NoteGotoOpenLogStore(
            fileURL: directory.appendingPathComponent("note-goto-open-log.json")
        )
        let fixture = try GotoPanelFixture(store: store)
        let model = fixture.model
        await fixture.openNotes()
        model.toggleGotoArchivedNotes()
        await showsArchive(fixture)

        let recorder = GotoOpenRecorder(on: model)
        model.acceptPickerRow(id: "done/a_done.md", submitAfterInsert: true)

        XCTAssertEqual(recorder.opened.count, 1)
        let url = try XCTUnwrap(recorder.opened.first)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(
            items.first { $0.name == "path1" }?.value,
            "/tmp/bob-note-goto-fixture-vault/vault/done/a_done.md"
        )
        XCTAssertNil(items.first { $0.name == "line1" })
        XCTAssertTrue(store.load().isEmpty)
        XCTAssertTrue(fixture.writes.isEmpty)
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    func testUnsupportedArchivedNotesKeepsPickerOpenWithUpdateHint() async throws {
        let fixture = try GotoPanelFixture(environment: [
            "FAKE_BOB_ARCHIVED_NOTES_UNSUPPORTED": "1"
        ])
        let model = fixture.model
        await fixture.openNotes()

        model.toggleGotoArchivedNotes()
        await waitForGoto {
            model.picker?.warnings.contains("Update bob to show archived notes") == true
        }

        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.picker?.includesArchivedNotes ?? true)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.noteRowCount)
        XCTAssertEqual(model.statusText, "Update bob to show archived notes")
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    private func showsArchive(
        _ fixture: GotoPanelFixture, file: StaticString = #filePath, line: UInt = #line
    ) async {
        await shows(
            fixture, archived: true, count: GotoPanelFixture.archivedNoteRowCount, file: file,
            line: line)
    }

    private func showsLiving(
        _ fixture: GotoPanelFixture, file: StaticString = #filePath, line: UInt = #line
    ) async {
        await shows(
            fixture, archived: false, count: GotoPanelFixture.noteRowCount, file: file, line: line)
    }

    private func shows(
        _ fixture: GotoPanelFixture,
        archived: Bool,
        count: Int,
        file: StaticString,
        line: UInt
    ) async {
        let model = fixture.model
        await waitForGoto(file: file, line: line) {
            model.picker?.includesArchivedNotes == archived
                && model.picker?.candidates.count == count
        }
        await model.waitForPickerPresentationForTests(file: file, line: line)
    }
}
