import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureNoteGotoRecentPanelTests: XCTestCase {
    func testSuccessfulAcceptAppendsOneOpenEvent() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try GotoPanelFixture(store: store)
        let model = fixture.model
        await fixture.openNotes()
        XCTAssertTrue(store.load().isEmpty, "loading notes must not write Recent")

        let recorder = GotoOpenRecorder(on: model)
        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: true)

        XCTAssertEqual(recorder.opened.count, 1)
        let events = store.load()
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.notePath, "Areas/cash.md")
        XCTAssertEqual(
            events.first?.vault,
            NoteGotoOpenLogStore.vaultHash(for: "/tmp/bob-note-goto-fixture-vault/vault")
        )
    }

    func testFailedDispatchAndTaskOpensRecordNothing() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try GotoPanelFixture(store: store)
        let model = fixture.model

        await fixture.openNotes()
        _ = GotoOpenRecorder(on: model, result: false)
        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: false)
        XCTAssertTrue(store.load().isEmpty)

        await fixture.switchScope(to: .tasks)
        let recorder = GotoOpenRecorder(on: model)
        model.acceptPickerRow(id: "sase.md|6:41d049f2", submitAfterInsert: false)
        XCTAssertEqual(recorder.opened.count, 1)
        XCTAssertTrue(store.load().isEmpty)
    }

    func testDoubleAcceptDispatchesOnceAndRecordsOnce() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try GotoPanelFixture(store: store)
        let model = fixture.model
        await fixture.openNotes()

        let recorder = GotoOpenRecorder(on: model, result: nil)
        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: false)
        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: true)
        XCTAssertEqual(recorder.opened.count, 1)
        recorder.reply(true)
        XCTAssertEqual(store.load().count, 1)
    }

    func testRecentShowsOnNextOpenAndAfterAWarmSwitch() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try GotoPanelFixture(store: store)
        let model = fixture.model
        await fixture.openNotes()
        _ = GotoOpenRecorder(on: model)
        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: true)

        await fixture.openNotes()
        let titles = model.pickerPresentation?.sections.map(\.title) ?? []
        XCTAssertTrue(titles.contains("Recent"), titles.joined(separator: ","))
        XCTAssertTrue(showsRecentCash(model))

        await fixture.switchScope(to: .tasks)
        await fixture.switchScope(to: .notes)
        XCTAssertTrue(showsRecentCash(model))
        await waitForLateGotoReply()
        XCTAssertTrue(showsRecentCash(model))
    }

    func testAcceptingRecentRowOpensSameURLAndClearEmptiesRecent() async throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try GotoPanelFixture(store: store)
        let model = fixture.model
        await fixture.openNotes()
        let first = GotoOpenRecorder(on: model)
        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: true)
        XCTAssertEqual(first.dismissals, 1)

        await fixture.openNotes()
        let bobURL = try XCTUnwrap(
            model.pickerPresentation?.row(id: "Areas/cash.md")?.noteGotoDestination?.openURL())
        let recorder = GotoOpenRecorder(on: model)
        model.acceptPickerRow(id: "recent:Areas/cash.md", submitAfterInsert: true)
        XCTAssertEqual(recorder.opened, [bobURL])
        XCTAssertEqual(recorder.dismissals, 1)

        model.clearNoteGotoHistory()
        await fixture.openNotes()
        XCTAssertFalse(
            model.pickerPresentation?.sections.map(\.title).contains("Recent") ?? true
        )
    }

    private func showsRecentCash(_ model: CapturePanelModel) -> Bool {
        model.pickerPresentation?.orderedRowIDs.contains("recent:Areas/cash.md") ?? false
    }

    private func makeStore() throws -> (NoteGotoOpenLogStore, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = NoteGotoOpenLogStore(fileURL: directory.appendingPathComponent("log.json"))
        return (store, directory)
    }
}
