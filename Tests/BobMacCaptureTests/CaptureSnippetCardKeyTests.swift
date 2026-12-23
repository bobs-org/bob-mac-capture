import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Every key while the New snippet card is up, and the keys that open it.
@MainActor
final class CaptureSnippetCardKeyTests: XCTestCase {
    private typealias Action = CaptureSnippetCardKeyAction

    private struct Key {
        let code: UInt16
        let characters: String
        var modifiers: NSEvent.ModifierFlags = []

        static let enter = Key(code: 36, characters: "\r")
        static let keypadEnter = Key(code: 76, characters: "\u{3}")
        static let tab = Key(code: 48, characters: "\t")
        static let escape = Key(code: 53, characters: "\u{1b}")
        static let delete = Key(code: 51, characters: "\u{7f}")
        static let left = Key(code: 123, characters: "\u{f702}")
        static let q = Key(code: 12, characters: "q")
        static let letter = Key(code: 0, characters: "a")

        func with(_ modifiers: NSEvent.ModifierFlags) -> Key {
            Key(code: code, characters: characters, modifiers: modifiers)
        }
    }

    private let router = CaptureKeyCommandRouter()

    private func event(_ key: Key, isRepeat: Bool = false) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: key.modifiers, timestamp: 0,
            windowNumber: 0, context: nil, characters: key.characters,
            charactersIgnoringModifiers: key.characters, isARepeat: isRepeat, keyCode: key.code)!
    }

    private func command(
        _ key: Key, focus: CaptureSnippetCardState.Field?, isPending: Bool = false,
        hasMarkedText: Bool = false, isRepeat: Bool = false
    ) -> CaptureKeyCommand? {
        router.command(
            for: event(key, isRepeat: isRepeat),
            context: CaptureKeyRoutingContext(
                snippetCardVisible: true, snippetCardFocus: focus,
                snippetCardFocusIsPending: isPending, keyIsRepeat: isRepeat,
                editorHasMarkedText: hasMarkedText))
    }

    private func assertAction(
        _ key: Key, _ expected: Action,
        in places: [CaptureSnippetCardState.Field?] = [.trigger, .text, nil],
        isRepeat: Bool = false, line: UInt = #line
    ) {
        for place in places {
            XCTAssertEqual(
                command(key, focus: place, isRepeat: isRepeat), .snippetCardKey(expected),
                "focus \(String(describing: place))", line: line)
        }
    }

    func testTheKeyTable() {
        for key in [Key.enter, .keypadEnter] {
            assertAction(key, .pressReturn)
            assertAction(key, .consume, isRepeat: true)
            assertAction(key.with(.shift), .newLine, in: [.text])
            assertAction(key.with(.shift), .consume, in: [.trigger, nil])
            for modifiers: NSEvent.ModifierFlags in [
                .command, .control, .option, [.command, .shift], [.control, .shift],
            ] {
                assertAction(key.with(modifiers), .consume)
            }
        }
        assertAction(.tab, .pressTab)
        assertAction(.tab.with(.shift), .pressTab)
        assertAction(.escape, .escape)
        assertAction(Key(code: 33, characters: "\u{1b}", modifiers: .control), .escape)
        assertAction(Key(code: 1, characters: "\u{13}", modifiers: .control), .flipScope)
        assertAction(Key(code: 14, characters: "e", modifiers: .command), .edit)
        // Held down, none of these acts twice.
        for key in [Key.tab, .escape, Key(code: 1, characters: "\u{13}", modifiers: .control)] {
            assertAction(key, .consume, isRepeat: true)
        }
    }

    func testQTypesInAFieldAndClosesOutsideOne() {
        assertAction(.q, .native, in: [.trigger, .text])
        assertAction(.q, .escape, in: [nil])
        assertAction(Key(code: 12, characters: "Q", modifiers: .shift), .escape, in: [nil])
        assertAction(.q, .consume, in: [nil], isRepeat: true)
    }

    func testEveryOtherCaptureShortcutIsConsumed() {
        let shortcuts = [
            Key(code: 46, characters: "m", modifiers: .command),
            Key(code: 14, characters: "E", modifiers: [.command, .shift]),
            Key(code: 8, characters: "C", modifiers: [.command, .shift]),
            Key(code: 42, characters: "\\", modifiers: .command),
            Key(code: 8, characters: "\u{3}", modifiers: .control),
            Key(code: 17, characters: "\u{14}", modifiers: .control),
            Key(code: 5, characters: "\u{7}", modifiers: .control),
            Key(code: 3, characters: "\u{6}", modifiers: [.control, .shift]),
            Key(code: 38, characters: "\n", modifiers: .control),
            Key(code: 45, characters: "n", modifiers: .command),
            Key(code: 1, characters: "s", modifiers: .command),
        ]
        for key in shortcuts {
            assertAction(key, .consume)
        }
        for (index, code) in [18, 19, 20, 21, 23].enumerated() {
            assertAction(
                Key(code: UInt16(code), characters: "\(index + 1)", modifiers: .command), .consume)
        }
    }

    func testNativeEditingWorksInBothFields() {
        let editing = [
            Key.letter, .letter.with(.option), .delete, .delete.with(.option),
            .delete.with(.command), .left, .left.with([.command, .shift]),
            Key(code: 6, characters: "z", modifiers: .command),
            Key(code: 6, characters: "Z", modifiers: [.command, .shift]),
            Key(code: 9, characters: "v", modifiers: .command),
            Key(code: 0, characters: "a", modifiers: .command),
            Key(code: 0, characters: "\u{1}", modifiers: .control),
            Key(code: 3, characters: "\u{6}", modifiers: .control),
            Key(code: 40, characters: "\u{b}", modifiers: .control),
            // A dead key has no characters until the composition ends.
            Key(code: 32, characters: "", modifiers: .option),
        ]
        for key in editing {
            assertAction(key, .native, in: [.trigger, .text])
            assertAction(key, .native, in: [.trigger, .text], isRepeat: true)
            assertAction(key, .consume, in: [nil])
        }
        // A function key would type a private-use character.
        assertAction(Key(code: 122, characters: "\u{f704}"), .consume)
        // Hide, Quit, Close, and Settings leave the card as it is.
        for (code, characters) in [(4, "h"), (12, "q"), (13, "w"), (43, ",")] {
            assertAction(
                Key(code: UInt16(code), characters: characters, modifiers: .command), .native)
        }
    }

    func testKeysTypedBeforeTheFieldIsReadyAreKept() {
        XCTAssertEqual(
            command(.letter, focus: nil, isPending: true), .snippetCardKey(.typeAhead("a")))
        XCTAssertEqual(command(.q, focus: nil, isPending: true), .snippetCardKey(.typeAhead("q")))
        XCTAssertEqual(command(.delete, focus: nil, isPending: true), .snippetCardKey(.deleteAhead))
        XCTAssertEqual(command(.enter, focus: nil, isPending: true), .snippetCardKey(.pressReturn))
        XCTAssertEqual(command(.left, focus: nil, isPending: true), .snippetCardKey(.consume))
        XCTAssertEqual(
            command(.letter.with(.command), focus: nil, isPending: true),
            .snippetCardKey(.consume))
    }

    func testACompositionGetsEveryKey() {
        for key in [Key.enter, .tab, .escape, .letter] {
            XCTAssertNil(command(key, focus: .trigger, hasMarkedText: true))
            XCTAssertNil(command(key, focus: .text, hasMarkedText: true))
        }
        // The draft's own composition is not the card's.
        XCTAssertEqual(
            command(.enter, focus: nil, hasMarkedText: true), .snippetCardKey(.pressReturn))
    }

    func testControlTabStillSwitchesPanels() {
        XCTAssertEqual(command(.tab.with(.control), focus: .trigger), .switchPanel)
    }

    func testControlGThenTOpensTheCard() {
        func command(_ key: Key) -> CaptureKeyCommand? {
            router.command(
                for: event(key), context: CaptureKeyRoutingContext(editorLeaderPending: true))
        }
        XCTAssertEqual(command(Key(code: 17, characters: "t")), .openSnippetCard)
        XCTAssertEqual(
            command(Key(code: 17, characters: "T", modifiers: .shift)), .openSnippetCard)
        XCTAssertEqual(
            command(Key(code: 17, characters: "\u{14}", modifiers: .control)), .openSnippetCard)
        XCTAssertEqual(
            command(Key(code: 17, characters: "\u{14}", modifiers: [.control, .capsLock])),
            .openSnippetCard)
        // Control is not optional for the other keys.
        XCTAssertEqual(
            command(Key(code: 1, characters: "\u{13}", modifiers: .control)),
            .rejectEditorLeaderKey)
    }
}
