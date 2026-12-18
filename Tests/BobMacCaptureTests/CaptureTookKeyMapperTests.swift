import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureTookKeyMapperTests: XCTestCase {
    private func keyEvent(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        characters: String = "",
        isARepeat: Bool = false
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: isARepeat,
            keyCode: keyCode
        )!
    }

    func testMapperCoversTheTookTable() {
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 36, characters: "\r"), isEditingRaw: false),
            .acceptHighlighted
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 76, characters: "\u{3}"), isEditingRaw: false),
            .acceptHighlighted
        )
        for n in 1...9 {
            XCTAssertEqual(
                CaptureTookKeyMapper.key(
                    for: keyEvent(keyCode: 18, characters: String(n)), isEditingRaw: false),
                .digit(n)
            )
        }
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 29, characters: "0"), isEditingRaw: false),
            .skip
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 50, characters: "~"), isEditingRaw: false),
            .cycleSlot(forward: true)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(for: keyEvent(keyCode: 48), isEditingRaw: false),
            .cycleSlot(forward: true)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 48, modifiers: .shift), isEditingRaw: false),
            .cycleSlot(forward: false)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(for: keyEvent(keyCode: 125), isEditingRaw: false),
            .cycleSlot(forward: true)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(for: keyEvent(keyCode: 126), isEditingRaw: false),
            .cycleSlot(forward: false)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 4, characters: "h"), isEditingRaw: false),
            .moveDuration(-1)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 37, characters: "l"), isEditingRaw: false),
            .moveDuration(1)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(for: keyEvent(keyCode: 123), isEditingRaw: false),
            .moveDuration(-1)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(for: keyEvent(keyCode: 124), isEditingRaw: false),
            .moveDuration(1)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 24, characters: "="), isEditingRaw: false),
            .beginRawEdit
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(for: keyEvent(keyCode: 53), isEditingRaw: false),
            .back
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 12, characters: "q"), isEditingRaw: false),
            .back
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 33, modifiers: .control, characters: "["),
                isEditingRaw: false),
            .back
        )
    }

    func testHardwareArrowFlagsDoNotBlockNavigationOrOverrideShortcuts() {
        let flags: NSEvent.ModifierFlags = [.numericPad, .function]
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 123, modifiers: flags), isEditingRaw: false),
            .moveDuration(-1)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 125, modifiers: flags), isEditingRaw: false),
            .cycleSlot(forward: true)
        )
        XCTAssertNil(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 123, modifiers: flags.union(.command)), isEditingRaw: false)
        )
    }

    func testRawEditorLetsQTypeAndAlwaysHonoursCtrlBracket() {
        XCTAssertNil(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 12, characters: "q"), isEditingRaw: true)
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 33, modifiers: .control, characters: "["),
                isEditingRaw: true),
            .back
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(for: keyEvent(keyCode: 53), isEditingRaw: true),
            .back
        )
        XCTAssertEqual(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 36, characters: "\r"), isEditingRaw: true),
            .acceptHighlighted
        )
        XCTAssertNil(CaptureTookKeyMapper.key(for: keyEvent(keyCode: 51), isEditingRaw: true))
        XCTAssertNil(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 18, characters: "1"), isEditingRaw: true)
        )
    }

    func testLiveRouterKeepsTheTookCardAheadOfEditorCommands() {
        let router = CaptureKeyCommandRouter()
        var context = CaptureKeyRoutingContext(tookCardVisible: true)
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, characters: "\r"), context: context),
            .tookKey(.acceptHighlighted, isRepeat: false)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(
                    keyCode: 36, modifiers: .control, characters: "\r"), context: context),
            .consumeKey
        )

        context.tookCardRawEditing = true
        context.tookRawFieldFocused = true
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 12, characters: "q"), context: context)
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 0, modifiers: .command, characters: "a"), context: context)
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 9, modifiers: .command, characters: "v"), context: context)
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(
                    keyCode: 36, modifiers: .control, characters: "\r"), context: context),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, characters: "\r", isARepeat: true), context: context),
            .tookKey(.acceptHighlighted, isRepeat: true)
        )
    }

    func testMappedKeysDriveACleanFixture() throws {
        let offer = try decodeOffer("took-offer-clean.json")
        var selection = CaptureTookSelectionState(offer: offer)
        let returnKey = try XCTUnwrap(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 36, characters: "\r"), isEditingRaw: false)
        )
        XCTAssertEqual(
            selection.apply(returnKey),
            .accept(answer: "1", window: "1450-1455")
        )
    }

    func testMappedRepeatDoesNotConfirmTrim() throws {
        let offer = try decodeOffer("took-offer-trim.json")
        var selection = CaptureTookSelectionState(offer: offer)
        let two = try XCTUnwrap(
            CaptureTookKeyMapper.key(
                for: keyEvent(keyCode: 19, characters: "2"), isEditingRaw: false)
        )
        XCTAssertNil(selection.apply(two))
        XCTAssertNil(selection.apply(two, isRepeat: true))
        XCTAssertEqual(
            selection.apply(two),
            .accept(answer: "2!", window: "1445-1455")
        )
    }

    private func decodeOffer(_ name: String) throws -> CapturePastRecord {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        let response = try JSONDecoder().decode(
            CaptureCommandResponse.self,
            from: Data(contentsOf: url)
        )
        guard case .success(let success) = response else {
            throw NSError(domain: "CaptureTookKeyMapperTests", code: 1)
        }
        return try XCTUnwrap(success.pastRecord)
    }
}
