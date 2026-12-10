import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Fast `..` / `;;` escapes and empty-picker restores for Bob's `.` → `&`
/// and `;` → `*` sigil aliases.
@MainActor
final class CaptureModifierAliasTests: XCTestCase {
    private var ledgerSuites: [String] = []

    override func tearDown() {
        MainActor.assumeIsolated {
            for suite in ledgerSuites {
                UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            }
            ledgerSuites.removeAll()
        }
        super.tearDown()
    }

    private func keyEvent(
        keyCode: UInt16,
        characters: String,
        modifiers: NSEvent.ModifierFlags = [],
        timestamp: TimeInterval = 0,
        isRepeat: Bool = false
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: timestamp,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: isRepeat,
            keyCode: keyCode
        )!
    }

    private func dotEvent(
        modifiers: NSEvent.ModifierFlags = [],
        timestamp: TimeInterval = 0,
        isRepeat: Bool = false
    ) -> NSEvent {
        keyEvent(keyCode: 47, characters: ".", modifiers: modifiers, timestamp: timestamp, isRepeat: isRepeat)
    }

    private func semicolonEvent(
        modifiers: NSEvent.ModifierFlags = [],
        timestamp: TimeInterval = 0,
        isRepeat: Bool = false
    ) -> NSEvent {
        keyEvent(keyCode: 41, characters: ";", modifiers: modifiers, timestamp: timestamp, isRepeat: isRepeat)
    }

    private func equalsEvent(
        modifiers: NSEvent.ModifierFlags = [],
        timestamp: TimeInterval = 0,
        isRepeat: Bool = false
    ) -> NSEvent {
        keyEvent(
            keyCode: 24,
            characters: "=",
            modifiers: modifiers,
            timestamp: timestamp,
            isRepeat: isRepeat
        )
    }

    private func spaceEvent() -> NSEvent {
        keyEvent(keyCode: 49, characters: " ")
    }

    private func escapeEvent() -> NSEvent {
        keyEvent(keyCode: 53, characters: "")
    }

    private func controlBracketEvent() -> NSEvent {
        keyEvent(keyCode: 33, characters: "[", modifiers: .control)
    }

    private func downEvent() -> NSEvent {
        keyEvent(keyCode: 125, characters: "")
    }

    private func makeHostedEditor(
        text: String
    ) -> (CapturePanelModel, CapturePanelController, NSTextView, NSPanel) {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        let suite = "org.bobs.bob-mac-capture.tests.modifier-tips.\(UUID().uuidString)"
        ledgerSuites.append(suite)
        model.aliasTipLedgerStore = AliasTipLedgerStore(defaults: UserDefaults(suiteName: suite)!)
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.string = text
        textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        model.plainDraft = text
        panel.contentView = textView
        XCTAssertTrue(panel.makeFirstResponder(textView))
        controller.replayedKeyForTesting = { event in
            textView.insertText(
                event.characters ?? "",
                replacementRange: textView.selectedRange()
            )
            model.plainDraft = textView.string
            let caretUTF8 = utf8Offset(
                in: textView.string,
                utf16Offset: textView.selectedRange().location
            ) ?? textView.string.utf8.count
            model.editorTextDidChange(cursorUTF8Offset: caretUTF8)
        }
        return (model, controller, textView, panel)
    }

    @discardableResult
    private func typeKey(
        _ event: NSEvent,
        into textView: NSTextView,
        model: CapturePanelModel,
        controller: CapturePanelController
    ) -> NSEvent? {
        let result = controller.routeKeyDown(event)
        guard result != nil else {
            return nil
        }
        textView.insertText(event.characters ?? "", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        let caretUTF8 = utf8Offset(
            in: textView.string,
            utf16Offset: textView.selectedRange().location
        ) ?? textView.string.utf8.count
        model.editorTextDidChange(cursorUTF8Offset: caretUTF8)
        return result
    }

    private func processClient(
        recordURL: URL,
        extra: [String: String] = [:]
    ) throws -> BobProcessClient {
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
        ]
        environment.merge(extra) { _, new in new }
        return BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: environment
        )
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return packageRoot.appendingPathComponent("Tests/Fixtures/fake-bob").path
    }

    private func waitUntil(
        timeout: TimeInterval = 10,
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

    private func makeRecordURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func recordLog(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    private func mutationCaptureCalls(in log: String) -> [String] {
        log.split(separator: "\n").map(String.init).filter { line in
            line.hasPrefix("argv=capture --") && !line.contains("--dry-run")
        }
    }

    private func weeklyHitCount(_ model: CapturePanelModel, id: String) -> Int {
        model.aliasTipLedgerStore.load().weeks.values
            .compactMap { $0[id]?.hits }
            .reduce(0, +)
    }

    private func openAlias(
        draft: String,
        key: String,
        rewrittenDraft: String,
        pickerSource: CapturePickerSource,
        typingTipsEnabled: Bool = true,
        timestamp: TimeInterval = 1
    ) async throws -> (CapturePanelModel, CapturePanelController, NSTextView, NSPanel) {
        let (model, controller, textView, panel) = makeHostedEditor(text: draft)
        model.typingTipsEnabled = typingTipsEnabled
        model.processClient = try processClient(recordURL: makeRecordURL())
        let event = key == "." ? dotEvent(timestamp: timestamp) : semicolonEvent(timestamp: timestamp)
        XCTAssertNotNil(typeKey(event, into: textView, model: model, controller: controller))
        await waitUntil {
            textView.string == rewrittenDraft
                && model.picker?.source == pickerSource
                && model.picker?.filterText.isEmpty == true
        }
        return (model, controller, textView, panel)
    }

    func testDotAndSemicolonAliasesOpenTheirBobSelectedPickers() async throws {
        let dot = try await openAlias(
            draft: "@home ", key: ".", rewrittenDraft: "@home &", pickerSource: .dependency
        )
        dot.3.orderOut(nil)
        XCTAssertEqual(dot.0.equalsGestureArm?.sigil, "&")
        XCTAssertEqual(dot.0.equalsGestureArm?.key, ".")

        let semicolon = try await openAlias(
            draft: "Buy milk ", key: ";", rewrittenDraft: "Buy milk *", pickerSource: .blockedTask
        )
        semicolon.3.orderOut(nil)
        XCTAssertEqual(semicolon.0.equalsGestureArm?.sigil, "*")
        XCTAssertEqual(semicolon.0.equalsGestureArm?.key, ";")
    }

    func testPickerAliasAdoptionsCountWithTipsOnAndOff() async throws {
        for tipsEnabled in [true, false] {
            let dependency = try await openAlias(
                draft: "@home ",
                key: ".",
                rewrittenDraft: "@home &",
                pickerSource: .dependency,
                typingTipsEnabled: tipsEnabled
            )
            XCTAssertEqual(weeklyHitCount(dependency.0, id: CaptureAliasLesson.dependency), 1)
            dependency.3.orderOut(nil)

            let blockedTask = try await openAlias(
                draft: "Buy milk ",
                key: ";",
                rewrittenDraft: "Buy milk *",
                pickerSource: .blockedTask,
                typingTipsEnabled: tipsEnabled
            )
            XCTAssertEqual(weeklyHitCount(blockedTask.0, id: CaptureAliasLesson.blockedTask), 1)
            blockedTask.3.orderOut(nil)
        }
    }

    func testDependencyPickerStillOpensWhenSelectionAnalysisWinsTheRace() async throws {
        let (model, controller, textView, panel) = makeHostedEditor(text: "@home ")
        defer { panel.orderOut(nil) }
        let delayMarker = makeRecordURL()
        defer { try? FileManager.default.removeItem(at: delayMarker) }
        model.processClient = try processClient(
            recordURL: makeRecordURL(),
            extra: [
                "FAKE_BOB_MODIFIER_ALIAS_COMPLETE_DELAY_SECONDS": "0.4",
                "FAKE_BOB_MODIFIER_ALIAS_COMPLETE_DELAY_MARKER": delayMarker.path,
            ]
        )
        XCTAssertNotNil(typeKey(dotEvent(), into: textView, model: model, controller: controller))
        await waitUntil {
            textView.string == "@home &"
                && model.equalsGestureArm?.isOpener == true
                && FileManager.default.fileExists(atPath: delayMarker.path)
        }
        XCTAssertNil(model.picker)

        model.editorSelectionDidChange(cursorUTF8Offset: 7)
        await waitUntil { model.picker?.source == .dependency }
        XCTAssertEqual(model.picker?.draftSnapshot, "@home &")
    }

    func testFastDoubleKeysEscapeEachAliasAndUndoRestoresBobSigil() async throws {
        let cases: [(draft: String, key: String, rewritten: String, literal: String, source: CapturePickerSource)] = [
            ("@home ", ".", "@home &", "@home .", .dependency),
            ("Buy milk ", ";", "Buy milk *", "Buy milk ;", .blockedTask),
        ]
        var panels: [NSPanel] = []
        defer { panels.forEach { $0.orderOut(nil) } }

        for item in cases {
            let (model, controller, textView, panel) = try await openAlias(
                draft: item.draft,
                key: item.key,
                rewrittenDraft: item.rewritten,
                pickerSource: item.source
            )
            panels.append(panel)
            let second = item.key == "." ? dotEvent(timestamp: 1.2) : semicolonEvent(timestamp: 1.2)
            let lesson = item.key == "."
                ? CaptureAliasLesson.dependency
                : CaptureAliasLesson.blockedTask
            XCTAssertEqual(weeklyHitCount(model, id: lesson), 1)
            XCTAssertNil(controller.routeKeyDown(second))
            XCTAssertEqual(textView.string, item.literal)
            XCTAssertEqual(weeklyHitCount(model, id: lesson), 0)
            XCTAssertNil(model.picker)
            XCTAssertFalse(model.pickerVisible)
            XCTAssertNil(model.equalsGestureArm)

            textView.undoManager?.undo()
            XCTAssertEqual(textView.string, item.rewritten)
        }
    }

    func testSlowSecondAliasKeyFallsThroughToPickerFilter() async throws {
        let (model, controller, _, panel) = try await openAlias(
            draft: "Buy milk ", key: ";", rewrittenDraft: "Buy milk *", pickerSource: .blockedTask
        )
        defer { panel.orderOut(nil) }

        let event = semicolonEvent(timestamp: 1.351)
        XCTAssertNotNil(controller.routeKeyDown(event))
        model.updatePickerFilter(";")
        XCTAssertEqual(model.picker?.filterText, ";")
        XCTAssertEqual(model.plainDraft, "Buy milk *")
        XCTAssertNil(model.equalsGestureArm)
    }

    func testSpaceAndEscapeRestoreOnlyAnEmptyAliasPicker() async throws {
        let space = try await openAlias(
            draft: "@home ", key: ".", rewrittenDraft: "@home &", pickerSource: .dependency
        )
        XCTAssertNil(space.1.routeKeyDown(spaceEvent()))
        XCTAssertEqual(space.2.string, "@home . ")
        XCTAssertNil(space.0.picker)
        XCTAssertEqual(weeklyHitCount(space.0, id: CaptureAliasLesson.dependency), 0)
        space.3.orderOut(nil)

        let escape = try await openAlias(
            draft: "Buy milk ", key: ";", rewrittenDraft: "Buy milk *", pickerSource: .blockedTask
        )
        XCTAssertNil(escape.1.routeKeyDown(escapeEvent()))
        XCTAssertEqual(escape.2.string, "Buy milk ;")
        XCTAssertNil(escape.0.picker)
        XCTAssertEqual(weeklyHitCount(escape.0, id: CaptureAliasLesson.blockedTask), 0)
        escape.3.orderOut(nil)

        let ctrlBracket = try await openAlias(
            draft: "Buy milk ", key: ";", rewrittenDraft: "Buy milk *", pickerSource: .blockedTask
        )
        XCTAssertNil(ctrlBracket.1.routeKeyDown(controlBracketEvent()))
        XCTAssertEqual(ctrlBracket.2.string, "Buy milk ;")
        XCTAssertNil(ctrlBracket.0.picker)
        XCTAssertEqual(weeklyHitCount(ctrlBracket.0, id: CaptureAliasLesson.blockedTask), 0)
        ctrlBracket.3.orderOut(nil)

        let filtered = try await openAlias(
            draft: "Buy milk ", key: ";", rewrittenDraft: "Buy milk *", pickerSource: .blockedTask
        )
        filtered.0.updatePickerFilter("shoes")
        XCTAssertFalse(filtered.0.relationEqualsOpenerRestorable)
        XCTAssertFalse(filtered.0.restoreRelationEqualsOpener(key: " "))
        XCTAssertNotNil(filtered.1.routeKeyDown(spaceEvent()))
        XCTAssertEqual(filtered.2.string, "Buy milk *")
        XCTAssertEqual(weeklyHitCount(filtered.0, id: CaptureAliasLesson.blockedTask), 1)
        XCTAssertNil(filtered.0.equalsGestureArm)
        filtered.3.orderOut(nil)
    }

    func testSpaceAndEscapeRestoreBeforeDelayedPickerForAllModifierAliases() async throws {
        let cases:
            [(
                draft: String,
                key: String,
                rewritten: String,
                trigger: NSEvent,
                delayKey: String
            )] = [
                (
                    "@home ",
                    ".",
                    "@home &",
                    dotEvent(),
                    "FAKE_BOB_MODIFIER_ALIAS_COMPLETE_DELAY_SECONDS"
                ),
                (
                    "Buy milk ",
                    ";",
                    "Buy milk *",
                    semicolonEvent(),
                    "FAKE_BOB_MODIFIER_ALIAS_COMPLETE_DELAY_SECONDS"
                ),
                (
                    "Fix it ",
                    "=",
                    "Fix it ~",
                    equalsEvent(),
                    "FAKE_BOB_RELATION_EQUALS_COMPLETE_DELAY_SECONDS"
                ),
            ]

        for restoreWithSpace in [true, false] {
            for item in cases {
                let (model, controller, textView, panel) = makeHostedEditor(text: item.draft)
                let delayMarker = makeRecordURL()
                var extra = [item.delayKey: "0.4"]
                let markerKey =
                    item.delayKey == "FAKE_BOB_MODIFIER_ALIAS_COMPLETE_DELAY_SECONDS"
                    ? "FAKE_BOB_MODIFIER_ALIAS_COMPLETE_DELAY_MARKER"
                    : "FAKE_BOB_RELATION_EQUALS_COMPLETE_DELAY_MARKER"
                extra[markerKey] = delayMarker.path
                model.processClient = try processClient(recordURL: makeRecordURL(), extra: extra)

                XCTAssertNotNil(
                    typeKey(item.trigger, into: textView, model: model, controller: controller)
                )
                await waitUntil {
                    textView.string == item.rewritten
                        && model.equalsGestureArm?.isOpener == true
                        && FileManager.default.fileExists(atPath: delayMarker.path)
                }
                XCTAssertNil(model.picker)
                XCTAssertTrue(model.relationEqualsOpenerRestorable)

                let restoreEvent = restoreWithSpace ? spaceEvent() : escapeEvent()
                XCTAssertNil(controller.routeKeyDown(restoreEvent))
                let restored = item.draft + item.key + (restoreWithSpace ? " " : "")
                XCTAssertEqual(textView.string, restored)
                let lesson: String
                switch item.key {
                case ".":
                    lesson = CaptureAliasLesson.dependency
                case ";":
                    lesson = CaptureAliasLesson.blockedTask
                default:
                    lesson = CaptureAliasLesson.relation
                }
                XCTAssertEqual(weeklyHitCount(model, id: lesson), 0)
                XCTAssertNil(model.picker)
                XCTAssertNil(model.equalsGestureArm)

                // Let the delayed completion attempt to return after restoration.
                try await Task.sleep(nanoseconds: 600_000_000)
                XCTAssertEqual(textView.string, restored)
                XCTAssertEqual(model.plainDraft, restored)
                XCTAssertNil(model.picker)
                XCTAssertFalse(model.completionVisible)
                panel.orderOut(nil)
                try? FileManager.default.removeItem(at: delayMarker)
            }
        }
    }

    func testPreReplyDoubleKeysCollapseOnBobAliasAndUnchangedReplyLeavesBoth() async throws {
        let cases: [(draft: String, key: String, alias: String, literal: String, unchanged: Bool)] = [
            ("@home ", ".", "@home &", "@home .", false),
            ("Buy milk ", ";", "Buy milk *", "Buy milk ;", false),
            ("Buy milk ", ";", "Buy milk *", "Buy milk ;;", true),
        ]
        var panels: [NSPanel] = []
        defer { panels.forEach { $0.orderOut(nil) } }

        for item in cases {
            let (model, controller, textView, panel) = makeHostedEditor(text: item.draft)
            panels.append(panel)
            var extra = ["FAKE_BOB_REWRITE_DELAY_SECONDS": "0.4"]
            if item.unchanged {
                extra["FAKE_BOB_MODIFIER_ALIAS_UNCHANGED"] = "1"
            }
            model.processClient = try processClient(recordURL: makeRecordURL(), extra: extra)
            let first = item.key == "." ? dotEvent(timestamp: 1.0) : semicolonEvent(timestamp: 1.0)
            let second = item.key == "." ? dotEvent(timestamp: 1.1) : semicolonEvent(timestamp: 1.1)
            XCTAssertNotNil(typeKey(first, into: textView, model: model, controller: controller))
            XCTAssertNotNil(typeKey(second, into: textView, model: model, controller: controller))
            await waitUntil { textView.string == item.literal && model.equalsProbe == nil }
            XCTAssertNil(model.equalsGestureArm)
            XCTAssertNil(model.picker)
        }
    }

    func testInterveningNavigationModifierAndCaretMoveDisarmTheSemicolonAlias() async throws {
        let navigation = try await openAlias(
            draft: "Buy milk ", key: ";", rewrittenDraft: "Buy milk *", pickerSource: .blockedTask
        )
        _ = navigation.1.routeKeyDown(downEvent())
        XCTAssertNil(navigation.0.equalsGestureArm)
        XCTAssertEqual(navigation.0.plainDraft, "Buy milk *")
        navigation.3.orderOut(nil)

        let modified = try await openAlias(
            draft: "Buy milk ", key: ";", rewrittenDraft: "Buy milk *", pickerSource: .blockedTask
        )
        _ = modified.1.routeKeyDown(semicolonEvent(modifiers: .command, timestamp: 1.2))
        XCTAssertNil(modified.0.equalsGestureArm)
        XCTAssertEqual(modified.0.plainDraft, "Buy milk *")
        modified.3.orderOut(nil)

        let caret = try await openAlias(
            draft: "Buy milk ", key: ";", rewrittenDraft: "Buy milk *", pickerSource: .blockedTask
        )
        caret.2.setSelectedRange(NSRange(location: 0, length: 0))
        caret.0.editorSelectionDidChange(cursorUTF8Offset: 0)
        XCTAssertNil(caret.0.equalsGestureArm)
        caret.3.orderOut(nil)
    }

    func testInterveningKeyBeforeReplyCannotRearmSemicolonEscape() async throws {
        let (model, controller, textView, panel) = makeHostedEditor(text: "Buy milk ")
        defer { panel.orderOut(nil) }
        model.processClient = try processClient(
            recordURL: makeRecordURL(),
            extra: ["FAKE_BOB_REWRITE_DELAY_SECONDS": "0.4"]
        )
        XCTAssertNotNil(typeKey(semicolonEvent(timestamp: 1.0), into: textView, model: model, controller: controller))
        _ = controller.routeKeyDown(downEvent())
        XCTAssertNil(model.pendingEqualsFirstKey)
        await waitUntil { textView.string == "Buy milk *" && model.picker?.source == .blockedTask }
        XCTAssertNil(model.equalsGestureArm)
        XCTAssertFalse(model.restoreRelationEqualsOpener(key: ""))
        XCTAssertEqual(textView.string, "Buy milk *")
    }

    func testDotRouteAndExistingMarkerAliasesKeepTheirPriorReplies() async throws {
        let route = makeHostedEditor(text: "Buy milk ")
        route.0.processClient = try processClient(recordURL: makeRecordURL())
        XCTAssertNotNil(typeKey(dotEvent(), into: route.2, model: route.0, controller: route.1))
        await waitUntil { route.2.string == "Buy milk @" && route.0.completionVisible }
        XCTAssertEqual(route.0.equalsGestureArm?.sigil, "@")
        route.3.orderOut(nil)

        let recordURL = makeRecordURL()
        let dotCaret = makeHostedEditor(text: "@file")
        dotCaret.0.processClient = try processClient(recordURL: recordURL)
        XCTAssertNotNil(typeKey(dotEvent(), into: dotCaret.2, model: dotCaret.0, controller: dotCaret.1))
        await waitUntil { dotCaret.2.string == "@file^" }
        XCTAssertNil(dotCaret.0.equalsGestureArm)
        dotCaret.3.orderOut(nil)

        let semicolonColon = makeHostedEditor(text: "@file")
        semicolonColon.0.processClient = try processClient(recordURL: makeRecordURL())
        XCTAssertNotNil(typeKey(
            semicolonEvent(), into: semicolonColon.2, model: semicolonColon.0, controller: semicolonColon.1
        ))
        await waitUntil { semicolonColon.2.string == "@file:" }
        XCTAssertNil(semicolonColon.0.equalsGestureArm)
        semicolonColon.3.orderOut(nil)
    }

    func testRecordContextParentTaskCommaReplyDoesNotArmRecordRefRestore() async throws {
        // A task-draft parent_task comma still rewrites to `+` and opens
        // the parent-task picker. It does not arm record_ref restore, so
        // Space, Escape, and `,,` keep their pre-record_ref behavior.
        let (model, controller, textView, panel) = makeHostedEditor(text: "@cash")
        defer { panel.orderOut(nil) }
        model.processClient = try processClient(recordURL: makeRecordURL())

        XCTAssertNotNil(
            typeKey(commaEvent(), into: textView, model: model, controller: controller)
        )
        await waitUntil { textView.string == "@cash+" && model.pickerSourceIsParentTask }
        XCTAssertNil(model.equalsGestureArm)
        XCTAssertNotEqual(model.recordCompletionSurface, .recordRefList)
        XCTAssertNil(model.completionResponse?.context)
        XCTAssertFalse(model.relationEqualsOpenerRestorable)

        XCTAssertNotNil(controller.routeKeyDown(spaceEvent()))
        XCTAssertEqual(textView.string, "@cash+")

        let escape = makeHostedEditor(text: "@cash")
        defer { escape.3.orderOut(nil) }
        escape.0.processClient = try processClient(recordURL: makeRecordURL())
        XCTAssertNotNil(
            typeKey(commaEvent(), into: escape.2, model: escape.0, controller: escape.1)
        )
        await waitUntil { escape.2.string == "@cash+" && escape.0.pickerSourceIsParentTask }
        _ = escape.1.routeKeyDown(escapeEvent())
        XCTAssertEqual(escape.2.string, "@cash+")
        XCTAssertFalse(escape.0.relationEqualsOpenerRestorable)

        let doubled = makeHostedEditor(text: "@cash")
        defer { doubled.3.orderOut(nil) }
        doubled.0.processClient = try processClient(recordURL: makeRecordURL())
        XCTAssertNotNil(
            typeKey(
                commaEvent(timestamp: 1.0),
                into: doubled.2,
                model: doubled.0,
                controller: doubled.1
            )
        )
        await waitUntil { doubled.2.string == "@cash+" && doubled.0.pickerSourceIsParentTask }
        _ = typeKey(
            commaEvent(timestamp: 1.1),
            into: doubled.2,
            model: doubled.0,
            controller: doubled.1
        )
        XCTAssertNotEqual(doubled.2.string, "@cash,")
        XCTAssertNil(doubled.0.equalsGestureArm)
    }

    func testRecordNoteCommaRestoreAndA9StatesUseRealBobReplies() async throws {
        let pre = "@eat/nagi\n- note "
        let plus = "@eat/nagi\n- note +"
        let emptyPre = "@single/only\n- note "
        let emptyPlus = "@single/only\n- note +"
        let recordAssist = ["FAKE_BOB_RECORD_ASSIST": "1"]
        let expectedCursor = emptyPlus.utf8.count
        let emptyList = recordAssist

        let space = makeHostedEditor(text: emptyPre)
        defer { space.3.orderOut(nil) }
        let spaceURL = makeRecordURL()
        space.0.processClient = try processClient(
            recordURL: spaceURL, extra: emptyList)
        XCTAssertNotNil(
            typeKey(commaEvent(), into: space.2, model: space.0, controller: space.1)
        )
        let spaceCompletionCall =
            "argv=capture-complete --all-tasks --cursor \(expectedCursor) --format json -- \(emptyPlus)"
        await waitUntil {
            return space.2.string == emptyPlus
                && space.0.equalsGestureArm?.isOpener == true
                && space.0.latestCompletionContextForTesting == "record_ref"
                && self.recordLog(spaceURL).contains(spaceCompletionCall)
                && space.0.analysisSettledForTesting
        }
        XCTAssertNil(
            space.0.completionResponse,
            "Text view: \(space.2.string); model draft: \(space.0.plainDraft); "
                + "Bob process calls: \(recordLog(spaceURL))"
        )
        let spaceResponse = try XCTUnwrap(space.0.latestCompletionResponseForTesting)
        XCTAssertEqual(spaceResponse.context, "record_ref")
        XCTAssertEqual(spaceResponse.query, "")
        XCTAssertEqual(spaceResponse.cursor, expectedCursor)
        XCTAssertEqual(spaceResponse.replacement.start, expectedCursor - 1)
        XCTAssertEqual(spaceResponse.replacement.end, expectedCursor)
        XCTAssertTrue(spaceResponse.candidates.isEmpty)
        XCTAssertTrue(space.0.relationEqualsOpenerRestorable)
        XCTAssertNotEqual(space.0.recordCompletionSurface, .recordRefList)
        XCTAssertNil(space.1.routeKeyDown(spaceEvent()))
        XCTAssertEqual(space.2.string, emptyPre + ", ")
        XCTAssertNil(space.0.equalsGestureArm)
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(spaceURL)).isEmpty)

        let escape = makeHostedEditor(text: emptyPre)
        defer { escape.3.orderOut(nil) }
        let escapeURL = makeRecordURL()
        escape.0.processClient = try processClient(
            recordURL: escapeURL, extra: emptyList)
        XCTAssertNotNil(
            typeKey(commaEvent(), into: escape.2, model: escape.0, controller: escape.1)
        )
        let escapeCompletionCall =
            "argv=capture-complete --all-tasks --cursor \(expectedCursor) --format json -- \(emptyPlus)"
        await waitUntil {
            return escape.2.string == emptyPlus
                && escape.0.equalsGestureArm?.isOpener == true
                && escape.0.latestCompletionContextForTesting == "record_ref"
                && self.recordLog(escapeURL).contains(escapeCompletionCall)
                && escape.0.analysisSettledForTesting
        }
        XCTAssertNil(escape.0.completionResponse)
        let escapeResponse = try XCTUnwrap(escape.0.latestCompletionResponseForTesting)
        XCTAssertEqual(escapeResponse.context, "record_ref")
        XCTAssertEqual(escapeResponse.query, "")
        XCTAssertEqual(escapeResponse.cursor, expectedCursor)
        XCTAssertEqual(escapeResponse.replacement.start, expectedCursor - 1)
        XCTAssertEqual(escapeResponse.replacement.end, expectedCursor)
        XCTAssertTrue(escapeResponse.candidates.isEmpty)
        XCTAssertTrue(escape.0.relationEqualsOpenerRestorable)
        XCTAssertNil(escape.1.routeKeyDown(escapeEvent()))
        XCTAssertEqual(escape.2.string, emptyPre + ",")
        XCTAssertNil(escape.0.equalsGestureArm)
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(escapeURL)).isEmpty)

        let doubled = makeHostedEditor(text: pre)
        defer { doubled.3.orderOut(nil) }
        doubled.0.processClient = try processClient(
            recordURL: makeRecordURL(), extra: recordAssist)
        XCTAssertNotNil(
            typeKey(
                commaEvent(timestamp: 1.0),
                into: doubled.2,
                model: doubled.0,
                controller: doubled.1
            )
        )
        await waitUntil {
            doubled.2.string == plus && doubled.0.equalsGestureArm?.isOpener == true
        }
        XCTAssertNil(
            typeKey(
                commaEvent(timestamp: 1.1),
                into: doubled.2,
                model: doubled.0,
                controller: doubled.1
            )
        )
        await waitUntil {
            doubled.2.string == pre + "," && doubled.0.equalsProbe == nil
        }
        XCTAssertNil(doubled.0.equalsGestureArm)

        let populated = makeHostedEditor(text: pre)
        defer { populated.3.orderOut(nil) }
        populated.0.processClient = try processClient(
            recordURL: makeRecordURL(), extra: recordAssist)
        XCTAssertNotNil(
            typeKey(commaEvent(), into: populated.2, model: populated.0, controller: populated.1)
        )
        await waitUntil {
            populated.0.recordCompletionSurface == .recordRefList
                && populated.0.equalsGestureArm?.isOpener == true
        }
        XCTAssertFalse(populated.0.relationEqualsOpenerRestorable)
        XCTAssertFalse(populated.0.restoreRelationEqualsOpener(key: " "))
        XCTAssertNotNil(populated.1.routeKeyDown(spaceEvent()))
        XCTAssertEqual(populated.2.string, plus)

        let undo = makeHostedEditor(text: pre)
        defer { undo.3.orderOut(nil) }
        undo.0.processClient = try processClient(
            recordURL: makeRecordURL(), extra: recordAssist)
        XCTAssertNotNil(
            typeKey(commaEvent(), into: undo.2, model: undo.0, controller: undo.1)
        )
        await waitUntil { undo.2.string == plus }
        undo.2.undoManager?.undo()
        XCTAssertEqual(undo.2.string, pre + ",")

        let pasteURL = makeRecordURL()
        let paste = makeHostedEditor(text: pre)
        defer { paste.3.orderOut(nil) }
        paste.0.processClient = try processClient(recordURL: pasteURL, extra: recordAssist)
        paste.2.insertText(",", replacementRange: paste.2.selectedRange())
        paste.0.plainDraft = paste.2.string
        paste.0.editorTextDidChange(cursorUTF8Offset: paste.2.string.utf8.count)
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(paste.2.string, pre + ",")
        let pasteLog = (try? String(contentsOf: pasteURL)) ?? ""
        XCTAssertTrue(
            nonCloseAliasRewriteCalls(in: pasteLog).isEmpty,
            "pasted comma must not ask Bob: \(pasteLog)"
        )

        let staleURL = makeRecordURL()
        let stale = makeHostedEditor(text: pre)
        defer { stale.3.orderOut(nil) }
        stale.0.processClient = try processClient(
            recordURL: staleURL,
            extra: [
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_REWRITE_DELAY_SECONDS": "0.4",
            ]
        )
        XCTAssertNotNil(
            typeKey(
                commaEvent(timestamp: 1.0),
                into: stale.2,
                model: stale.0,
                controller: stale.1
            )
        )
        XCTAssertNotNil(
            typeKey(
                keyEvent(keyCode: 7, characters: "x", timestamp: 1.05),
                into: stale.2,
                model: stale.0,
                controller: stale.1
            )
        )
        await waitUntil { !stale.0.rewriteInFlightForTesting }
        XCTAssertEqual(stale.2.string, pre + ",x")
        XCTAssertEqual(stale.0.plainDraft, pre + ",x")

        let tipURL = makeRecordURL()
        let tip = makeHostedEditor(text: pre)
        defer { tip.3.orderOut(nil) }
        tip.0.processClient = try processClient(
            recordURL: tipURL,
            extra: [
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS": "0.15",
            ]
        )
        XCTAssertNotNil(
            typeKey(plusEvent(), into: tip.2, model: tip.0, controller: tip.1)
        )
        await waitUntil {
            tip.0.recordCompletionSurface == .recordRefList
                && tip.0.presentedAliasTip?.id == CaptureAliasLesson.recordRef
        }
        XCTAssertEqual(tip.0.presentedAliasTip?.positionPhrase, "on a record note")
        XCTAssertTrue(tip.0.completionListHostsAliasTip)
    }

    func testRecordNoteCommaRestoreWorksBeforeTheEmptyCompletionSettles() async throws {
        let pre = "@single/only\n- note "
        let plus = "@single/only\n- note +"
        let logURL = makeRecordURL()
        let (model, controller, textView, panel) = makeHostedEditor(text: pre)
        defer { panel.orderOut(nil) }
        model.processClient = try processClient(
            recordURL: logURL,
            extra: [
                "FAKE_BOB_RECORD_ASSIST": "1",
                "FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS": "0.4",
            ]
        )
        XCTAssertNotNil(typeKey(commaEvent(), into: textView, model: model, controller: controller))
        await waitUntil {
            textView.string == plus
                && model.equalsGestureArm?.isOpener == true
                && self.recordLog(logURL).contains("argv=capture-complete")
        }
        XCTAssertFalse(model.analysisSettledForTesting)
        XCTAssertNil(controller.routeKeyDown(spaceEvent()))
        XCTAssertEqual(textView.string, pre + ", ")
        XCTAssertNil(model.equalsGestureArm)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(textView.string, pre + ", ")
        XCTAssertEqual(model.plainDraft, pre + ", ")
        XCTAssertTrue(mutationCaptureCalls(in: recordLog(logURL)).isEmpty)
    }

    private func commaEvent(
        timestamp: TimeInterval = 1.0,
        isRepeat: Bool = false
    ) -> NSEvent {
        keyEvent(keyCode: 43, characters: ",", timestamp: timestamp, isRepeat: isRepeat)
    }

    private func plusEvent(timestamp: TimeInterval = 1.0) -> NSEvent {
        keyEvent(keyCode: 24, characters: "+", modifiers: .shift, timestamp: timestamp)
    }

    func testTypedSemicolonProbeRequiresPendingSemicolon() {
        let event = semicolonEvent(timestamp: 1.1)
        XCTAssertNil(CaptureKeyCommandRouter.typedEqualsProbeKey(event: event, modifiers: []))
        XCTAssertEqual(
            CaptureKeyCommandRouter.typedEqualsProbeKey(
                event: event,
                modifiers: [],
                pendingFirstKey: ";"
            ),
            ";"
        )
    }
}
