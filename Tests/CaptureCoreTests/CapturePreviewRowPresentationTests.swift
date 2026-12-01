import XCTest

@testable import CaptureCore

/// The portable preview-row presentation: clip glyph opens each contiguous
/// clip run, log rows read secondary, managed drawer headers render as
/// headers, unknown roles stay plain, and clip rows gain a "clipboard:"
/// VoiceOver prefix. The SwiftUI stack paints these facts verbatim.
final class CapturePreviewRowPresentationTests: XCTestCase {
    func testGlyphOpensEachContiguousClipRun() throws {
        let presented = CapturePreviewRowPresentation.present(rows: [
            CapturePreviewRow(text: "- [ ] #task jot", depth: 0, role: "parent"),
            CapturePreviewRow(text: "\t- one", depth: 1, role: "clip"),
            CapturePreviewRow(text: "\t- two", depth: 1, role: "clip"),
            CapturePreviewRow(text: "\t- note", depth: 1, role: "authored"),
            CapturePreviewRow(text: "\t- three", depth: 1, role: "clip"),
        ])

        XCTAssertEqual(
            presented.map(\.showsClipGlyph),
            [false, true, false, false, true]
        )
        XCTAssertTrue(CapturePreviewRowPresentation.showsGutter(for: [
            CapturePreviewRow(text: "- [ ] #task jot", depth: 0, role: "parent"),
            CapturePreviewRow(text: "\t- one", depth: 1, role: "clip"),
        ]))
    }

    func testCliplessStacksKeepNoGutter() throws {
        XCTAssertFalse(CapturePreviewRowPresentation.showsGutter(for: [
            CapturePreviewRow(text: "- [ ] #task jot", depth: 0, role: "parent"),
            CapturePreviewRow(text: "\t- note", depth: 1, role: "authored"),
        ]))
        XCTAssertFalse(CapturePreviewRowPresentation.showsGutter(for: []))
    }

    func testStylesFollowRoles() throws {
        let presented = CapturePreviewRowPresentation.present(rows: [
            CapturePreviewRow(text: "- [ ] #task jot", depth: 0, role: "parent"),
            CapturePreviewRow(text: "\t- child", depth: 1, role: "authored"),
            CapturePreviewRow(text: "\t- pasted", depth: 1, role: "clip"),
            CapturePreviewRow(text: "\t+ 25m", depth: 1, role: "log"),
            CapturePreviewRow(text: "\t- **Notes**", depth: 1, role: "managed"),
            CapturePreviewRow(text: "\t- dep", depth: 1, role: "managed"),
            CapturePreviewRow(text: "\t- future", depth: 1, role: "future-role"),
        ])

        XCTAssertEqual(presented[0].style, .parent)
        XCTAssertEqual(presented[1].style, .authored)
        XCTAssertEqual(presented[2].style, .clip(runStart: true))
        XCTAssertEqual(presented[3].style, .log)
        XCTAssertEqual(presented[4].style, .managedHeader)
        XCTAssertEqual(presented[5].style, .managed)
        XCTAssertEqual(presented[6].style, .authored)
    }

    func testSpokenTextPrefixesOnlyClipRows() throws {
        let presented = CapturePreviewRowPresentation.present(rows: [
            CapturePreviewRow(text: "- [ ] #task jot", depth: 0, role: "parent"),
            CapturePreviewRow(text: "\t- pasted", depth: 1, role: "clip"),
            CapturePreviewRow(text: "\t+ 25m", depth: 1, role: "log"),
        ])

        XCTAssertEqual(
            presented.map(\.spokenText),
            ["- [ ] #task jot", "clipboard: \t- pasted", "\t+ 25m"]
        )
    }

    func testDrawerHeaderDetection() throws {
        XCTAssertTrue(
            CapturePreviewRowPresentation.isDrawerHeader("\t- **Notes**")
        )
        XCTAssertTrue(CapturePreviewRowPresentation.isDrawerHeader("- #future-work"))
        XCTAssertFalse(CapturePreviewRowPresentation.isDrawerHeader("- [ ] #task jot"))
        XCTAssertFalse(
            CapturePreviewRowPresentation.isDrawerHeader("\t- **bold** trailing")
        )
        XCTAssertFalse(CapturePreviewRowPresentation.isDrawerHeader("\t- pasted"))
    }
}
