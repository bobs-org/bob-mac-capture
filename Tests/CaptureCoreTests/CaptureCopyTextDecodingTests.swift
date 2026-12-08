import XCTest

@testable import CaptureCore

final class CaptureCopyTextDecodingTests: XCTestCase {
    func testDecodesCopyTextAndToleratesOlderBobWithoutTheField() throws {
        let current = """
            {"ok":true,"dry_run":false,"routed":false,"route_label":"day.md",
             "relative_target":"day.md","target":"/tmp/day.md","text":"Task",
             "task_line":"- [ ] #task Task","kind":"task","created":"2026-12-08",
             "placement":"inserted","copy_text":{"supported":true,"template":"{name}",
             "texts":[{"item":1,"text":"First task","relative_path":"day.md",
             "block_id":"first"}]}}
            """
        let older = """
            {"ok":true,"dry_run":false,"routed":false,"route_label":"day.md",
             "relative_target":"day.md","target":"/tmp/day.md","text":"Task",
             "task_line":"- [ ] #task Task","kind":"task","created":"2026-12-08",
             "placement":"inserted"}
            """

        let decoded = try JSONDecoder().decode(CaptureCommandSuccess.self, from: Data(current.utf8))
        XCTAssertEqual(decoded.copyText?.supported, true)
        XCTAssertEqual(decoded.copyText?.template, "{name}")
        XCTAssertEqual(decoded.copyText?.texts.first?.item, 1)
        XCTAssertEqual(decoded.copyText?.texts.first?.text, "First task")
        XCTAssertEqual(decoded.copyText?.texts.first?.relativePath, "day.md")
        XCTAssertEqual(decoded.copyText?.texts.first?.blockID, "first")

        let legacy = try JSONDecoder().decode(CaptureCommandSuccess.self, from: Data(older.utf8))
        XCTAssertNil(legacy.copyText)
    }

    func testCopyNoticeNamesSingleMultipleAndEmptyResults() {
        XCTAssertEqual(
            CaptureCopyTextNotice(texts: ["the ^one task in the day file"]).statusText,
            "Copied the ^one task in the day file"
        )
        let multiple = CaptureCopyTextNotice(texts: ["first", "second"])
        XCTAssertEqual(multiple.statusText, "Copied 2 task texts")
        XCTAssertEqual(multiple.notificationBody, "first\nsecond")
        XCTAssertEqual(
            CaptureCopyTextNotice(texts: []).statusText,
            "Captured, but nothing was copied"
        )
    }
}
