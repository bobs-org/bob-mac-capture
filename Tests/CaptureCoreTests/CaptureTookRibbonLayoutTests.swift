import XCTest

@testable import CaptureCore

final class CaptureTookRibbonLayoutTests: XCTestCase {
    private func fixtureData(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    private func decodeOffer(_ name: String) throws -> CapturePastRecord {
        let response = try JSONDecoder().decode(
            CaptureCommandResponse.self,
            from: fixtureData(name)
        )
        guard case .success(let success) = response else {
            throw NSError(domain: "CaptureTookRibbonLayoutTests", code: 1)
        }
        return try XCTUnwrap(success.pastRecord)
    }

    func testCleanDefaultWindowPlacesMutedNeighbourAndGhost() throws {
        let offer = try decodeOffer("took-offer-clean.json")
        let selection = CaptureTookSelectionState(offer: offer)
        let layout = try XCTUnwrap(
            CaptureTookRibbonLayout.plan(input: selection.ribbonInput, width: 400)
        )
        XCTAssertEqual(layout.beads.count, 1)
        XCTAssertEqual(layout.beads[0].name, "FIX")
        XCTAssertTrue(layout.beads[0].isMuted)
        XCTAssertFalse(layout.beads[0].isOffClock)
        let ghost = try XCTUnwrap(layout.ghost)
        XCTAssertEqual(ghost.displayStart, "14:50")
        XCTAssertEqual(ghost.displayEnd, "14:55")
        XCTAssertEqual(ghost.minutes, 5)
        XCTAssertFalse(ghost.isOffClock)
        XCTAssertGreaterThan(ghost.width, 0)
        XCTAssertTrue(layout.accessibilityLabel.contains("FIX"))
        XCTAssertTrue(layout.accessibilityLabel.contains("worked"))
    }

    func testNeighboursRetainTheirOwnColoursWhenTheGhostMoves() throws {
        var selection = CaptureTookSelectionState(offer: try decodeOffer("took-offer-clean.json"))
        var input = selection.ribbonInput
        input.before = CaptureGapNoteBead(
            name: "FIX", start: "1345", end: "1355", clock: "on", hue: "violet")
        input.after = CaptureGapNoteBead(
            name: "MEET", start: "1500", end: "1530", clock: "on", hue: "orange")
        let initial = try XCTUnwrap(CaptureTookRibbonLayout.plan(input: input, width: 400))
        selection.moveDuration(by: 1)
        input.window = selection.ribbonInput.window
        let moved = try XCTUnwrap(CaptureTookRibbonLayout.plan(input: input, width: 400))
        XCTAssertEqual(initial.beads.map(\.hue), [.violet, .orange])
        XCTAssertEqual(initial.beads, moved.beads)
        let first = try XCTUnwrap(initial.ghost)
        let second = try XCTUnwrap(moved.ghost)
        XCTAssertLessThan(second.x, first.x)
        XCTAssertGreaterThan(second.width, first.width)
    }

    func testOffClockGhostIsDashedAndKeepsNeighbour() throws {
        let offer = try decodeOffer("took-offer-off-clock.json")
        let selection = CaptureTookSelectionState(offer: offer)
        let layout = try XCTUnwrap(
            CaptureTookRibbonLayout.plan(input: selection.ribbonInput, width: 320)
        )
        let ghost = try XCTUnwrap(layout.ghost)
        XCTAssertTrue(ghost.isOffClock)
        XCTAssertEqual(layout.beads.count, 1)
        XCTAssertTrue(layout.accessibilityLabel.contains("off-clock"))
    }

    func testGapSlotUsesGapDataWithoutInventedNeighbours() throws {
        let offer = try decodeOffer("took-offer-annotated-gap.json")
        var selection = CaptureTookSelectionState(offer: offer)
        let lunch = try XCTUnwrap(selection.slots.firstIndex { $0.gap?.note != nil })
        selection.highlight(slotIndex: lunch, optionN: 3)
        XCTAssertNil(selection.ribbonInput.before)
        XCTAssertNil(selection.ribbonInput.after)
        XCTAssertEqual(selection.ribbonInput.gap?.note, "◦ lunch")
        let layout = try XCTUnwrap(
            CaptureTookRibbonLayout.plan(input: selection.ribbonInput, width: 500)
        )
        XCTAssertTrue(layout.beads.isEmpty)
        XCTAssertEqual(layout.gap?.note, "◦ lunch")
        XCTAssertEqual(layout.ghost?.minutes, 15)
        XCTAssertTrue(layout.accessibilityLabel.contains("lunch"))
    }

    func testNarrowWidthKeepsAFiniteGhost() throws {
        let offer = try decodeOffer("took-offer-clean.json")
        let selection = CaptureTookSelectionState(offer: offer)
        let layout = try XCTUnwrap(
            CaptureTookRibbonLayout.plan(input: selection.ribbonInput, width: 80)
        )
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(layout.ghost).width, 2)
        XCTAssertNil(CaptureTookRibbonLayout.plan(input: selection.ribbonInput, width: 0))
    }

    func testReduceMotionHelperDisablesTheGhostSlide() {
        XCTAssertEqual(CaptureTookRibbonMotion.ghostDuration, 0.12, accuracy: 0.0001)
        XCTAssertTrue(CaptureTookRibbonMotion.animation(reduceMotion: false))
        XCTAssertFalse(CaptureTookRibbonMotion.animation(reduceMotion: true))
    }

    func testHHMMWindowParsing() {
        XCTAssertEqual(CaptureTookHHMM.minutes("1450"), 14 * 60 + 50)
        XCTAssertEqual(CaptureTookHHMM.display("1455"), "14:55")
        XCTAssertEqual(CaptureTookHHMM.window("1450-1455")?.endMinutes, 14 * 60 + 55)
        XCTAssertNil(CaptureTookHHMM.window("1455-1450"))
        XCTAssertEqual(CaptureTookHHMM.spokenWindow("1450-1455"), "14:50 to 14:55")
    }
}
