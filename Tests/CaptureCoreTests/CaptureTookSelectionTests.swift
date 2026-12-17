import Foundation
import XCTest

@testable import CaptureCore

final class CaptureTookSelectionTests: XCTestCase {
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
            throw NSError(domain: "CaptureTookSelectionTests", code: 1)
        }
        return try XCTUnwrap(success.pastRecord)
    }

    private func state(_ name: String) throws -> CaptureTookSelectionState {
        CaptureTookSelectionState(offer: try decodeOffer(name))
    }

    func testCleanFixtureStartsOnBobsDefaultAndReturnAcceptsFiveMinutes() throws {
        var selection = try state("took-offer-clean.json")
        XCTAssertEqual(selection.slotIndex, 0)
        XCTAssertEqual(selection.optionN, 1)
        XCTAssertEqual(selection.currentOption?.minutes, 5)
        XCTAssertEqual(selection.currentOption?.window, "1450-1455")
        XCTAssertEqual(selection.clockDescription, "Worked")
        XCTAssertFalse(selection.isOffClock)
        XCTAssertEqual(selection.taskTitle, "Read Claude reset support request")
        XCTAssertEqual(selection.typeName, "READ")
        XCTAssertTrue(selection.selectionAnnouncement.contains("How long did it take?"))
        XCTAssertTrue(selection.selectionAnnouncement.contains("Worked"))
        XCTAssertEqual(selection.teachingText, "x=read1")
        XCTAssertEqual(
            selection.apply(.acceptHighlighted),
            .accept(answer: "1", window: "1450-1455")
        )
    }

    func testCleanDigitAcceptsImmediatelyUsingExactAnswerAndWindow() throws {
        var selection = try state("took-offer-clean.json")
        XCTAssertEqual(
            selection.apply(.digit(3)),
            .accept(answer: "3", window: "1440-1455")
        )
        XCTAssertEqual(selection.optionN, 3)
        XCTAssertEqual(selection.currentOption?.minutes, 15)
    }

    func testSlotCyclingFollowsBobsOrderAndKeepsTheDigit() throws {
        var selection = try state("took-offer-clean.json")
        selection.apply(.cycleSlot(forward: true))
        XCTAssertEqual(selection.currentSlot?.key, "after_last")
        XCTAssertEqual(selection.optionN, 1)
        XCTAssertEqual(selection.currentOption?.answer, "1~")
        XCTAssertEqual(selection.currentOption?.window, "1355-1400")
        selection.apply(.cycleSlot(forward: true))
        XCTAssertEqual(selection.currentSlot?.key, "now")
        selection.apply(.cycleSlot(forward: false))
        XCTAssertEqual(selection.currentSlot?.key, "after_last")
        XCTAssertEqual(selection.apply(.cycleSlot(forward: false)), nil)
        XCTAssertEqual(selection.currentSlot?.key, "now")
    }

    func testDurationKeysMoveHighlightWithoutAccepting() throws {
        var selection = try state("took-offer-clean.json")
        XCTAssertNil(selection.apply(.moveDuration(1)))
        XCTAssertEqual(selection.optionN, 2)
        XCTAssertTrue(selection.highlightDirty)
        XCTAssertNil(selection.apply(.moveDuration(1)))
        XCTAssertEqual(selection.optionN, 3)
        XCTAssertNil(selection.apply(.moveDuration(-1)))
        XCTAssertEqual(selection.optionN, 2)
        XCTAssertNil(selection.apply(.moveDuration(-1)))
        XCTAssertEqual(selection.optionN, 1)
        XCTAssertNil(selection.apply(.moveDuration(-1)))
        XCTAssertEqual(selection.optionN, 1)
        XCTAssertNil(selection.apply(.moveDuration(1)))
        XCTAssertEqual(selection.optionN, 2)
        XCTAssertEqual(
            selection.apply(.acceptHighlighted),
            .accept(answer: "2", window: "1445-1455")
        )
    }

    func testZeroSkipsEvenWhenADurationIsHighlighted() throws {
        var selection = try state("took-offer-clean.json")
        selection.apply(.moveDuration(1))
        XCTAssertEqual(selection.apply(.skip), .skip)
    }

    func testTrimNeedsASecondDeliberatePressOfTheSameDigit() throws {
        var selection = try state("took-offer-trim.json")
        XCTAssertNil(selection.apply(.digit(2)))
        XCTAssertEqual(selection.optionN, 2)
        XCTAssertEqual(selection.currentOption?.verdict, "trim")
        XCTAssertEqual(selection.currentOption?.trim?.name, "MEET")
        XCTAssertEqual(selection.currentOption?.trim?.minutes, 5)
        XCTAssertTrue(selection.warningText?.contains("MEET") == true)
        XCTAssertNil(selection.apply(.digit(3)))
        XCTAssertEqual(selection.optionN, 3)
        XCTAssertTrue(selection.warningText?.contains("10m") == true)
        XCTAssertNil(selection.apply(.digit(2)))
        XCTAssertEqual(
            selection.apply(.digit(2)),
            .accept(answer: "2!", window: "1445-1455")
        )
    }

    func testReturnCannotBypassOrReplaceADigitWarning() throws {
        var selection = try state("took-offer-trim.json")
        XCTAssertNil(selection.apply(.digit(2)))
        XCTAssertFalse(selection.canAcceptHighlighted)
        XCTAssertNil(selection.apply(.acceptHighlighted))
        XCTAssertNil(selection.apply(.acceptHighlighted))
        XCTAssertEqual(selection.pendingConfirmation?.n, 2)
        XCTAssertEqual(
            selection.apply(.digit(2)),
            .accept(answer: "2!", window: "1445-1455")
        )
    }

    func testDirtyHighlightClearsAPendingTrimWarning() throws {
        var selection = try state("took-offer-trim.json")
        XCTAssertNil(selection.apply(.digit(2)))
        XCTAssertNotNil(selection.pendingConfirmation)
        selection.apply(.moveDuration(1))
        XCTAssertNil(selection.pendingConfirmation)
        XCTAssertEqual(selection.optionN, 3)
        XCTAssertTrue(selection.highlightDirty)
        XCTAssertNil(selection.apply(.acceptHighlighted))
        XCTAssertNotNil(selection.pendingConfirmation)
        XCTAssertTrue(selection.canAcceptHighlighted)
        XCTAssertNil(selection.apply(.acceptHighlighted, isRepeat: true))
        XCTAssertEqual(
            selection.apply(.acceptHighlighted),
            .accept(answer: "3!", window: "1440-1455")
        )
    }

    func testRepeatedKeysNeverConfirmATrim() throws {
        var selection = try state("took-offer-trim.json")
        XCTAssertNil(selection.apply(.digit(2)))
        XCTAssertNil(selection.apply(.digit(2), isRepeat: true))
        XCTAssertNil(selection.apply(.acceptHighlighted, isRepeat: true))
        XCTAssertNotNil(selection.pendingConfirmation)
        XCTAssertEqual(
            selection.apply(.digit(2)),
            .accept(answer: "2!", window: "1445-1455")
        )
    }

    func testAnnotatedGapNeedsASecondPressEvenWhenTheVerdictIsOk() throws {
        var selection = try state("took-offer-annotated-gap.json")
        let lunch = try XCTUnwrap(selection.slots.firstIndex { $0.gap?.note != nil })
        selection.highlight(slotIndex: lunch, optionN: 1)
        XCTAssertEqual(selection.currentSlot?.gap?.note, "◦ lunch")
        XCTAssertEqual(selection.currentOption?.verdict, "ok")
        XCTAssertNil(selection.apply(.digit(1)))
        XCTAssertTrue(selection.warningText?.contains("lunch") == true)
        XCTAssertNil(selection.apply(.acceptHighlighted))
        selection.apply(.cycleSlot(forward: true))
        selection.apply(.cycleSlot(forward: false))
        XCTAssertNil(selection.pendingConfirmation)
        XCTAssertNil(selection.apply(.digit(1)))
        XCTAssertEqual(
            selection.apply(.digit(1)),
            .accept(answer: "1~1230", window: "1230-1235")
        )
    }

    func testRefusedOptionCannotSubmitAndLeavesSkipAndCancel() throws {
        var selection = try state("took-offer-refusal.json")
        XCTAssertNil(selection.apply(.digit(9)))
        XCTAssertEqual(selection.currentOption?.verdict, "refuse")
        XCTAssertNil(selection.currentOption?.answer)
        XCTAssertNil(selection.currentOption?.window)
        XCTAssertFalse(selection.canRecordCurrent)
        XCTAssertNotNil(selection.warningText)
        XCTAssertNil(selection.apply(.acceptHighlighted))
        XCTAssertEqual(selection.apply(.skip), .skip)

        selection = try state("took-offer-refusal.json")
        selection.apply(.digit(9))
        XCTAssertEqual(selection.apply(.back), .cancel)
    }

    func testRefusedDefaultLeavesSkipAndCancelUsable() throws {
        let fixture = try decodeOffer("took-offer-refusal.json")
        let offer = CapturePastRecord(
            supported: true,
            eligible: true,
            defaultChoice: CapturePastRecordDefault(slot: 0, n: 9, answer: "9"),
            slots: fixture.slots
        )
        var selection = CaptureTookSelectionState(offer: offer)
        XCTAssertFalse(selection.canAcceptHighlighted)
        XCTAssertNil(selection.apply(.acceptHighlighted))
        XCTAssertEqual(selection.warningText, try XCTUnwrap(selection.currentOption?.message))
        XCTAssertNil(selection.ribbonInput.window)
        XCTAssertEqual(selection.apply(.skip), .skip)
        XCTAssertEqual(selection.apply(.back), .cancel)
    }

    func testUnknownVerdictCannotSubmit() {
        let offer = CapturePastRecord(
            supported: true,
            eligible: true,
            defaultChoice: CapturePastRecordDefault(slot: 0, n: 1, answer: "1"),
            slots: [
                CapturePastRecordSlot(
                    key: "now",
                    kind: "now",
                    label: "ending now",
                    edge: "1453",
                    rounded: 0,
                    options: [
                        CapturePastRecordOption(
                            n: 1, minutes: 5, verdict: "maybe", answer: "1", window: "1450-1455")
                    ]
                )
            ]
        )
        var selection = CaptureTookSelectionState(offer: offer)
        XCTAssertFalse(selection.canRecordCurrent)
        XCTAssertNil(selection.apply(.digit(1)))
        XCTAssertNil(selection.apply(.acceptHighlighted))
    }

    func testShortActualDurationsShowBobMinutesNotTheDigitTimesFive() throws {
        var selection = try state("took-offer-trim.json")
        selection.apply(.cycleSlot(forward: true))
        XCTAssertEqual(selection.currentSlot?.key, "after_last")
        selection.apply(.moveDuration(1))
        XCTAssertEqual(selection.optionN, 2)
        XCTAssertEqual(selection.currentOption?.minutes, 5)
        XCTAssertEqual(selection.currentOption?.window, "1450-1455")
        XCTAssertTrue(selection.selectionAnnouncement.contains("5 minutes"))
    }

    func testRawEditReturnRequestsValidationAndEscapeLeavesTheEditorFirst() throws {
        var selection = try state("took-offer-clean.json")
        selection.apply(.beginRawEdit)
        XCTAssertTrue(selection.isEditingRaw)
        XCTAssertEqual(selection.rawText, "1")
        selection.apply(.rawCharacter("x"))
        XCTAssertEqual(selection.rawText, "1x")
        XCTAssertEqual(selection.apply(.acceptHighlighted), .validateRaw("1x"))
        XCTAssertTrue(selection.isEditingRaw)
        XCTAssertNil(selection.apply(.back))
        XCTAssertFalse(selection.isEditingRaw)
        XCTAssertEqual(selection.apply(.back), .cancel)
    }

    func testQTypesInTheRawEditorAndCtrlBracketAlwaysBacksOut() throws {
        var selection = try state("took-offer-clean.json")
        selection.apply(.beginRawEdit)
        XCTAssertNil(selection.apply(.rawCharacter("q")))
        XCTAssertEqual(selection.rawText, "1q")
        XCTAssertNil(selection.apply(.back))
        XCTAssertFalse(selection.isEditingRaw)
        XCTAssertEqual(selection.apply(.back), .cancel)
    }

    func testRawDeleteAndTextReplacementClearAPendingWarning() throws {
        var selection = try state("took-offer-trim.json")
        XCTAssertNil(selection.apply(.digit(2)))
        XCTAssertNotNil(selection.pendingConfirmation)
        selection.apply(.beginRawEdit)
        XCTAssertNil(selection.pendingConfirmation)
        XCTAssertEqual(selection.rawText, "2!")
        selection.apply(.rawDelete)
        XCTAssertEqual(selection.rawText, "2")
        selection.updateRawText("2~")
        XCTAssertEqual(selection.rawText, "2~")
    }

    func testEscapeAliasesAndOfferReseedClearWarnings() throws {
        var selection = try state("took-offer-trim.json")
        XCTAssertNil(selection.apply(.digit(2)))
        let offer = selection.offer
        selection.reseed(offer: offer)
        XCTAssertNil(selection.pendingConfirmation)
        XCTAssertEqual(selection.slotIndex, 0)
        XCTAssertEqual(selection.optionN, 1)
        XCTAssertFalse(selection.isEditingRaw)
    }

    func testOffClockUsesANonColourClockLabelAndDashedRibbon() throws {
        let selection = try state("took-offer-off-clock.json")
        XCTAssertEqual(selection.clockDescription, "Off-clock")
        XCTAssertTrue(selection.isOffClock)
        XCTAssertTrue(selection.ribbonInput.isOffClock)
        XCTAssertTrue(selection.selectionAnnouncement.contains("Off-clock"))
        XCTAssertNotNil(selection.ribbonInput.before)
    }

    func testRibbonInputOmitsNeighboursOnNonDefaultSlots() throws {
        var selection = try state("took-offer-clean.json")
        XCTAssertNotNil(selection.ribbonInput.before)
        selection.apply(.cycleSlot(forward: true))
        XCTAssertNil(selection.ribbonInput.before)
        XCTAssertNil(selection.ribbonInput.after)
        XCTAssertEqual(selection.ribbonInput.window, "1355-1400")
    }

    func testLongTitleAndGapNoteStayInTheAnnouncement() throws {
        var selection = try state("took-offer-annotated-gap.json")
        let lunch = try XCTUnwrap(selection.slots.firstIndex { $0.gap?.note != nil })
        selection.highlight(slotIndex: lunch, optionN: 4)
        XCTAssertTrue(selection.selectionAnnouncement.contains("◦ lunch"))
        XCTAssertTrue(selection.cardAccessibilityLabel.hasPrefix("Took,"))
    }

    func testRepeatedReturnIgnoredOnACleanDefault() throws {
        var selection = try state("took-offer-clean.json")
        XCTAssertNil(selection.apply(.acceptHighlighted, isRepeat: true))
        XCTAssertEqual(
            selection.apply(.acceptHighlighted),
            .accept(answer: "1", window: "1450-1455")
        )
    }
}
