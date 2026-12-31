import AppKit
import SwiftUI
import XCTest

@testable import BobMacCapture
@testable import CaptureCore

/// Shift-extended range selections must survive analysis repaints.
/// Before the fix, every selection-triggered analysis repainted the editor,
/// and SwiftUI TextEditor collapsed a live range to its lower bound, so
/// Shift+Left never grew the selection past one character.
@MainActor
final class CaptureRangeSelectionHostedTests: XCTestCase {
    func testShiftLeftExtendsRangeWithoutCollapse() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("range-selection-\(UUID().uuidString).log")
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_PARSE_FIXTURE": "capture-parse-unconfigured-theme-start.json",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        defer { panel.orderOut(nil) }

        controller.show()
        guard let editor = waitForEditor(in: panel) else {
            XCTFail("capture editor did not appear before timeout")
            return
        }

        let draft = "=#fo"
        editor.insertText(draft, replacementRange: NSRange(location: 0, length: 0))
        await waitUntil {
            model.plainDraft == draft
                && (model.latestParse?.spans.contains(where: { span in
                    span.kind == "pomodoro_name"
                        && span.themes.contains(where: { $0.configured == false })
                }) == true)
        }
        XCTAssertEqual(model.plainDraft, draft)

        let end = (draft as NSString).length
        editor.setSelectedRange(NSRange(location: end, length: 0))
        try? await Task.sleep(nanoseconds: 200_000_000)

        for step in 1...3 {
            // A parse still being read answers for the next selection too, since the
            // text is the same. Only an idle model asks Bob again.
            await waitUntil { model.analysisSettledForTesting }
            let parsesBefore = parseCount(in: recordURL)
            editor.moveLeftAndModifySelection(nil)
            await waitUntil { self.parseCount(in: recordURL) > parsesBefore }
            try? await Task.sleep(nanoseconds: 400_000_000)
            XCTAssertEqual(
                editor.selectedRange(),
                NSRange(location: end - step, length: step)
            )
        }

        editor.moveRight(nil)
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: end, length: 0))
    }

    private func parseCount(in recordURL: URL) -> Int {
        (try? String(contentsOf: recordURL, encoding: .utf8))?
            .components(separatedBy: "\n")
            .filter { $0.hasPrefix("argv=capture-parse") }
            .count ?? 0
    }

    private func waitUntil(
        timeout: TimeInterval = 10,
        file: StaticString = #filePath,
        line: UInt = #line,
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

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return packageRoot
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func waitForEditor(in panel: NSPanel, timeout: TimeInterval = 5) -> NSTextView? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            if let editor = findEditor(in: panel.contentView) {
                return editor
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        return findEditor(in: panel.contentView)
    }

    private func findEditor(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let textView = view as? NSTextView, textView.isEditable {
            return textView
        }
        for subview in view.subviews {
            if let found = findEditor(in: subview) {
                return found
            }
        }
        return nil
    }
}
