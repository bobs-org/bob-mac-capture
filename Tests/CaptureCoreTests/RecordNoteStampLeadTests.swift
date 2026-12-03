import XCTest

@testable import CaptureCore

final class RecordNoteStampLeadTests: XCTestCase {
    func testCanonicalSplitsStampAndBody() {
        let split = RecordNoteStampLead.split("*2026-12-03 12:59* — Spicy tuna was great")
        XCTAssertEqual(split?.stamp, "2026-12-03 12:59")
        XCTAssertEqual(split?.body, "Spicy tuna was great")
    }

    func testBulletAndIndentationStillSplit() {
        XCTAssertEqual(
            RecordNoteStampLead.split("- *2026-12-03 12:59* — Lunch")?.stamp,
            "2026-12-03 12:59")
        XCTAssertEqual(
            RecordNoteStampLead.split("  - *2026-12-03 12:59* — Lunch")?.body,
            "Lunch")
        XCTAssertEqual(
            RecordNoteStampLead.split("  *2026-12-03 12:59* — Lunch")?.stamp,
            "2026-12-03 12:59")
    }

    func testMissingEmDashDoesNotParse() {
        XCTAssertNil(RecordNoteStampLead.split("*2026-12-03 12:59* - Lunch"))
        XCTAssertNil(RecordNoteStampLead.split("*2026-12-03 12:59* Lunch"))
        XCTAssertNil(RecordNoteStampLead.split("*2026-12-03 12:59*: Lunch"))
    }

    func testSingleDigitHourDoesNotParse() {
        XCTAssertNil(RecordNoteStampLead.split("*2026-12-03 1:59* — Lunch"))
    }

    func testDateColonLegacyDoesNotParse() {
        XCTAssertNil(RecordNoteStampLead.split("2026-11-15: Seeded"))
        XCTAssertNil(RecordNoteStampLead.split("- 2026-11-15: Seeded"))
        XCTAssertNil(RecordNoteStampLead.split("- 2026-11-15 08:05: Call"))
    }

    func testBodyContainingAsterisksKeepsBodyVerbatim() {
        let split = RecordNoteStampLead.split("*2026-12-03 12:59* — *bold* and more")
        XCTAssertEqual(split?.stamp, "2026-12-03 12:59")
        XCTAssertEqual(split?.body, "*bold* and more")
    }

    func testBlankBodyDoesNotParse() {
        XCTAssertNil(RecordNoteStampLead.split("*2026-12-03 12:59* — "))
        XCTAssertNil(RecordNoteStampLead.split("*2026-12-03 12:59* —"))
    }
}
