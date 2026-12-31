import XCTest

@testable import CaptureCore

/// Where the version goes in the title bar, at the default and the narrowest panel.
final class CapturePanelTitlePlacementTests: XCTestCase {
    private func place(
        _ title: Double, capacity: Double?, in panel: Double = 620
    ) -> CapturePanelTitlePlacement {
        CapturePanelTitlePlacement(
            panelWidth: panel, titleWidth: title, capacityWidth: capacity, trailingInset: 18)
    }

    func testTheVersionIsCenteredWhileItFits() {
        for panel in [620, 760] as [Double] {
            for capacity in [nil, 52, 115] as [Double?] {
                let placement = place(160, capacity: capacity, in: panel)
                XCTAssertEqual(placement.titleX, (panel - 160) / 2)
                XCTAssertEqual(placement.titleWidth, 160)
            }
        }
        // The capacity starts at 402 and the version ends 12 points before it.
        XCTAssertEqual(place(160, capacity: 200).titleX, 230)
    }

    func testTheVersionShiftsLeftJustEnough() {
        for capacity in [201, 250, 300] as [Double] {
            let placement = place(160, capacity: capacity)
            XCTAssertEqual(placement.titleWidth, 160)
            XCTAssertLessThan(placement.titleX, 230)
            XCTAssertEqual(placement.titleMaxX, 620 - 18 - capacity - 12)
        }
    }

    func testTheVersionStopsAtTheWindowButtonsAndGetsShorter() {
        // The capacity starts at 352, which leaves 260 points from 80 to 340.
        XCTAssertEqual(place(260, capacity: 250).titleX, 80)
        XCTAssertEqual(place(260, capacity: 250).titleWidth, 260)
        let shortened = place(400, capacity: 250)
        XCTAssertEqual(shortened.titleX, 80)
        XCTAssertEqual(shortened.titleWidth, 260)
        XCTAssertEqual(shortened.titleMaxX, 340)
        XCTAssertEqual(place(400, capacity: 250, in: 760).titleX, 80)
        XCTAssertEqual(place(400, capacity: 250, in: 760).titleWidth, 400)
    }

    func testALongVersionAloneStaysInsideThePanel() {
        XCTAssertEqual(place(460, capacity: nil).titleX, 80)
        XCTAssertEqual(place(500, capacity: nil).titleWidth, 500)
        let shortened = place(600, capacity: nil)
        XCTAssertEqual(shortened.titleX, 80)
        XCTAssertEqual(shortened.titleMaxX, 602)
    }

    func testNoRoomIsNeverANegativeWidth() {
        XCTAssertEqual(place(160, capacity: 560).titleX, 80)
        XCTAssertEqual(place(160, capacity: 560).titleWidth, 0)
    }
}
