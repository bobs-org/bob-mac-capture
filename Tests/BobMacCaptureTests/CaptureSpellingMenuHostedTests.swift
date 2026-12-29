import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Right-click and Control-click spelling context menus over the live draft editor.
@MainActor
final class CaptureSpellingMenuHostedTests: CaptureSpellingHostedTestCase {
    private func withSample(
        _ body: (CapturePanelModel, LiveCapturePanel, CaptureParseResponse) async throws -> Void
    ) async throws {
        checker.typos["abuot"] = ["about", "abbot", "abut", "abide"]
        let model = try await quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let sample = try parse("sample")
        try await type(sample.input, into: live, model)
        try await draw(sample, typos: dot("teh"), dot("abuot"), in: live, model)
        try await body(model, live, sample)
    }

    /// Window-coordinate midpoint of `substring` inside `editor`.
    private func point(
        for substring: String, in editor: NSTextView, line: UInt = #line
    ) throws -> NSPoint {
        let range = (editor.string as NSString).range(of: substring)
        XCTAssertNotEqual(range.location, NSNotFound, "missing \(substring)", line: line)
        let origin = editor.textContainerOrigin
        if let layoutManager = editor.textLayoutManager {
            layoutManager.ensureLayout(for: layoutManager.documentRange)
            let start = layoutManager.documentRange.location
            let lower = try XCTUnwrap(
                layoutManager.location(start, offsetBy: range.location), line: line)
            let upper = try XCTUnwrap(
                layoutManager.location(start, offsetBy: NSMaxRange(range)), line: line)
            let textRange = try XCTUnwrap(NSTextRange(location: lower, end: upper), line: line)
            var found: NSPoint?
            layoutManager.enumerateTextSegments(
                in: textRange, type: .standard, options: []
            ) { _, rect, _, _ in
                found = NSPoint(x: rect.midX + origin.x, y: rect.midY + origin.y)
                return false
            }
            let viewPoint = try XCTUnwrap(found, "no text segment for \(substring)", line: line)
            return editor.convert(viewPoint, to: nil)
        }
        let layoutManager = try XCTUnwrap(editor.layoutManager, line: line)
        let container = try XCTUnwrap(editor.textContainer, line: line)
        layoutManager.ensureLayout(for: container)
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: range, actualCharacterRange: nil)
        let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
        let viewPoint = NSPoint(x: rect.midX + origin.x, y: rect.midY + origin.y)
        return editor.convert(viewPoint, to: nil)
    }

    private func clickEvent(
        _ type: NSEvent.EventType,
        at windowPoint: NSPoint,
        modifiers: NSEvent.ModifierFlags = [],
        in live: LiveCapturePanel,
        line: UInt = #line
    ) throws -> NSEvent {
        let windowNumber = try XCTUnwrap(live.editor.window?.windowNumber, line: line)
        return try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: windowPoint, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1),
            line: line)
    }

    /// Sends `event` through the panel's mouse monitor while capturing any context
    /// menu instead of entering AppKit's modal menu-tracking loop.
    private func dispatch(
        _ event: NSEvent, in live: LiveCapturePanel
    ) -> (returned: NSEvent?, menu: NSMenu?) {
        var captured: NSMenu?
        live.controller.popUpSpellingContextMenu = { menu, _, _ in
            captured = menu
        }
        let returned = live.controller.handleMonitoredEvent(event)
        return (returned, captured)
    }

    private func nativeSpellingMenu(
        fixes: [String],
        includeNoGuesses: Bool = false,
        includeIgnore: Bool = true,
        includeLearn: Bool = true
    ) -> NSMenu {
        let menu = NSMenu()
        if !fixes.isEmpty {
            for fix in fixes {
                menu.addItem(
                    NSMenuItem(
                        title: fix, action: CaptureSpellingContextMenu.nativeFixAction,
                        keyEquivalent: ""))
            }
            menu.addItem(.separator())
        } else if includeNoGuesses {
            let item = NSMenuItem(title: "No Guesses Found", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            menu.addItem(.separator())
        }
        if includeIgnore {
            menu.addItem(
                NSMenuItem(
                    title: "Ignore Spelling",
                    action: CaptureSpellingContextMenu.nativeIgnoreAction, keyEquivalent: ""))
        }
        if includeLearn {
            menu.addItem(
                NSMenuItem(
                    title: CaptureSpellingContextMenu.learnTitle,
                    action: CaptureSpellingContextMenu.nativeLearnAction, keyEquivalent: ""))
        }
        if includeIgnore || includeLearn {
            menu.addItem(.separator())
        }
        menu.addItem(NSMenuItem(title: "Look Up", action: nil, keyEquivalent: ""))
        menu.addItem(
            NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: ""))
        return menu
    }

    private func visibleTitles(_ menu: NSMenu) -> [String] {
        menu.items.map { $0.isSeparatorItem ? "---" : $0.title }
    }

    // MARK: - Marked word

    func testRightClickOnMarkedWordOffersFixesAndLearnWithoutReplacingDelegate() async throws {
        try await withSample { model, live, sample in
            let originalDelegate = try XCTUnwrap(live.editor.delegate)
            live.editor.setSelectedRange(NSRange(location: 31, length: 0))
            try await waitUntil("the caret") { model.collapsedSelectionUTF8Offset() == 31 }

            let click = try clickEvent(
                .rightMouseDown, at: try point(for: "abuot", in: live.editor), in: live)
            let result = dispatch(click, in: live)
            XCTAssertNil(result.returned, "a marked word consumes the right-click")
            XCTAssertTrue(
                live.editor.delegate === originalDelegate,
                "SwiftUI's text view delegate must never be replaced")

            let menu = try XCTUnwrap(result.menu)
            let titles = menu.items.map(\.title)
            let learnIndex = try XCTUnwrap(
                menu.items.firstIndex { $0.title == CaptureSpellingContextMenu.learnTitle })
            let copyIndex = try XCTUnwrap(
                menu.items.firstIndex { $0.action == #selector(NSText.copy(_:)) })
            XCTAssertLessThan(learnIndex, copyIndex, "Learn stays above the standard menu")
            XCTAssertEqual(
                titles.filter { $0 == CaptureSpellingContextMenu.learnTitle }.count, 1)
            for fix in ["about", "abbot", "abut"] {
                let index = try XCTUnwrap(
                    menu.items.firstIndex { $0.title == fix }, "missing fix \(fix)")
                XCTAssertLessThan(index, learnIndex)
                XCTAssertEqual(
                    titles.filter { $0 == fix }.count, 1, "never list \(fix) twice")
            }

            let abutIndex = try XCTUnwrap(menu.items.firstIndex { $0.title == "abut" })
            menu.performActionForItem(at: abutIndex)
            let fixed = sample.input.replacingOccurrences(of: "abuot", with: "abut")
            XCTAssertEqual(live.editor.string, fixed)
            XCTAssertEqual(model.plainDraft, fixed)
            XCTAssertEqual(
                live.editor.selectedRange(), NSRange(location: 30, length: 0),
                "the caret shifts by the fix length just like the strip")

            try await Task.sleep(nanoseconds: 50_000_000)
            live.editor.undoManager?.undo()
            XCTAssertEqual(live.editor.string, sample.input)
            XCTAssertEqual(
                live.editor.selectedRange(), NSRange(location: 31, length: 0),
                "one undo restores both text and caret")
            try await waitUntil("the undone draft") { model.plainDraft == sample.input }
        }
    }

    func testControlClickOffersFixesAndLearnClearsTheMarkAtOnce() async throws {
        try await withSample { model, live, sample in
            live.editor.setSelectedRange(NSRange(location: 31, length: 0))
            try await waitUntil("the caret") { model.collapsedSelectionUTF8Offset() == 31 }
            let tehPoint = try point(for: "teh", in: live.editor)

            // Ordinary left-click and modified clicks are left untouched.
            let ignoredModifiers: [NSEvent.ModifierFlags] = [
                [],
                [.control, .command],
                [.control, .shift],
            ]
            for modifiers in ignoredModifiers {
                let event = try clickEvent(
                    .leftMouseDown, at: tehPoint, modifiers: modifiers, in: live)
                let result = dispatch(event, in: live)
                XCTAssertTrue(result.returned === event, "modifiers \(modifiers) pass through")
                XCTAssertNil(result.menu)
            }

            let controlClick = try clickEvent(
                .leftMouseDown, at: tehPoint, modifiers: [.control, .capsLock], in: live)
            let result = dispatch(controlClick, in: live)
            XCTAssertNil(result.returned, "Control-click on a marked word consumes the event")
            let menu = try XCTUnwrap(result.menu)
            let theIndex = try XCTUnwrap(menu.items.firstIndex { $0.title == "the" })
            let learnIndex = try XCTUnwrap(
                menu.items.firstIndex { $0.title == CaptureSpellingContextMenu.learnTitle })
            XCTAssertLessThan(theIndex, learnIndex)

            menu.performActionForItem(at: learnIndex)
            XCTAssertNil(checker.typos["teh"])
            XCTAssertEqual(live.editor.string, sample.input)
            XCTAssertEqual(
                live.editor.selectedRange(), NSRange(location: 31, length: 0),
                "Learn restores the caret so the cleared mark paints at once")
            XCTAssertEqual(marked(model), ["abuot"])
            XCTAssertEqual(model.spellingMarkCount, 1)
            try await waitUntil("the cleared dot") {
                DrawnUnderline.all(in: live.editor) == [self.dot("abuot")]
            }

            // Once learned, the word is no longer marked and right-clicks pass through.
            let afterLearn = try clickEvent(.rightMouseDown, at: tehPoint, in: live)
            let afterLearnResult = dispatch(afterLearn, in: live)
            XCTAssertTrue(afterLearnResult.returned === afterLearn)
            XCTAssertNil(afterLearnResult.menu)
        }
    }

    // MARK: - Unmarked words and empty space

    func testUnmarkedWordsEmptySpaceAndDisabledMarksPassEventsThrough() async throws {
        try await withSample { model, live, sample in
            // Good word: unmarked.
            let dentist = try clickEvent(
                .rightMouseDown, at: try point(for: "dentist", in: live.editor), in: live)
            let dentistResult = dispatch(dentist, in: live)
            XCTAssertTrue(dentistResult.returned === dentist)
            XCTAssertNil(dentistResult.menu)

            // Empty space past the end of the text.
            let endPoint = try point(for: "crown", in: live.editor)
            let pastEnd = try clickEvent(
                .rightMouseDown, at: NSPoint(x: endPoint.x + 120, y: endPoint.y), in: live)
            let pastEndResult = dispatch(pastEnd, in: live)
            XCTAssertTrue(pastEndResult.returned === pastEnd)
            XCTAssertNil(pastEndResult.menu)

            // Word at the caret has no dot and passes through.
            live.editor.setSelectedRange(NSRange(location: 5, length: 0))
            try await waitUntil("the caret") { model.collapsedSelectionUTF8Offset() == 5 }
            try await draw(sample, typos: dot("abuot"), in: live, model)
            let tehAtCaret = try clickEvent(
                .rightMouseDown, at: try point(for: "teh", in: live.editor), in: live)
            let tehResult = dispatch(tehAtCaret, in: live)
            XCTAssertTrue(tehResult.returned === tehAtCaret)
            XCTAssertNil(tehResult.menu)

            // Setting off erases marks, so right-click passes through.
            model.spellingEnabled = false
            let disabled = try clickEvent(
                .rightMouseDown, at: try point(for: "abuot", in: live.editor), in: live)
            let disabledResult = dispatch(disabled, in: live)
            XCTAssertTrue(disabledResult.returned === disabled)
            XCTAssertNil(disabledResult.menu)
        }
    }

    func testAnAlreadyUnderlinedWordIsNotMarkedAndPassesThrough() async throws {
        let model = try await quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let sample = try parse("sample") {
            $0["spans"] = [["start": 16, "end": 21, "kind": "ref_url"]]
        }
        try await type(sample.input, into: live, model)
        try await draw(sample, typos: dot("teh"), in: live, model)

        let click = try clickEvent(
            .rightMouseDown, at: try point(for: "abuot", in: live.editor), in: live)
        let result = dispatch(click, in: live)
        XCTAssertTrue(result.returned === click)
        XCTAssertNil(result.menu)
    }

    // MARK: - Menus that already have fixes

    func testAMenuThatAlreadyHasFixesNeverDuplicatesThemAndUsesTheStripPath() async throws {
        try await withSample { model, live, sample in
            live.editor.setSelectedRange(NSRange(location: 31, length: 0))
            try await waitUntil("the caret") { model.collapsedSelectionUTF8Offset() == 31 }
            let abuotPoint = try point(for: "abuot", in: live.editor)

            // All fixes and Learn are already in the menu.
            live.controller.spellingContextMenuProvider = { textView, _ in
                textView.setSelectedRange(NSRange(location: 16, length: 5))
                return self.nativeSpellingMenu(fixes: ["about", "abut", "abbot"])
            }
            let click = try clickEvent(.rightMouseDown, at: abuotPoint, in: live)
            let result = dispatch(click, in: live)
            XCTAssertNil(result.returned)
            let menu = try XCTUnwrap(result.menu)
            XCTAssertEqual(
                visibleTitles(menu),
                [
                    "about", "abut", "abbot", "---", "Ignore Spelling", "Learn Spelling", "---",
                    "Look Up", "Copy",
                ])

            // Clicking an already-present fix still runs Capture's single-undo caret path.
            menu.performActionForItem(at: 1)
            XCTAssertEqual(
                live.editor.string, sample.input.replacingOccurrences(of: "abuot", with: "abut"))
            XCTAssertEqual(live.editor.selectedRange(), NSRange(location: 30, length: 0))
            try await Task.sleep(nanoseconds: 50_000_000)
            live.editor.undoManager?.undo()
            XCTAssertEqual(live.editor.string, sample.input)
            XCTAssertEqual(live.editor.selectedRange(), NSRange(location: 31, length: 0))
            try await waitUntil("the undone draft") { model.plainDraft == sample.input }

            // Re-open with the same native menu and verify its Learn item is rewired too.
            try await draw(sample, typos: dot("teh"), dot("abuot"), in: live, model)
            let learnMenu = try XCTUnwrap(
                dispatch(try clickEvent(.rightMouseDown, at: abuotPoint, in: live), in: live).menu)
            learnMenu.performActionForItem(at: 5)
            XCTAssertNil(checker.typos["abuot"])
            XCTAssertEqual(live.editor.selectedRange(), NSRange(location: 31, length: 0))
            XCTAssertEqual(marked(model), ["teh"])
            XCTAssertEqual(model.spellingMarkCount, 1)
            try await waitUntil("the cleared dot") {
                DrawnUnderline.all(in: live.editor) == [self.dot("teh")]
            }
        }
    }

    func testPartialNativeMenusAddOnlyMissingFixesAndLearn() async throws {
        try await withSample { _, live, _ in
            let abuotPoint = try point(for: "abuot", in: live.editor)

            // Subset of fixes and no Learn.
            live.controller.spellingContextMenuProvider = { _, _ in
                self.nativeSpellingMenu(
                    fixes: ["about", "abut"], includeIgnore: false, includeLearn: false)
            }
            let partial = try XCTUnwrap(
                dispatch(try clickEvent(.rightMouseDown, at: abuotPoint, in: live), in: live).menu)
            XCTAssertEqual(
                visibleTitles(partial),
                ["about", "abut", "abbot", "---", "Learn Spelling", "---", "Look Up", "Copy"])

            // Native "No Guesses Found" is replaced when our checker has fixes.
            live.controller.spellingContextMenuProvider = { _, _ in
                self.nativeSpellingMenu(fixes: [], includeNoGuesses: true)
            }
            let noGuesses = try XCTUnwrap(
                dispatch(try clickEvent(.rightMouseDown, at: abuotPoint, in: live), in: live).menu)
            XCTAssertEqual(
                visibleTitles(noGuesses),
                [
                    "about", "abbot", "abut", "---", "Ignore Spelling", "Learn Spelling", "---",
                    "Look Up", "Copy",
                ])

            // A fix named "Copy" is not confused with the standard Copy command below.
            checker.typos["abuot"] = ["Copy", "Coy"]
            live.controller.spellingContextMenuProvider = { _, _ in
                self.nativeSpellingMenu(fixes: [], includeIgnore: false, includeLearn: false)
            }
            let copyCollision = try XCTUnwrap(
                dispatch(try clickEvent(.rightMouseDown, at: abuotPoint, in: live), in: live).menu)
            XCTAssertEqual(
                visibleTitles(copyCollision),
                ["Copy", "Coy", "---", "Learn Spelling", "---", "Look Up", "Copy"])

            // Without suggestions, Learn goes directly at the top with no leading separator.
            checker.typos["abuot"] = []
            let noSuggestions = try XCTUnwrap(
                dispatch(try clickEvent(.rightMouseDown, at: abuotPoint, in: live), in: live).menu)
            XCTAssertEqual(
                visibleTitles(noSuggestions),
                ["Learn Spelling", "---", "Look Up", "Copy"])
        }
    }

    func testAugmentHandlesEmptyMenusAndIgnoreOnlyMenus() {
        var chosenFix: String?
        var learned = 0

        let emptyWithFixes = NSMenu()
        CaptureSpellingContextMenu.augment(
            emptyWithFixes, fixes: ["", "about", "about", "abbot"],
            onFix: { chosenFix = $0 }, onLearn: { learned += 1 })
        XCTAssertEqual(visibleTitles(emptyWithFixes), ["about", "abbot", "---", "Learn Spelling"])
        emptyWithFixes.performActionForItem(at: 1)
        XCTAssertEqual(chosenFix, "abbot")
        emptyWithFixes.performActionForItem(at: 3)
        XCTAssertEqual(learned, 1)

        let emptyWithoutFixes = NSMenu()
        CaptureSpellingContextMenu.augment(
            emptyWithoutFixes, fixes: [], onFix: { _ in }, onLearn: { learned += 1 })
        XCTAssertEqual(visibleTitles(emptyWithoutFixes), ["Learn Spelling"])

        let ignoreOnly = nativeSpellingMenu(fixes: [], includeIgnore: true, includeLearn: false)
        CaptureSpellingContextMenu.augment(
            ignoreOnly, fixes: ["about"], onFix: { _ in }, onLearn: { learned += 1 })
        XCTAssertEqual(
            visibleTitles(ignoreOnly),
            ["about", "---", "Ignore Spelling", "Learn Spelling", "---", "Look Up", "Copy"])

        let fixesAndIgnore = nativeSpellingMenu(
            fixes: ["about"], includeIgnore: true, includeLearn: false)
        CaptureSpellingContextMenu.augment(
            fixesAndIgnore, fixes: ["about", "abbot"], onFix: { _ in }, onLearn: { learned += 1 })
        XCTAssertEqual(
            visibleTitles(fixesAndIgnore),
            [
                "about", "abbot", "---", "Ignore Spelling", "Learn Spelling", "---", "Look Up",
                "Copy",
            ])
    }

    // MARK: - Stale draft while menu is open

    func testADraftThatChangedWhileTheMenuWasOpenChangesNothing() async throws {
        try await withSample { model, live, sample in
            let abuotPoint = try point(for: "abuot", in: live.editor)
            live.controller.spellingContextMenuProvider = { _, _ in
                self.nativeSpellingMenu(fixes: [], includeIgnore: false, includeLearn: false)
            }
            let menu = try XCTUnwrap(
                dispatch(try clickEvent(.rightMouseDown, at: abuotPoint, in: live), in: live).menu)

            // Mutate the live draft while the menu is open.
            let end = (live.editor.string as NSString).length
            live.editor.insertText(" now", replacementRange: NSRange(location: end, length: 0))
            let changed = sample.input + " now"
            try await waitUntil("the changed draft") { model.plainDraft == changed }

            let aboutIndex = try XCTUnwrap(menu.items.firstIndex { $0.title == "about" })
            menu.performActionForItem(at: aboutIndex)
            XCTAssertEqual(live.editor.string, changed)
            XCTAssertEqual(model.plainDraft, changed)

            let learnIndex = try XCTUnwrap(
                menu.items.firstIndex { $0.title == CaptureSpellingContextMenu.learnTitle })
            menu.performActionForItem(at: learnIndex)
            XCTAssertNotNil(checker.typos["abuot"], "a stale menu does not learn")
        }
    }

    func testAnEditorAheadOfTheModelLeavesTheDraftAlone() async throws {
        try await withSample { model, live, sample in
            let abuotPoint = try point(for: "abuot", in: live.editor)
            live.controller.spellingContextMenuProvider = { _, _ in
                self.nativeSpellingMenu(fixes: [], includeIgnore: false, includeLearn: false)
            }
            let menu = try XCTUnwrap(
                dispatch(try clickEvent(.rightMouseDown, at: abuotPoint, in: live), in: live).menu)

            let other = "Now " + sample.input
            model.readSaseEditor = {
                .init(
                    text: other, selection: NSRange(location: 0, length: 0), hasMarkedText: false)
            }
            let aboutIndex = try XCTUnwrap(menu.items.firstIndex { $0.title == "about" })
            menu.performActionForItem(at: aboutIndex)
            XCTAssertEqual(live.editor.string, sample.input)
            XCTAssertEqual(model.plainDraft, sample.input)
        }
    }

    // MARK: - Non-focused editor and multi-byte offsets

    func testRightClickWorksAfterEmojiAndWithoutEditorFirstResponder() async throws {
        let model = try await quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let draft = "😀 Ask teh dentist"
        let tehStart = draft.utf8.distance(
            from: draft.startIndex, to: try XCTUnwrap(draft.range(of: "teh")?.lowerBound))
        let reading = CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: CaptureGrammarGate.minimumRevision, input: draft,
            body: draft, mode: "task",
            spelling: CaptureSpelling(words: [tehStart..<(tehStart + 3)]))
        try await type(draft, into: live, model)
        try await draw(reading, typos: dot("teh"), in: live, model)

        let endUTF16 = (draft as NSString).length
        live.editor.setSelectedRange(NSRange(location: endUTF16, length: 0))
        _ = live.editor.window?.makeFirstResponder(nil)

        live.controller.spellingContextMenuProvider = { textView, _ in
            let tehRange = (textView.string as NSString).range(of: "teh")
            textView.setSelectedRange(tehRange)
            return self.nativeSpellingMenu(fixes: [], includeIgnore: false, includeLearn: false)
        }
        let click = try clickEvent(
            .rightMouseDown, at: try point(for: "teh", in: live.editor), in: live)
        let result = dispatch(click, in: live)
        XCTAssertNil(result.returned)
        let menu = try XCTUnwrap(result.menu)
        let theIndex = try XCTUnwrap(menu.items.firstIndex { $0.title == "the" })
        menu.performActionForItem(at: theIndex)

        let fixed = "😀 Ask the dentist"
        XCTAssertEqual(live.editor.string, fixed)
        XCTAssertEqual(model.plainDraft, fixed)
        XCTAssertEqual(live.editor.selectedRange(), NSRange(location: endUTF16, length: 0))

        try await Task.sleep(nanoseconds: 50_000_000)
        live.editor.undoManager?.undo()
        XCTAssertEqual(live.editor.string, draft)
        XCTAssertEqual(live.editor.selectedRange(), NSRange(location: endUTF16, length: 0))
    }
}
