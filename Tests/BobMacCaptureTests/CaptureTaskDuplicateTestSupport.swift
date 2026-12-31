import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// The Duplicate fixture vault's rows, by the IDs its picker gives them.
enum DuplicateRow {
    static let parser = "work.md|7:a407d9dd"
    static let plants = "work.md|12:75631799"
    static let passport = "work.md|13:57fbc43d"
    static let closedFence = "work.md|14:d565ecb1"
}

/// The Duplicate card over `fake-bob`, whose copies come from a real Bob.
extension GotoPanelFixture {
    static func duplicate(
        stash: CanceledDraftStash? = nil, environment extra: [String: String] = [:]
    ) throws -> GotoPanelFixture {
        var environment = ["FAKE_BOB_DUPLICATE_FIXTURES": "1"]
        environment.merge(extra) { _, replacement in replacement }
        return try GotoPanelFixture(stash: stash, environment: environment)
    }

    /// Every `capture-draft` command line, oldest first.
    var copies: [String] { requests.filter { $0.hasPrefix("argv=capture-draft ") } }

    /// What each `capture-related` request left out, oldest first.
    var relatedExclusions: [[String]] {
        requests.filter { $0.hasPrefix("argv=capture-related ") }.map(Self.exclusions)
    }

    /// What the last `capture-related` request for this one-line draft left out.
    func relatedExclusions(for draft: String) -> [String]? {
        requests.last { $0.hasPrefix("argv=capture-related ") && $0.hasSuffix(" -- \(draft)") }
            .map(Self.exclusions)
    }

    private static func exclusions(in request: String) -> [String] {
        let options = request.components(separatedBy: " -- ")[0]
        return options.components(separatedBy: " --exclude ").dropFirst().map { $0 }
    }

    func openDuplicate(over draft: String = "Buy milk", selection: NSRange? = nil) async {
        model.plainDraft = draft
        model.openOrSwitchGoto(anchorSelection: selection, duplicates: true)
        await waitForDuplicateRows()
    }

    func waitForDuplicateRows(
        closed: Bool = false, file: StaticString = #filePath, line: UInt = #line
    ) async {
        let model = model
        await waitForGoto(file: file, line: line) {
            // The card says Closed as soon as it is asked, before the rows change.
            model.pickerSourceIsTaskDuplicate && model.picker?.includesClosedTasks == closed
                && model.picker?.candidates.isEmpty == false
                && model.picker?.candidates.allSatisfy { ($0.closed != nil) == closed } == true
        }
        await model.waitForPickerPresentationForTests(file: file, line: line)
    }

    /// Picks a row and presses Return on it.
    func copy(_ row: String) {
        model.selectPickerRow(id: row)
        model.acceptSelectedPickerRow(submitAfterInsert: false)
    }

    func waitForRefusal(
        _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) async {
        let model = model
        await waitForGoto(file: file, line: line) { model.picker?.duplicateRefusal != nil }
        XCTAssertEqual(model.picker?.duplicateRefusal, message, file: file, line: line)
        XCTAssertNil(model.picker?.busyRowID, file: file, line: line)
        XCTAssertFalse(model.taskDuplicateInFlight, file: file, line: line)
    }

    // MARK: Holding Bob's reply

    private var holdPath: String { recordURL.path + ".hold-duplicate" }

    func holdCopies() {
        XCTAssertTrue(FileManager.default.createFile(atPath: holdPath, contents: Data()))
    }

    func releaseCopies() { try? FileManager.default.removeItem(atPath: holdPath) }
}
