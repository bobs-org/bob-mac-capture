import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureSpellingStripRouterTests: XCTestCase {
    private let router = CaptureKeyCommandRouter()

    /// Arrow keys carry these two flags on a real keyboard.
    private static let arrow: NSEvent.ModifierFlags = [.numericPad, .function]

    static func key(
        _ characters: String, _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [],
        isARepeat: Bool = false
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: isARepeat, keyCode: keyCode)!
    }

    static let chord = key(";", 41, .command)

    private func assertKeys(
        _ cases: [(NSEvent, CaptureSpellingStripKey?)], isLearned: Bool, line: UInt = #line
    ) {
        for (event, expected) in cases {
            XCTAssertEqual(
                router.spellingStripKey(for: event, isLearned: isLearned), expected,
                "\(event)", line: line)
        }
    }

    func testCommandSemicolonOpensTheStripOnceForEachPress() {
        XCTAssertEqual(router.command(for: Self.chord), .openSpelling)
        XCTAssertEqual(
            router.command(for: Self.key(";", 41, [.command, .capsLock])), .openSpelling)
        // Another layout has the semicolon elsewhere.
        XCTAssertEqual(router.command(for: Self.key(";", 43, .command)), .openSpelling)
        XCTAssertEqual(
            router.command(for: Self.key(";", 41, .command, isARepeat: true)), .consumeKey)
        for modifiers: NSEvent.ModifierFlags in [
            [], .control, [.command, .shift], [.command, .option],
        ] {
            XCTAssertNotEqual(
                router.command(for: Self.key(";", 41, modifiers)), .openSpelling)
        }
    }

    func testCommandSemicolonWorksOverASimilarRowAndAMenu() {
        let contexts = [
            CaptureKeyRoutingContext(similarRowsVisible: true, similarRowFocused: true),
            CaptureKeyRoutingContext(completionVisible: true),
            CaptureKeyRoutingContext(recordCardActive: true),
        ]
        for context in contexts {
            XCTAssertEqual(router.command(for: Self.chord, context: context), .openSpelling)
        }
    }

    func testCardsPromptsPickersAndCompositionsKeepTheirKeys() {
        let contexts = [
            CaptureKeyRoutingContext(stashPickerVisible: true),
            CaptureKeyRoutingContext(templateShelfVisible: true),
            CaptureKeyRoutingContext(snippetPickerVisible: true),
            CaptureKeyRoutingContext(snippetCardVisible: true),
            CaptureKeyRoutingContext(taskIDPromptVisible: true),
            CaptureKeyRoutingContext(pomodoroNamePromptVisible: true),
            CaptureKeyRoutingContext(relationLabelPromptVisible: true),
            CaptureKeyRoutingContext(moveChoiceVisible: true),
            CaptureKeyRoutingContext(tookCardVisible: true),
            CaptureKeyRoutingContext(pullInChoiceVisible: true),
            CaptureKeyRoutingContext(inboxRouteChoiceVisible: true),
            CaptureKeyRoutingContext(refParentPickerVisible: true),
            CaptureKeyRoutingContext(pickerVisible: true),
            CaptureKeyRoutingContext(gcalNoteModeVisible: true),
            CaptureKeyRoutingContext(meetingNotesModeVisible: true),
            CaptureKeyRoutingContext(editorHasMarkedText: true),
        ]
        for context in contexts {
            XCTAssertNotEqual(
                router.command(for: Self.chord, context: context), .openSpelling, "\(context)")
        }
    }

    func testTheOpenStripsKeys() {
        assertKeys(
            [
                (Self.chord, .nextTypo),
                (Self.key("\r", 36), .useSelectedFix),
                (Self.key("\u{3}", 76, .numericPad), .useSelectedFix),
                (Self.key("\t", 48), .useSelectedFix),
                (Self.key("1", 18), .useFix(1)),
                (Self.key("2", 19), .useFix(2)),
                (Self.key("3", 20), .useFix(3)),
                (Self.key("3", 20, .shift), .useFix(3)),
                (Self.key("2", 84, .numericPad), .useFix(2)),
                (Self.key("0", 29), .toggleLearned),
                (Self.key("\u{F703}", 124, Self.arrow), .nextFix),
                (Self.key("\u{F702}", 123, Self.arrow), .previousFix),
                (Self.key("\u{E}", 45, .control), .nextFix),
                (Self.key("\u{10}", 35, .control), .previousFix),
                (Self.key("\u{1B}", 53), .close),
                (Self.key("\u{1B}", 33, .control), .close),
            ], isLearned: false)
    }

    func testAnyOtherKeyIsNotTheStrips() {
        assertKeys(
            [
                (Self.key("q", 12), nil),
                (Self.key("4", 21), nil),
                (Self.key(";", 41), nil),
                (Self.key(" ", 49), nil),
                (Self.key("\u{7F}", 51), nil),
                (Self.key("\r", 36, .command), nil),
                (Self.key("\r", 36, .shift), nil),
                (Self.key("\t", 48, .shift), nil),
                (Self.key("1", 18, .command), nil),
                (Self.key("z", 6, .command), nil),
                (Self.key("\u{F701}", 125, Self.arrow), nil),
                (Self.key("\u{F703}", 124, Self.arrow.union(.command)), nil),
            ], isLearned: false)
    }

    func testAfterLearningOnlyUndoNextAndCloseAreTheStrips() {
        assertKeys(
            [
                (Self.key("0", 29), .toggleLearned),
                (Self.chord, .nextTypo),
                (Self.key("\u{1B}", 53), .close),
                (Self.key("\u{1B}", 33, .control), .close),
                (Self.key("\r", 36), nil),
                (Self.key("\t", 48), nil),
                (Self.key("1", 18), nil),
                (Self.key("\u{F703}", 124, Self.arrow), nil),
                (Self.key("\u{E}", 45, .control), nil),
            ], isLearned: true)
    }
}
