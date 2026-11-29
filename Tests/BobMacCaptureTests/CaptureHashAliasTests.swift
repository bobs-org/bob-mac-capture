import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Router and live Bob wiring for the `hash_item_start` and general hash aliases.
@MainActor
final class CaptureHashAliasTests: XCTestCase {
    private func keyEvent(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        characters: String = "",
        isRepeat: Bool = false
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
            isARepeat: isRepeat,
            keyCode: keyCode
        )!
    }

    private func backslashEvent(
        keyCode: UInt16 = 42,
        modifiers: NSEvent.ModifierFlags = [],
        isRepeat: Bool = false
    ) -> NSEvent {
        keyEvent(
            keyCode: keyCode,
            modifiers: modifiers,
            characters: "\\",
            isRepeat: isRepeat
        )
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return packageRoot
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    func testBlankDraftBackslashUsesBobRewriteAndDoubleTap() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 0
        )
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
        CapturePanelController.noteSeparatorToggleIntentIfEligible(
            event: backslashEvent(),
            firstResponder: textView,
            model: model,
            modalFieldActive: false
        )
        textView.insertText("\\", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { textView.string == "#" && model.hashAliasLiteralArm != nil }

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-rewrite --cursor 1 --format json -- \\"))
        XCTAssertEqual(model.plainDraft, "#")
        let arm = try XCTUnwrap(model.takeHashAliasLiteralArm())
        XCTAssertTrue(model.replaceHashAliasWithLiteralKey(arm))
        XCTAssertEqual(textView.string, "\\")
        XCTAssertEqual(model.plainDraft, "\\")
    }

    // MARK: - Hash alias double-tap

    func testHashAliasArmedTypesLiteral() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "\\")
            ),
            .typeLiteralForHashAlias
        )
    }

    func testHashAliasArmedRepeatIsConsumed() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(isRepeat: true),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "\\")
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    hashAliasLiteralKey: "\\"
                )
            ),
            .consumeKey
        )
    }

    func testHashAliasArmedWithMarkedTextIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasLiteralKey: "\\",
                    editorHasMarkedText: true
                )
            )
        )
    }

    func testHashAliasArmedCommandBackslashOpensToday() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(modifiers: .command),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "\\")
            ),
            .openTodayPomodoro
        )
    }

    func testPendingBackslashBeforeReplyReasks() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "\\")
            ),
            .typeKeyBeforeHashAliasReply
        )
    }

    func testPendingRepeatStaysNative() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: backslashEvent(isRepeat: true),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "\\")
            )
        )
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    hashAliasReplyPendingKey: "\\"
                )
            )
        )
    }

    func testArmedBeatsPending() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasLiteralKey: "\\",
                    hashAliasReplyPendingKey: "\\"
                )
            ),
            .typeLiteralForHashAlias
        )
    }

    func testPendingWithMarkedTextIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasReplyPendingKey: "\\",
                    editorHasMarkedText: true
                )
            )
        )
    }

    func testPendingCommandBackslashOpensToday() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(modifiers: .command),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "\\")
            ),
            .openTodayPomodoro
        )
    }

    func testUnarmedBackslashIsNativeInBlankDraft() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(for: backslashEvent(), context: CaptureKeyRoutingContext())
        )
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(draftIsBlank: true)
            )
        )
    }

    func testHashArmSetOnlyForHashAliasEdit() {
        let model = CapturePanelModel()
        XCTAssertNil(model.hashAliasLiteralArm)
        model.hashAliasLiteralArm = CaptureHashAliasArm(
            key: "\\",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        XCTAssertNotNil(model.takeHashAliasLiteralArm())
        XCTAssertNil(model.hashAliasLiteralArm)
        model.hashAliasLiteralArm = CaptureHashAliasArm(
            key: "\\",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        model.prepareForDismissal()
        XCTAssertNil(model.hashAliasLiteralArm)
    }

    func testStaleHashArmIsInert() {
        let model = CapturePanelModel()
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "jot idea #b"
        textView.setSelectedRange(NSRange(location: 11, length: 0))
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
        let arm = CaptureHashAliasArm(
            key: "\\",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        XCTAssertFalse(model.replaceHashAliasWithLiteralKey(arm))
        XCTAssertEqual(textView.string, "jot idea #b")
    }

    func testHashAliasArmWithoutNativeBridgeIsInert() {
        let model = CapturePanelModel()
        let arm = CaptureHashAliasArm(
            key: "\\",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        XCTAssertFalse(model.replaceHashAliasWithLiteralKey(arm))
    }

    // MARK: - Slash hash alias, router and model units

    private func slashEvent(
        keyCode: UInt16 = 44,
        modifiers: NSEvent.ModifierFlags = [],
        isRepeat: Bool = false
    ) -> NSEvent {
        keyEvent(
            keyCode: keyCode,
            modifiers: modifiers,
            characters: "/",
            isRepeat: isRepeat
        )
    }

    func testSlashArmedTypesLiteral() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "/")
            ),
            .typeLiteralForHashAlias
        )
    }

    func testSlashMatchesByCharactersNotKeyCode() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(hashAliasLiteralKey: "/")
        XCTAssertEqual(
            router.command(for: slashEvent(keyCode: 50), context: context),
            .typeLiteralForHashAlias
        )
        XCTAssertEqual(
            router.command(
                for: slashEvent(modifiers: .option),
                context: context
            ),
            .typeLiteralForHashAlias
        )
        XCTAssertEqual(
            router.command(
                for: slashEvent(modifiers: .shift),
                context: context
            ),
            .typeLiteralForHashAlias
        )
    }

    func testSlashArmedRepeatIsConsumed() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(isRepeat: true),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "/")
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    hashAliasLiteralKey: "/"
                )
            ),
            .consumeKey
        )
    }

    func testSlashArmedWithMarkedTextIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasLiteralKey: "/",
                    editorHasMarkedText: true
                )
            )
        )
    }

    func testMismatchedArmKeyIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "\\")
            )
        )
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "/")
            )
        )
    }

    func testSlashPendingReasks() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            ),
            .typeKeyBeforeHashAliasReply
        )
    }

    func testSlashPendingRepeatStaysNative() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(isRepeat: true),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            )
        )
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    hashAliasReplyPendingKey: "/"
                )
            )
        )
    }

    func testSlashPendingMismatchedKeyIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "\\")
            )
        )
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            )
        )
    }

    func testSlashArmedBeatsPending() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasLiteralKey: "/",
                    hashAliasReplyPendingKey: "/"
                )
            ),
            .typeLiteralForHashAlias
        )
    }

    func testSlashPendingMarkedTextCommandControlAreNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasReplyPendingKey: "/",
                    editorHasMarkedText: true
                )
            )
        )
        XCTAssertNil(
            router.command(
                for: slashEvent(modifiers: .command),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            )
        )
        XCTAssertNil(
            router.command(
                for: slashEvent(modifiers: .control),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            )
        )
    }

    func testBlankDraftSlashIsNative() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(draftIsBlank: true)
            )
        )
    }

    func testSimilarRowSlashStillOpens() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(similarRowFocused: true)
            ),
            .similarApply(.open)
        )
    }

    func testSlashArmKeyRoundTrip() {
        let model = CapturePanelModel()
        XCTAssertNil(model.hashAliasLiteralArm)
        model.hashAliasLiteralArm = CaptureHashAliasArm(
            key: "/",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        XCTAssertEqual(model.takeHashAliasLiteralArm()?.key, "/")
        XCTAssertNil(model.hashAliasLiteralArm)
    }

    func testNativeRewriteArmsSlashKeyOnlyForSlashHashEdit() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "jot idea "
        textView.setSelectedRange(NSRange(location: 9, length: 0))
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
        model.noteSeparatorToggleIntent(
            typed: "/",
            text: "jot idea ",
            selectedRange: NSRange(location: 9, length: 0)
        )
        textView.insertText("/", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: 10)
        await waitUntil { model.hashAliasLiteralArm?.key == "/" }
        XCTAssertEqual(model.plainDraft, "jot idea #")
    }

    func testDotAliasNeverArms() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "@file"
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
        model.noteSeparatorToggleIntent(
            typed: ".",
            text: "@file",
            selectedRange: NSRange(location: 5, length: 0)
        )
        textView.insertText(".", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.plainDraft == "@file^" }
        XCTAssertNil(model.hashAliasLiteralArm)
    }

    func testGluedSlashDraftsStayUnchanged() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        for draft in ["jot idea //", "jot idea //x", "jot idea #/", "jot idea #\\"] {
            let response = try await client.captureRewrite(
                draft,
                cursor: draft.utf8.count
            )
            XCTAssertFalse(response.changed, draft)
            XCTAssertEqual(response.text, draft, draft)
        }
    }
}
