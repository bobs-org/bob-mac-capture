import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Control-G Return through the real panel, its SwiftUI editor, and `fake-bob`.
/// In a marked draft `|` is the caret.
@MainActor
final class CaptureOneItemHostedTests: XCTestCase {
    private let bulk = "Fix one\n\nFix t|wo\n\nFix three"
    private let whole = "Fix one\n\nFix two\n\nFix three"

    @MainActor
    private final class Hosted {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let panel: NSPanel
        let editor: NSTextView
        let stash: CanceledDraftStash
        let recordURL: URL
        var beeps = 0
        var notifications = 0
        /// What VoiceOver heard.
        var spoken: [String] = []

        init(_ extra: [String: String], stashCapacity: Int) async throws {
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures")
            recordURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
            var environment = [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_ONE_ITEM": "1",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
            environment.merge(extra) { $1 }
            stash = CanceledDraftStash(capacity: stashCapacity)
            model = CapturePanelModel(
                processClient: BobProcessClient(
                    executablePath: fixtures.appendingPathComponent("fake-bob").path,
                    environment: environment),
                canceledDraftStash: stash)
            controller = CapturePanelController(model: model)
            panel = controller.makePanelIfNeeded()
            controller.show()
            var found: NSTextView?
            let deadline = Date().addingTimeInterval(5)
            while found == nil, Date() < deadline {
                panel.contentView?.layoutSubtreeIfNeeded()
                found = Self.editor(in: panel.contentView)
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            editor = try XCTUnwrap(found)
            controller.beep = { [weak self] in self?.beeps += 1 }
            model.announceOneItem = { [weak self] in self?.spoken.append($0) }
            // Never open a note in the machine's own Obsidian.
            model.noteOpener = { _, completion in completion(nil) }
            model.captureSuccessNotifier = { [weak self] _, _, _ in self?.notifications += 1 }
        }

        var shown: String {
            (editor.string as NSString)
                .replacingCharacters(in: editor.selectedRange(), with: "|")
        }

        /// The color of `word`'s first letter in the editor.
        func ink(_ word: String) -> Color? {
            let text = model.attributedDraft
            return text.range(of: word).flatMap { text[$0].runs.first?.swiftUI.foregroundColor }
        }

        private var calls: [String] {
            let record = (try? String(contentsOf: recordURL, encoding: .utf8)) ?? ""
            return record.components(separatedBy: "argv=").compactMap {
                $0.components(separatedBy: "\nHOME=").first
            }
        }

        /// The draft of every capture that was more than a preview.
        var writes: [String] {
            calls.filter { $0.hasPrefix("capture --format json") && !$0.contains("--dry-run") }
                .compactMap { call in
                    call.range(of: " -- ").map { String(call[$0.upperBound...]) }
                }
        }
        var splitCount: Int { calls.filter { $0.hasPrefix("capture-split ") }.count }

        /// Bob's next answers of this kind wait until `release`.
        func hold(_ name: String) throws {
            try Data().write(to: recordURL.appendingPathExtension("hold-\(name)"))
        }
        func release(_ name: String) {
            try? FileManager.default.removeItem(
                at: recordURL.appendingPathExtension("hold-\(name)"))
        }

        func place(_ marked: String) async {
            let caret = (marked as NSString).range(of: "|").location
            let draft = marked.replacingOccurrences(of: "|", with: "")
            model.plainDraft = draft
            await wait("the editor shows the draft") { self.editor.string == draft }
            await focus()
            editor.setSelectedRange(NSRange(location: caret, length: 0))
            await wait("Bob read the draft") { self.model.latestParse?.input == draft }
        }

        @discardableResult
        func press(
            _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [],
            _ characters: String = "", isRepeat: Bool = false
        ) -> Bool {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: isRepeat, keyCode: keyCode)!
            return controller.routeKeyDown(event) == nil
        }
        @discardableResult
        func pressControlG(isRepeat: Bool = false) -> Bool {
            press(5, .control, "\u{7}", isRepeat: isRepeat)
        }
        @discardableResult
        func pressReturn(isRepeat: Bool = false) -> Bool {
            press(36, [], "\r", isRepeat: isRepeat)
        }
        @discardableResult
        func pressEscape(isRepeat: Bool = false) -> Bool {
            press(53, [], "\u{1b}", isRepeat: isRepeat)
        }

        /// SwiftUI unlocks the editor a moment after the model does.
        func focus() async {
            await wait("the editor is unlocked") { self.editor.isEditable }
            panel.makeFirstResponder(editor)
        }

        func captureItem() async {
            await focus()
            XCTAssertTrue(pressControlG())
            XCTAssertTrue(pressReturn())
        }

        /// Types into the isolated item, the way AppKit does.
        func append(_ text: String) async {
            await focus()
            let end = (editor.string as NSString).length
            editor.insertText(text, replacementRange: NSRange(location: end, length: 0))
            let edited = editor.string
            await wait("Bob read the edit") {
                self.model.plainDraft == edited && self.model.latestParse?.input == edited
            }
        }

        func wait(
            _ what: String, file: StaticString = #filePath, line: UInt = #line,
            _ condition: () -> Bool
        ) async {
            let deadline = Date().addingTimeInterval(8)
            while !condition() {
                guard Date() < deadline else {
                    return XCTFail(
                        "Timed out: \(what). Shown: \(shown). Status: \(model.statusText)",
                        file: file, line: line)
                }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
        }

        /// The attempt ended, and the editor shows `text`.
        func settled(_ text: String, file: StaticString = #filePath, line: UInt = #line) async {
            await wait("the editor settles on \(text)", file: file, line: line) {
                !self.model.oneItemIsBusy && !self.model.isSubmitting
                    && self.model.plainDraft == text && self.editor.string == text
            }
        }

        func tearDown() {
            for name in ["parse", "preview", "split", "write"] { release(name) }
            model.prepareForDismissal()
            panel.orderOut(nil)
            try? FileManager.default.removeItem(at: recordURL)
        }

        private static func editor(in view: NSView?) -> NSTextView? {
            guard let view else { return nil }
            if let textView = view as? NSTextView, textView.isEditable, !textView.isFieldEditor {
                return textView
            }
            return view.subviews.lazy.compactMap { editor(in: $0) }.first
        }
    }

    private func hosted(_ environment: [String: String] = [:], stashCapacity: Int = 10)
        async throws -> Hosted
    {
        try await Hosted(environment, stashCapacity: stashCapacity)
    }

    private func fixture(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    // MARK: Sending

    func testEachReturnSendsOneItemUntilNoneIsLeft() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        await hosted.place(bulk)

        await hosted.captureItem()
        await hosted.settled("Fix one\n\nFix three")
        XCTAssertEqual(hosted.writes, ["Fix two"])
        XCTAssertEqual(hosted.notifications, 1)
        XCTAssertNil(hosted.model.heldDraft)
        XCTAssertTrue(hosted.controller.isVisible)
        XCTAssertEqual(hosted.model.oneItemStatus?.hasSuffix("· 2 left"), true)
        XCTAssertEqual(
            hosted.spoken, ["Capturing 2 of 3", try XCTUnwrap(hosted.model.oneItemStatus)])
        await hosted.wait("the caret is in the next item") {
            hosted.shown == "Fix one\n\nFix three|"
        }

        // Neither key may bring the sent item back, right away or once SwiftUI is done.
        for pause: UInt64 in [0, 700_000_000] {
            try await Task.sleep(nanoseconds: pause)
            hosted.editor.undoManager?.undo()
            hosted.editor.undoManager?.redo()
            XCTAssertEqual(hosted.editor.string, "Fix one\n\nFix three")
        }

        await hosted.captureItem()
        await hosted.settled("Fix one")
        XCTAssertEqual(hosted.writes, ["Fix two", "Fix three"])
        XCTAssertEqual(hosted.model.oneItemStatus?.hasSuffix("· 1 left"), true)

        await hosted.captureItem()
        await hosted.settled("")
        XCTAssertEqual(hosted.writes, ["Fix two", "Fix three", "Fix one"])
        XCTAssertEqual(hosted.notifications, 3)
        XCTAssertFalse(hosted.controller.isVisible)
    }

    func testTheRestKeepsTheSentItemsPickedMachine() async throws {
        let write = #"""
            {"ok":true,"dry_run":false,"routed":true,"route_label":"dev.md",
             "relative_target":"dev.md","target":"/tmp/bob/dev.md","text":"Fix two",
             "task_line":"- [ ] Fix two","kind":"task","created":"2027-01-01",
             "placement":"append","machine":"apollo","machine_pick":{"source":"auto",
               "reason":"room","hue":"orange","summary":"auto · 40% free"}}
            """#
        let hosted = try await hosted(["FAKE_BOB_CAPTURE_WRITE_STDOUT": write])
        defer { hosted.tearDown() }
        await hosted.place(bulk)

        await hosted.captureItem()
        await hosted.settled("Fix one\n\nFix three")
        let status = "Captured → dev.md · runs on apollo · auto · 40% free · 2 left"
        XCTAssertEqual(hosted.model.oneItemStatus, status)
        XCTAssertEqual(hosted.spoken, ["Capturing 2 of 3", status])
    }

    func testABulletIsSentWithItsSharedRoute() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        await hosted.place("@cash\n- a\n- b|\n- c")

        await hosted.captureItem()
        await hosted.settled("@cash\n- a\n- c")
        XCTAssertEqual(hosted.writes, ["@cash\n- b"])
    }

    func testASavedTemplateKeepsItsLinkWhileRowsRemain() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        let rest = "Buy {0} %t\n- soon\n\nmilk\ntea"
        await hosted.place("Buy {0} %t\n- soon\n\nmilk\ne|ggs\ntea")
        hosted.model.templateOrigin = "saved-template-id"

        await hosted.captureItem()
        await hosted.settled(rest)
        await hosted.wait("Bob read the rest") {
            hosted.model.latestParse?.input == rest
        }
        await hosted.wait("the caret is in the next row") {
            hosted.shown == rest + "|"
        }
        XCTAssertEqual(hosted.writes, ["Buy {0} %t\n- soon\n\neggs"])
        XCTAssertNotNil(hosted.model.latestParse?.template)
        XCTAssertEqual(hosted.model.templateOrigin, "saved-template-id")
        XCTAssertTrue(hosted.controller.isVisible)

        let last = "Buy {0} %t\n- soon\n\nmilk"
        await hosted.captureItem()
        await hosted.settled(last)
        await hosted.wait("Bob read the last row") {
            hosted.model.latestParse?.input == last
        }
        await hosted.wait("the caret is in the last row") {
            hosted.shown == last + "|"
        }
        XCTAssertEqual(
            hosted.writes, ["Buy {0} %t\n- soon\n\neggs", "Buy {0} %t\n- soon\n\ntea"])
        XCTAssertNotNil(hosted.model.latestParse?.template)
        XCTAssertEqual(hosted.model.templateOrigin, "saved-template-id")

        await hosted.captureItem()
        await hosted.settled("")
        XCTAssertEqual(
            hosted.writes,
            [
                "Buy {0} %t\n- soon\n\neggs",
                "Buy {0} %t\n- soon\n\ntea",
                "Buy {0} %t\n- soon\n\nmilk",
            ]
        )
        XCTAssertNil(hosted.model.templateOrigin)
        XCTAssertFalse(hosted.controller.isVisible)
    }

    func testHeldKeysAskOnceAndSendOnce() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        await hosted.place(bulk)
        try hosted.hold("split")

        hosted.pressControlG()
        for _ in 0..<3 { XCTAssertTrue(hosted.pressControlG(isRepeat: true)) }
        XCTAssertTrue(hosted.pressReturn())
        for _ in 0..<3 { XCTAssertTrue(hosted.pressReturn(isRepeat: true)) }
        XCTAssertEqual(hosted.model.oneItemPhase, .splitting)
        XCTAssertTrue(hosted.model.editorInputLocked)
        XCTAssertEqual(hosted.writes, [])

        hosted.release("split")
        await hosted.settled("Fix one\n\nFix three")
        XCTAssertTrue(hosted.pressReturn(isRepeat: true))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(hosted.writes, ["Fix two"])
        XCTAssertEqual(hosted.splitCount, 1)
        XCTAssertFalse(hosted.model.editorInputLocked)
    }

    // MARK: The spotlight

    func testControlGLightsTheItemUntilTheNextKeyOrCaretMove() async throws {
        let hosted = try await hosted(["FAKE_BOB_ONE_ITEM_SPANS": "1"])
        defer { hosted.tearDown() }
        let marked = "Fix one @home\n\nFix t|wo @work\n\nFix three"
        await hosted.place(marked)
        await hosted.wait("the route is colored") { hosted.ink("@work") != nil }
        let route = hosted.ink("@work")
        let dimmed = CaptureEditorSpotlight.dimmedInk
        XCTAssertEqual(hosted.ink("@home"), route)

        hosted.pressControlG()
        await hosted.wait("the others dim") { hosted.ink("one") == dimmed }
        XCTAssertEqual(hosted.ink("@home"), dimmed)
        XCTAssertEqual(hosted.ink("three"), dimmed)
        XCTAssertNil(hosted.ink("two"))
        XCTAssertEqual(hosted.ink("@work"), route)
        XCTAssertTrue(hosted.model.editorLeaderHint.contains("⏎ capture 2 of 3"))
        hosted.pressControlG(isRepeat: true)
        XCTAssertEqual(hosted.ink("one"), dimmed)
        XCTAssertTrue(hosted.model.editorLeaderHint.contains("⏎ capture 2 of 3"))
        XCTAssertEqual(hosted.shown, marked)

        hosted.pressEscape()
        XCTAssertNil(hosted.ink("one"))
        XCTAssertEqual(hosted.ink("@home"), route)

        hosted.pressControlG()
        await hosted.wait("the others dim again") { hosted.ink("one") == dimmed }
        hosted.editor.setSelectedRange(NSRange(location: 0, length: 0))
        // The editor can report the old colors a moment before the footer lets go.
        await hosted.wait("the colors and the footer are back") {
            hosted.ink("@home") == route && !hosted.model.editorLeaderHint.contains("of 3")
        }
        XCTAssertNil(hosted.ink("three"))
        XCTAssertTrue(hosted.pressReturn())
        XCTAssertEqual(hosted.beeps, 1)
        XCTAssertEqual(hosted.writes, [])
    }

    func testOneItemAloneGetsNoSpotlight() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        await hosted.place("Fix t|wo")
        hosted.pressControlG()
        await hosted.wait("Bob is asked") { hosted.splitCount == 1 }
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertNil(hosted.ink("Fix"))
        XCTAssertEqual(
            hosted.model.editorLeaderHint, CaptureOneItemText.leaderHint(canSend: true))
    }

    func testARefusedItemIsNamedAndNothingMoves() async throws {
        let hosted = try await refusedItem(bulk, range: 9..<16)
        defer { hosted.tearDown() }
        XCTAssertNil(hosted.ink("two"))
        XCTAssertEqual(hosted.ink("three"), CaptureEditorSpotlight.dimmedInk)
        XCTAssertTrue(hosted.pressReturn())
        XCTAssertNil(hosted.model.stillPicture)
        await hosted.settled(whole)
        XCTAssertNil(hosted.ink("three"))
        XCTAssertEqual(hosted.model.oneItemStatus, "Capture both together.")
    }

    /// Control-G on an item that Bob will not send alone.
    private func refusedItem(_ draft: String, range: Range<Int>) async throws -> Hosted {
        let item =
            #"{"index":2,"range":{"start":\#(range.lowerBound),"end":\#(range.upperBound)}}"#
        let hosted = try await hosted([
            "FAKE_BOB_ONE_ITEM_SPANS": "1",
            "FAKE_BOB_SPLIT_REFUSAL": "Capture both together.",
            "FAKE_BOB_SPLIT_REFUSAL_COUNT": "3",
            "FAKE_BOB_SPLIT_REFUSAL_ITEM": item,
        ])
        await hosted.place(draft)
        hosted.pressControlG()
        await hosted.wait("Bob refuses") {
            hosted.model.editorLeaderHint.contains("⏎ can’t send 2 of 3 alone")
        }
        return hosted
    }

    // MARK: The still picture

    func testThePanelHoldsStillWhileOneItemIsSent() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        await hosted.place(bulk)
        await hosted.wait("the preview shows") { hosted.model.previewHasContent }
        try await Task.sleep(nanoseconds: 500_000_000)
        let frame = hosted.panel.frame
        try hosted.hold("write")

        await hosted.captureItem()
        let picture = try XCTUnwrap(hosted.model.stillPicture)
        XCTAssertEqual(
            picture.image.size.width, frame.width - 2 * CapturePanelLayout.rootPadding,
            accuracy: 1)
        XCTAssertGreaterThan(picture.height, 60)
        await hosted.wait("Bob is writing") { hosted.writes == ["Fix two"] }
        for _ in 0..<10 {
            XCTAssertEqual(hosted.panel.frame, frame)
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNotNil(hosted.model.stillPicture)

        hosted.release("write")
        await hosted.settled("Fix one\n\nFix three")
        await hosted.wait("the live panel is back") { hosted.model.stillPicture == nil }
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(hosted.panel.frame.maxY, frame.maxY, accuracy: 0.5)
        XCTAssertNotEqual(hosted.panel.frame.height, frame.height)
        XCTAssertTrue(hosted.panel.firstResponder === hosted.editor)
    }

    func testHidingDropsThePicture() async throws {
        let hosted = try await writeInFlight()
        defer { hosted.tearDown() }
        XCTAssertNotNil(hosted.model.stillPicture)
        hosted.model.panelDismisser()
        XCTAssertNil(hosted.model.stillPicture)
        hosted.release("write")
        await hosted.settled("Fix one\n\nFix three")
    }

    func testWaitingWordsAreShort() {
        XCTAssertEqual(CaptureWaitingRow.firstWords(of: "\n- Buy milk\n- oat"), "Buy milk")
        XCTAssertNil(CaptureWaitingRow.firstWords(of: " \n"))
        XCTAssertEqual(
            CaptureWaitingRow.firstWords(of: "Call the bank about the missing wire transfer"),
            "Call the bank about the missing…")
    }

    // MARK: The Edit menu

    func testCaptureThisItemWorksLikeTheKeys() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        let delegate = AppDelegate()
        delegate.panelModel = hosted.model
        delegate.panelController = hosted.controller
        defer {
            delegate.panelModel = nil
            delegate.panelController = nil
        }
        let menu = try XCTUnwrap(AppDelegate.makeMainMenu().items[1].submenu)
        let item = try XCTUnwrap(menu.items.first { $0.title == "Capture This Item" })
        XCTAssertFalse(delegate.validateMenuItem(item), "an empty draft")

        await hosted.place(bulk)
        XCTAssertTrue(delegate.validateMenuItem(item))
        hosted.editor.setSelectedRange(NSRange(location: 0, length: 3))
        XCTAssertFalse(delegate.validateMenuItem(item), "a selected range")
        hosted.editor.setSelectedRange(NSRange(location: 14, length: 0))
        delegate.captureThisItem(nil)
        XCTAssertFalse(delegate.validateMenuItem(item), "one is on its way")
        await hosted.settled("Fix one\n\nFix three")
        XCTAssertEqual(hosted.writes, ["Fix two"])
        XCTAssertEqual(hosted.splitCount, 1)
    }

    // MARK: Pictures for review

    /// The whole panel at both widths, in light and dark, and once in high contrast.
    func testRenderOneItemStatesToPNG() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["BOB_MAC_CAPTURE_RENDER_DIR"], !path.isEmpty else {
            throw XCTSkip("Set BOB_MAC_CAPTURE_RENDER_DIR to render the one-item images.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let item = "Call the bank about the wire @cash %p1\n- ask for the reference number"
        let draft =
            "Buy milk @errands\n\n"
            + item.replacingOccurrences(of: "bank", with: "bank|") + "\n\nFix the bike @+"

        let spotlight = try await hosted(["FAKE_BOB_ONE_ITEM_SPANS": "1"])
        defer { spotlight.tearDown() }
        await spotlight.place(draft)
        spotlight.pressControlG()
        await spotlight.wait("the others dim") {
            spotlight.ink("milk") == CaptureEditorSpotlight.dimmedInk
        }
        try await render(spotlight, "spotlight", to: directory, contrast: true)

        let refusal = try await refusedItem(draft, range: 19..<(19 + item.utf8.count))
        defer { refusal.tearDown() }
        try await render(refusal, "refusal", to: directory)

        let waiting = try await hosted([
            "FAKE_BOB_ONE_ITEM_SPANS": "1",
            "FAKE_BOB_ONE_ITEM_DRY_RUN_DRAFT": item,
            "FAKE_BOB_ONE_ITEM_DRY_RUN": try fixture("pomodoro-start-override-restart.json"),
        ])
        defer { waiting.tearDown() }
        await waiting.place(draft)
        try await Task.sleep(nanoseconds: 500_000_000)
        try await render(waiting, "before", to: directory)
        try waiting.hold("parse")
        await waiting.captureItem()
        await waiting.wait("the item is alone") { waiting.model.plainDraft == item }
        XCTAssertNotNil(waiting.model.stillPicture)
        try await render(waiting, "still-picture", to: directory, resizing: false)
        waiting.release("parse")
        await waiting.settled(item)
        await waiting.wait("the picture is gone") { waiting.model.stillPicture == nil }
        try await render(waiting, "waiting", to: directory)
    }

    private func render(
        _ hosted: Hosted, _ name: String, to directory: URL, contrast: Bool = false,
        resizing: Bool = true
    ) async throws {
        var looks: [(NSAppearance.Name, String)] = [(.aqua, "light"), (.darkAqua, "dark")]
        if contrast { looks.append((.accessibilityHighContrastAqua, "contrast-light")) }
        // A still picture cannot change with the panel, so it is drawn only as it was taken.
        for (appearance, look) in resizing ? looks : [(.darkAqua, "dark")] {
            for width: CGFloat in resizing ? [760, 620] : [620] {
                if resizing {
                    hosted.panel.appearance = NSAppearance(named: appearance)
                    var frame = hosted.panel.frame
                    frame.size.width = width
                    hosted.panel.setFrame(frame, display: true)
                }
                try await Task.sleep(nanoseconds: 400_000_000)
                let content = try XCTUnwrap(hosted.panel.contentView)
                let bitmap = try XCTUnwrap(
                    content.bitmapImageRepForCachingDisplay(in: content.bounds))
                let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                hosted.panel.effectiveAppearance.performAsCurrentDrawingAppearance {
                    NSColor.windowBackgroundColor.setFill()
                    content.bounds.fill()
                }
                NSGraphicsContext.restoreGraphicsState()
                content.cacheDisplay(in: content.bounds, to: bitmap)
                let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                let file = "one-item-\(name)-\(Int(width))-\(look)"
                try png.write(to: directory.appendingPathComponent("\(file).png"))
            }
        }
    }

    // MARK: Sending nothing

    func testAMovedCaretMakesReturnBeep() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        await hosted.place(bulk)

        hosted.pressControlG()
        hosted.editor.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(hosted.pressReturn())
        XCTAssertTrue(hosted.pressReturn(isRepeat: true))
        XCTAssertEqual(hosted.beeps, 1)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(hosted.writes, [])
        XCTAssertEqual(hosted.shown, "|" + whole)
        XCTAssertFalse(hosted.model.editorInputLocked)
    }

    func testADraftThatChangesUnderTheSplitIsNotSent() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        await hosted.place(bulk)
        try hosted.hold("split")

        await hosted.captureItem()
        hosted.model.plainDraft = "Fix four"
        hosted.release("split")
        await hosted.settled("Fix four")
        XCTAssertEqual(hosted.model.oneItemStatus, CaptureOneItemText.draftChanged)
        XCTAssertEqual(hosted.writes, [])
    }

    func testRefusalsKeepTheWholeDraftAndSayWhy() async throws {
        for (environment, message) in [
            (["FAKE_BOB_SPLIT_REFUSAL": "Capture both together."], "Capture both together."),
            (["FAKE_BOB_SPLIT_UNSUPPORTED": "1"], "Update bob to capture one item with ⌃G ⏎"),
        ] {
            let hosted = try await hosted(environment)
            defer { hosted.tearDown() }
            await hosted.place(bulk)
            await hosted.captureItem()
            await hosted.settled(whole)
            XCTAssertEqual(hosted.model.oneItemStatus, message)
            XCTAssertFalse(hosted.model.editorInputLocked)

            await hosted.focus()
            hosted.editor.setSelectedRange(NSRange(location: 0, length: 7))
            hosted.pressControlG()
            XCTAssertTrue(hosted.pressReturn())
            XCTAssertEqual(hosted.model.oneItemStatus, CaptureOneItemText.needsCaret)
            XCTAssertEqual(hosted.writes, [])
        }
    }

    func testEscapeStopsTheAttemptAndKeepsThePanelOpen() async throws {
        let hosted = try await hosted()
        defer { hosted.tearDown() }
        await hosted.place(bulk)

        // While Bob picks out the item.
        try hosted.hold("split")
        await hosted.captureItem()
        XCTAssertTrue(hosted.pressEscape())
        XCTAssertTrue(hosted.pressEscape(isRepeat: true))
        XCTAssertEqual(hosted.model.statusText, CaptureOneItemText.canceled)
        hosted.release("split")
        await hosted.settled(whole)

        // While Bob reads the item on its own.
        try hosted.hold("parse")
        await hosted.captureItem()
        await hosted.wait("the item is alone") { hosted.model.plainDraft == "Fix two" }
        XCTAssertTrue(hosted.pressEscape())
        XCTAssertTrue(hosted.pressEscape(isRepeat: true))
        hosted.release("parse")
        await hosted.settled(whole)
        await hosted.wait("the caret is back") { hosted.shown == self.bulk }

        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(hosted.writes, [])
        XCTAssertNil(hosted.model.heldDraft)
        XCTAssertTrue(hosted.controller.isVisible)
    }

    // MARK: The item alone

    /// The item's own preview warns of an override that the bulk preview did not show.
    private func overrideStop(stashCapacity: Int = 10, _ extra: [String: String] = [:])
        async throws -> Hosted
    {
        let environment = [
            "FAKE_BOB_ONE_ITEM_DRY_RUN_DRAFT": "Fix two",
            "FAKE_BOB_ONE_ITEM_DRY_RUN": try fixture("pomodoro-start-override-restart.json"),
        ]
        let hosted = try await hosted(
            environment.merging(extra) { $1 }, stashCapacity: stashCapacity)
        await hosted.place(bulk)
        await hosted.captureItem()
        await hosted.settled("Fix two")
        XCTAssertEqual(hosted.writes, [])
        XCTAssertEqual(hosted.model.heldDraft?.rest.count, 2)
        XCTAssertFalse(hosted.model.editorInputLocked)
        await hosted.focus()
        return hosted
    }

    func testAnUnseenOverrideWaitsForAnotherReturn() async throws {
        let hosted = try await overrideStop()
        defer { hosted.tearDown() }
        XCTAssertTrue(hosted.model.statusText.contains("review the override"))
        XCTAssertEqual(
            hosted.model.waitingRow,
            CaptureWaitingRow(count: 2, words: ["Fix one", "Fix three"], escapeRejoins: true))
        XCTAssertEqual(hosted.spoken.last?.contains("review the override"), true)
        XCTAssertEqual(hosted.spoken.last?.hasSuffix(". 2 more waiting"), true)

        await hosted.focus()
        hosted.pressReturn()
        await hosted.settled("Fix one\n\nFix three")
        XCTAssertEqual(hosted.writes, ["Fix two"])
        XCTAssertTrue(hosted.controller.isVisible)
    }

    func testAnEditedItemGoesBackBetweenTheOthers() async throws {
        let hosted = try await overrideStop()
        defer { hosted.tearDown() }
        await hosted.append(" again")

        hosted.pressEscape()
        await hosted.settled("Fix one\n\nFix two again\n\nFix three")
        XCTAssertNil(hosted.model.heldDraft)
        XCTAssertEqual(hosted.writes, [])
    }

    func testAnItemThatBecameTwoStaysAloneUntilReverted() async throws {
        let hosted = try await overrideStop()
        defer { hosted.tearDown() }
        await hosted.append("\n\nFix more")

        hosted.pressReturn()
        await hosted.wait("the item is refused") {
            hosted.model.oneItemStatus == CaptureOneItemText.becameSeveral(2)
        }
        hosted.pressEscape()
        await hosted.wait("Bob cannot fit it back") { hosted.model.oneItemCanRevert }
        XCTAssertEqual(hosted.model.plainDraft, "Fix two\n\nFix more")
        XCTAssertTrue(hosted.controller.isVisible)

        hosted.model.revertHeldItem()
        await hosted.settled(whole)
        XCTAssertNil(hosted.model.heldDraft)
        XCTAssertEqual(hosted.writes, [])
    }

    func testDiscardIsRefusedWhileOthersWait() async throws {
        let hosted = try await overrideStop()
        defer { hosted.tearDown() }
        hosted.model.discardDraftAndClose()
        XCTAssertEqual(hosted.model.statusText, CaptureOneItemText.escapeFirst)
        XCTAssertEqual(hosted.model.plainDraft, "Fix two")
        XCTAssertTrue(hosted.controller.isVisible)
    }

    // MARK: Leaving

    func testEveryWayOutKeepsTheWholeDraft() async throws {
        let ways: [(String, (Hosted) -> Void)] = [
            ("hotkey", { $0.model.panelDismisser() }),
            ("window close", { _ = $0.controller.windowShouldClose($0.panel) }),
            ("retained close", { $0.model.closeRetainingDraft() }),
        ]
        for (name, leave) in ways {
            let hosted = try await overrideStop()
            defer { hosted.tearDown() }
            leave(hosted)
            XCTAssertNil(hosted.model.heldDraft, name)
            XCTAssertEqual(hosted.model.plainDraft, whole, name)
            XCTAssertEqual(hosted.writes, [], name)
        }
    }

    func testControlCStashesOneWholeEntry() async throws {
        let hosted = try await overrideStop()
        defer { hosted.tearDown() }
        XCTAssertTrue(hosted.press(8, .control, "\u{3}"))
        XCTAssertEqual(hosted.stash.entries.map(\.text), [whole])
        XCTAssertNil(hosted.stash.entries.first?.heldDraft)
        XCTAssertEqual(hosted.model.plainDraft, "")
        XCTAssertFalse(hosted.controller.isVisible)
    }

    func testAnEditedItemIsStashedWithTheOthersAndReopensAlone() async throws {
        let hosted = try await overrideStop()
        defer { hosted.tearDown() }
        await hosted.append(" again")
        let entry = try XCTUnwrap(hosted.model.stashDraftForTermination())
        XCTAssertEqual(entry.text, "Fix two again")
        XCTAssertEqual(entry.heldDraft?.rest.text, "Fix one\n\nFix three")
        XCTAssertEqual(hosted.stash.count, 1)

        hosted.model.discardDraft()
        hosted.model.restoreStashEntry(id: entry.id)
        await hosted.settled("Fix two again")
        XCTAssertEqual(hosted.model.heldDraft?.rest.count, 2)
        XCTAssertTrue(hosted.stash.isEmpty)
    }

    func testAStashThatIsOffWarnsBeforeItLosesCaptures() async throws {
        let hosted = try await overrideStop(stashCapacity: 0)
        defer { hosted.tearDown() }
        hosted.press(8, .control, "\u{3}")
        XCTAssertEqual(hosted.model.statusText, CaptureOneItemText.stashIsOff(waiting: 2))
        XCTAssertEqual(hosted.model.plainDraft, "Fix two")
        XCTAssertTrue(hosted.controller.isVisible)

        let delegate = AppDelegate()
        delegate.panelModel = hosted.model
        delegate.confirmLosingWaitingCaptures = { false }
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateCancel)
        delegate.confirmLosingWaitingCaptures = { true }
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateNow)
        delegate.panelModel = nil

        hosted.press(8, .control, "\u{3}")
        XCTAssertEqual(hosted.model.plainDraft, "")
        XCTAssertNil(hosted.model.heldDraft)
        XCTAssertFalse(hosted.controller.isVisible)
    }

    // MARK: Leaving during the write

    private func writeInFlight(_ extra: [String: String] = [:]) async throws -> Hosted {
        let hosted = try await hosted(extra)
        await hosted.place(bulk)
        try hosted.hold("write")
        await hosted.captureItem()
        await hosted.wait("Bob is writing") { hosted.writes == ["Fix two"] }
        return hosted
    }

    func testHidingDuringTheWriteKeepsOnlyTheRest() async throws {
        let hosted = try await writeInFlight()
        defer { hosted.tearDown() }
        hosted.pressEscape()
        XCTAssertEqual(hosted.model.statusText, CaptureOneItemText.waitForCapture)

        hosted.model.panelDismisser()
        XCTAssertFalse(hosted.controller.isVisible)
        XCTAssertEqual(hosted.model.plainDraft, "Fix two")
        hosted.controller.show()
        XCTAssertTrue(hosted.model.isSubmitting)
        XCTAssertTrue(hosted.model.editorInputLocked)
        hosted.model.panelDismisser()

        hosted.release("write")
        await hosted.settled("Fix one\n\nFix three")
        XCTAssertNil(hosted.model.heldDraft)
        XCTAssertEqual(hosted.notifications, 1)
        XCTAssertFalse(hosted.controller.isVisible)
        XCTAssertEqual(hosted.writes, ["Fix two"])
    }

    func testHidingDuringARefusedWriteKeepsEverything() async throws {
        let hosted = try await writeInFlight([
            "FAKE_BOB_CAPTURE_WRITE_STDOUT": #"{"ok":false,"error":"No such note"}"#,
            "FAKE_BOB_CAPTURE_WRITE_EXIT": "1",
        ])
        defer { hosted.tearDown() }
        hosted.model.panelDismisser()
        hosted.release("write")
        await hosted.settled(whole)
        XCTAssertNil(hosted.model.heldDraft)
        XCTAssertEqual(hosted.notifications, 0)
        XCTAssertEqual(hosted.model.oneItemStatus, "No such note")
        XCTAssertEqual(hosted.writes, ["Fix two"])
    }

    func testStashAndQuitWaitForTheWrite() async throws {
        let hosted = try await writeInFlight()
        defer { hosted.tearDown() }
        XCTAssertTrue(hosted.press(8, .control, "\u{3}"))
        XCTAssertFalse(hosted.controller.isVisible)
        XCTAssertTrue(hosted.stash.isEmpty)
        XCTAssertTrue(hosted.model.oneItemWriteInFlight)

        hosted.release("write")
        await hosted.model.waitForOneItemWrite()
        XCTAssertNil(hosted.model.stashDraftForTermination())
        XCTAssertEqual(hosted.stash.entries.map(\.text), ["Fix one\n\nFix three"])
        XCTAssertEqual(hosted.model.plainDraft, "")
        XCTAssertEqual(hosted.writes, ["Fix two"])
    }

    func testRestartWaitsForTheWrite() async throws {
        let hosted = try await writeInFlight()
        defer { hosted.tearDown() }
        var callOrder: [String] = []
        let delegate = AppDelegate()
        delegate.panelModel = hosted.model
        delegate.relauncher = AppRelauncher(
            bundleURL: URL(fileURLWithPath: "/Applications/Bob Mac Capture.app"),
            processIdentifier: 4242,
            fileExists: { _ in true },
            spawn: { _, _ in callOrder.append("spawn") },
            terminate: { callOrder.append("terminate") }
        )
        defer { delegate.panelModel = nil }

        _ = delegate.perform(Selector(("restartApp")))
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(callOrder, [])
        XCTAssertTrue(hosted.model.oneItemWriteInFlight)

        hosted.release("write")
        await hosted.wait("restart spawns and terminates") {
            callOrder == ["spawn", "terminate"]
        }
        XCTAssertEqual(callOrder, ["spawn", "terminate"])
        XCTAssertEqual(hosted.model.stashDraftForTermination()?.text, "Fix one\n\nFix three")
        XCTAssertEqual(hosted.stash.entries.map(\.text), ["Fix one\n\nFix three"])
        XCTAssertEqual(hosted.writes, ["Fix two"])
    }

    func testALostAnswerKeepsBothPartsAndWarns() async throws {
        let hosted = try await hosted(["FAKE_BOB_CAPTURE_WRITE_STDOUT": "not json"])
        defer { hosted.tearDown() }
        await hosted.place(bulk)
        await hosted.captureItem()
        await hosted.wait("the write failed") { hosted.model.errorMessage != nil }
        await hosted.settled("Fix two")
        XCTAssertEqual(
            hosted.model.errorMessage?.hasPrefix(CaptureOneItemText.unconfirmed), true)
        XCTAssertEqual(hosted.model.heldDraft?.rest.count, 2)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(hosted.writes, ["Fix two"])

        await hosted.focus()
        hosted.pressEscape()
        await hosted.settled(whole)
    }

    // MARK: Gap Note

    func testTheGapNoteCardGoesBackToTheRest() async throws {
        let write = #"""
            {"ok":true,"dry_run":false,"routed":false,"route_label":"inbox.md",
             "relative_target":"inbox.md","target":"/tmp/bob/inbox.md","text":"Fix two",
             "task_line":"- [ ] Fix two","kind":"task","created":"2026-12-02",
             "placement":"append","gap_note":{"threshold_minutes":15,"offer":{
               "key":"2026-12-02@1115","date":"2026-12-02","pin":"1115",
               "start":"11:15","end":"13:15","open":false,"minutes":120,
               "fill":"x=~1115","before":{"name":"MEET","start":"10:45",
                 "end":"11:15","clock":"worked"},
               "after":{"name":"BUILD","start":"13:15","end":"13:15",
                 "clock":"worked","running":true},
               "display":{"kicker":"GAP · 11:15–13:15 · 2h 00m",
                 "prompt":"What filled it?","hint":"note it"}},"written":null}}
            """#
        for recordsInstead in [false, true] {
            let hosted = try await hosted(["FAKE_BOB_CAPTURE_WRITE_STDOUT": write])
            defer { hosted.tearDown() }
            await hosted.place(bulk)
            await hosted.captureItem()
            await hosted.wait("the card opens") { hosted.model.gapNoteCardVisible }
            XCTAssertEqual(hosted.model.plainDraft, "Fix one\n\nFix three")

            if recordsInstead {
                hosted.model.fillInsteadOfGapNote()
                await hosted.settled("Fix one\n\nFix three\n\nx=~1115 ")
            } else {
                hosted.model.skipGapNoteCard()
                await hosted.settled("Fix one\n\nFix three")
            }
            XCTAssertFalse(hosted.model.gapNoteCardVisible)
            XCTAssertTrue(hosted.controller.isVisible)
            XCTAssertEqual(hosted.writes, ["Fix two"])
        }
    }

    func testANewLastItemKeepsTheDraftsLineEndings() {
        XCTAssertEqual(captureDraft("", appendingItem: "x"), "x")
        XCTAssertEqual(captureDraft("a", appendingItem: "x"), "a\n\nx")
        XCTAssertEqual(captureDraft("a\n\n\n", appendingItem: "x"), "a\n\nx")
        XCTAssertEqual(captureDraft("a\r\n\r\nb\r\n", appendingItem: "x"), "a\r\n\r\nb\r\n\r\nx")
    }
}
