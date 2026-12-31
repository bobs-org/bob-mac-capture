import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// The Duplicate card's review images: open and closed tasks, a refusal, a
/// running copy, Go To with its new hint, and the footer line after a copy.
@MainActor
final class CaptureTaskDuplicateDesignTests: XCTestCase {
    private enum State: String, CaseIterable {
        case goto = "go-to"
        case open
        case closed
        case refusal
        case copying
    }

    func testRenderTheCard() throws {
        let open = try candidates("task-duplicate-tasks")
        let closed = try candidates("task-duplicate-closed")
        for state in State.allCases {
            for (size, width) in [("wide", 760), ("minimum", 620)] as [(String, CGFloat)] {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    let model = CapturePanelModel()
                    model.installTaskGotoPickerForPreviews(
                        candidates: state == .closed ? closed : open, draft: "Buy milk",
                        duplicates: state != .goto, includesClosedTasks: state == .closed)
                    model.selectPickerRow(
                        id: state == .closed ? DuplicateRow.closedFence : DuplicateRow.plants)
                    if state == .refusal {
                        model.installDuplicateRefusalForPreviews(
                            "Finish the `@@` home on line 1 first.")
                    }
                    if state == .copying { model.picker?.busyRowID = DuplicateRow.plants }
                    try RenderFixtureWriter.writeHosted(
                        CapturePickerCard(model: model).frame(width: width),
                        name: "capture-task-duplicate-\(state.rawValue)-\(size)",
                        size: CGSize(width: width, height: 420), appearance: appearance)
                }
            }
        }
    }

    func testRenderTheFooterAfterACopy() throws {
        for (size, width) in [("wide", 760), ("minimum", 620)] as [(String, CGFloat)] {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let model = CapturePanelModel()
                model.plainDraft = "Fix the parser\n- [ ] Handle CRLF"
                model.installDuplicateNoticeForPreviews("Left out 1 subtask · Left out 2 links")
                XCTAssertEqual(
                    model.duplicateStatus, "Left out 1 subtask · Left out 2 links")
                try RenderFixtureWriter.writeHosted(
                    CapturePanelView(model: model).frame(width: width),
                    name: "capture-task-duplicate-footer-\(size)",
                    size: CGSize(width: width, height: 240), appearance: appearance)
            }
        }
    }

    private func candidates(_ name: String) throws -> [CaptureCompletionCandidate] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: Data(contentsOf: url)
        ).candidates
    }
}
