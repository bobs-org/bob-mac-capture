import XCTest

@testable import CaptureCore

final class CaptureEditWriteTests: XCTestCase {
    func testUnchangedDraftWritesNothing() {
        XCTAssertNil(captureWrittenByteRange(from: "@file:ready", to: "@file:ready"))
    }

    func testPureDeletionWritesNothing() {
        XCTAssertNil(captureWrittenByteRange(from: "@file:ready", to: "@file:read"))
    }

    func testTypedSeparator() {
        XCTAssertEqual(
            captureWrittenByteRange(from: "@file", to: "@file:"),
            CaptureRange(start: 5, end: 6)
        )
    }

    func testTypedParentTaskAliasPlusCountsAsWritten() {
        XCTAssertEqual(
            captureWrittenByteRange(from: "@cash", to: "@cash+"),
            CaptureRange(start: 5, end: 6)
        )
    }

    func testBurstIncludingSeparator() {
        XCTAssertEqual(
            captureWrittenByteRange(from: "@file", to: "@file:rea"),
            CaptureRange(start: 5, end: 9)
        )
    }

    func testInsertionIntoEmptyDraft() {
        XCTAssertEqual(
            captureWrittenByteRange(from: "", to: "@file:"),
            CaptureRange(start: 0, end: 6)
        )
    }

    func testInPlaceReplacement() {
        XCTAssertEqual(
            captureWrittenByteRange(from: "@file:ready", to: "@file:x"),
            CaptureRange(start: 6, end: 7)
        )
    }

    func testPeriodAliasRewriteWritesTheCaretSeparator() {
        let written = captureWrittenByteRange(from: "@file.", to: "@file^")
        XCTAssertEqual(written, CaptureRange(start: 5, end: 6))
        XCTAssertTrue(captureEditWroteSeparator(written, before: 6))
    }

    func testMultiBytePrefixUsesUTF8Offsets() {
        XCTAssertEqual(
            captureWrittenByteRange(from: "Hi 🧪 @file", to: "Hi 🧪 @file:"),
            CaptureRange(start: 13, end: 14)
        )
    }

    func testSeparatorMembership() {
        XCTAssertTrue(captureEditWroteSeparator(CaptureRange(start: 5, end: 9), before: 6))
        XCTAssertFalse(captureEditWroteSeparator(CaptureRange(start: 6, end: 9), before: 6))
        XCTAssertFalse(captureEditWroteSeparator(nil, before: 6))
        XCTAssertFalse(captureEditWroteSeparator(CaptureRange(start: 0, end: 1), before: 0))
    }

    func testSigilWriteMatchesTypedTilde() {
        let written = captureWrittenByteRange(from: "New task ", to: "New task ~")
        XCTAssertEqual(written, CaptureRange(start: 9, end: 10))
        XCTAssertTrue(captureEditWroteSigil(written, at: 9, byteCount: 1))
    }

    func testSigilWriteMatchesSecondTildeOfDoubleTilde() {
        let written = captureWrittenByteRange(from: "New task ~", to: "New task ~~")
        XCTAssertEqual(written, CaptureRange(start: 10, end: 11))
        XCTAssertTrue(captureEditWroteSigil(written, at: 9, byteCount: 2))
    }

    func testSigilWriteMatchesBurstStartingWithSigil() {
        let written = captureWrittenByteRange(from: "New task ", to: "New task ~ta")
        XCTAssertEqual(written, CaptureRange(start: 9, end: 12))
        XCTAssertTrue(captureEditWroteSigil(written, at: 9, byteCount: 1))
    }

    func testSigilWriteIgnoresSpaceTypedJustBeforeSigil() {
        let single = captureWrittenByteRange(from: "Fix~tasks:target", to: "Fix ~tasks:target")
        XCTAssertEqual(single, CaptureRange(start: 3, end: 4))
        XCTAssertFalse(captureEditWroteSigil(single, at: 4, byteCount: 1))

        let double = captureWrittenByteRange(from: "Fix~~tasks:target", to: "Fix ~~tasks:target")
        XCTAssertEqual(double, CaptureRange(start: 3, end: 4))
        XCTAssertFalse(captureEditWroteSigil(double, at: 4, byteCount: 2))
    }

    func testSigilWriteIgnoresDeletion() {
        let written = captureWrittenByteRange(
            from: "New task ~tasks:target ",
            to: "New task ~tasks:target"
        )
        XCTAssertNil(written)
        XCTAssertFalse(captureEditWroteSigil(written, at: 9, byteCount: 1))
    }

    func testSigilWriteIgnoresTextTypedAfterSigil() {
        let inside = captureWrittenByteRange(
            from: "New task ~tasks:target",
            to: "New task ~tasks:targxet"
        )
        XCTAssertEqual(inside, CaptureRange(start: 20, end: 21))
        XCTAssertFalse(captureEditWroteSigil(inside, at: 9, byteCount: 1))

        let trailing = captureWrittenByteRange(from: "New task ~ta", to: "New task ~tar")
        XCTAssertEqual(trailing, CaptureRange(start: 12, end: 13))
        XCTAssertFalse(captureEditWroteSigil(trailing, at: 9, byteCount: 1))
        XCTAssertFalse(captureEditWroteSigil(CaptureRange(start: 9, end: 9), at: 9, byteCount: 1))
        XCTAssertFalse(captureEditWroteSigil(CaptureRange(start: 9, end: 10), at: 9, byteCount: 0))
    }
}
