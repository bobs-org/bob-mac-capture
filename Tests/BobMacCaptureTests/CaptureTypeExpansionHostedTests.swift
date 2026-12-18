import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted unique-prefix expansion: Bob's `auto_apply` lands only after one
/// live typed key, Backspace peels it and reopens the menu, ⌘Z restores the
/// literal, and a Return in flight never submits the unexpanded draft.
/// `fake-bob` serves real fixtures from `generate-task-type-fixtures.sh`
/// (types BUILD, FIX, FIXUP, PREFIX, DEEP WORK, WRITE).
@MainActor
final class CaptureTypeExpansionHostedTests: XCTestCase {
    func testHashUniquePrefixExpandsAfterOneTypedKey() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }

        typeKey("b", hosted)

        await waitUntil { hosted.model.plainDraft == "#build " }
        XCTAssertEqual(hosted.textView.string, "#build ")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 7, length: 0))
        XCTAssertEqual(hosted.model.collapsedSelectionUTF8Offset(), 7)
        XCTAssertNil(hosted.model.completionResponse)
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.context, "task_type")
        XCTAssertEqual(arm.literalDraft, "#b")
        XCTAssertEqual(arm.peelText, "#")
        XCTAssertEqual(arm.peelRange, NSRange(location: 0, length: 7))
        XCTAssertNil(arm.overtype)
        // BUILD has no configured lead: the expansion stays marker-only.
        XCTAssertNil(arm.lead)
        XCTAssertFalse(arm.leadApplied)
        XCTAssertNil(hosted.model.typeLeadPeelForTests())
        XCTAssertFalse(hosted.record.contains("argv=capture --format json"))
    }

    func testStartAndPastNamesExpandWithoutASpace() async throws {
        for (draft, expanded, peel) in [("=", "=build", ""), ("x=", "x=build", "")] {
            let hosted = try makeHostedEditor(draft: draft)
            defer { hosted.panel.orderOut(nil) }

            typeKey("b", hosted)

            await waitUntil { hosted.model.plainDraft == expanded }
            XCTAssertEqual(hosted.textView.string, expanded, draft)
            XCTAssertEqual(
                hosted.textView.selectedRange(),
                NSRange(location: (expanded as NSString).length, length: 0),
                draft
            )
            let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests(), draft)
            XCTAssertEqual(arm.overtype, "uild", draft)
            XCTAssertEqual(arm.peelText, peel, draft)
            XCTAssertEqual(arm.peeledDraft, draft, draft)
        }
    }

    func testBackspacePeelsAndReopensTheMenu() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)
        await waitUntil { hosted.model.typeExpansionArmForTests() != nil }
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "#")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 1, length: 0))
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "#")
        sync(hosted)

        await waitUntil { hosted.model.completionResponse?.context == "task_type" }
        XCTAssertEqual(hosted.model.plainDraft, "#")
        XCTAssertEqual(hosted.model.completionResponse?.candidates.first?.name, "BUILD")

        // The peel is one native edit: Undo puts the expansion back.
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "#build ")
    }

    func testPeelNeverReExpands() async throws {
        // `#bu` expands to BUILD and peels to `#b`, which Bob would expand
        // again for a typed key. The peel is no typed key, and it suppresses
        // the restored draft besides.
        let hosted = try makeHostedEditor(draft: "#b")
        defer { hosted.panel.orderOut(nil) }
        typeKey("u", hosted)
        await waitUntil { hosted.model.plainDraft == "#build " }
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.peelText, "#b")
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "#b")
        sync(hosted)

        await waitUntil { hosted.model.completionResponse?.autoApply != nil }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "#b")
        XCTAssertEqual(hosted.textView.string, "#b")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.completionResponse?.candidates.first?.name, "BUILD")
    }

    func testCommandZRestoresTheLiteralWithoutReExpanding() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)
        await waitUntil { hosted.model.plainDraft == "#build " }

        // No manual group close: when the reply shared this wake-up's
        // run-loop pass, closing and reopening the open event group would
        // leave an empty group on top for undo() to pop as a no-op.
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "#b")
        sync(hosted)
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "#b")

        await waitUntil { hosted.model.completionResponse?.autoApply != nil }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "#b")
        XCTAssertEqual(hosted.textView.string, "#b")
    }

    func testPasteAndMarkedTextDoNotExpand() async throws {
        // Paste: the edit has no live key-down behind it.
        let pasted = try makeHostedEditor(draft: "#")
        defer { pasted.panel.orderOut(nil) }
        pasted.textView.insertText("b", replacementRange: pasted.textView.selectedRange())
        sync(pasted)
        await waitUntil { pasted.model.completionResponse?.autoApply != nil }
        try await settle()
        XCTAssertEqual(pasted.model.plainDraft, "#b")
        XCTAssertNil(pasted.model.typeExpansionArmForTests())

        // IME: the key-down records, but the editor is composing when Bob
        // answers, so the native splice declines and the menu stays.
        let composing = try makeHostedEditor(draft: "#")
        defer { composing.panel.orderOut(nil) }
        XCTAssertNotNil(composing.controller.routeKeyDown(keyEvent(characters: "b")))
        composing.textView.setMarkedText(
            "b",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: composing.textView.selectedRange()
        )
        XCTAssertTrue(composing.textView.hasMarkedText())
        sync(composing)
        await waitUntil { composing.model.completionResponse?.autoApply != nil }
        try await settle()
        XCTAssertEqual(composing.textView.string, "#b")
        XCTAssertNil(composing.model.typeExpansionArmForTests())

        // A key-down whose edit differs (a selection replaced) records nothing.
        let replaced = try makeHostedEditor(draft: "#x")
        defer { replaced.panel.orderOut(nil) }
        replaced.textView.setSelectedRange(NSRange(location: 1, length: 1))
        XCTAssertNotNil(replaced.controller.routeKeyDown(keyEvent(characters: "b")))
        replaced.textView.insertText("b", replacementRange: NSRange(location: 1, length: 1))
        sync(replaced)
        await waitUntil { replaced.model.completionResponse?.autoApply != nil }
        try await settle()
        XCTAssertEqual(replaced.model.plainDraft, "#b")
    }

    func testCaretMoveBeforeTheReplyDoesNotExpand() async throws {
        let hosted = try makeHostedEditor(draft: "#", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)

        hosted.textView.setSelectedRange(NSRange(location: 0, length: 0))
        hosted.model.editorSelection = AttributedTextSelection(
            insertionPoint: hosted.model.attributedDraft.startIndex)
        hosted.model.editorSelectionDidChange(cursorUTF8Offset: 0)

        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertEqual(hosted.model.plainDraft, "#b")
        XCTAssertEqual(hosted.textView.string, "#b")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    func testStaleReplyYieldsToTheLatestTypedKey() async throws {
        let hosted = try makeHostedEditor(draft: "#", completionDelay: "0.3")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)
        typeKey("u", hosted)

        await waitUntil { hosted.model.plainDraft == "#build " }
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.literalDraft, "#bu")
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.peelText, "#b")
    }

    func testHideMidFlightDropsTheExpansion() async throws {
        let hosted = try makeHostedEditor(draft: "#", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)

        hosted.model.prepareForDismissal()

        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertEqual(hosted.textView.string, "#b")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    func testReturnInFlightActsAsTabAndNeverSubmitsTheTypedPrefix() async throws {
        let hosted = try makeHostedEditor(draft: "#", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.installCompatibleCaptureGrammarForTests()
        typeKey("b", hosted)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.heldTypeExpansionReturnForTesting)
        XCTAssertEqual(hosted.textView.string, "#b")

        await waitUntil(timeout: 10) { hosted.model.plainDraft == "#build " }
        try await settle()
        XCTAssertTrue(hosted.writes.isEmpty)
        XCTAssertEqual(hosted.textView.string, "#build ")
        XCTAssertFalse(hosted.model.heldTypeExpansionReturnForTesting)
        XCTAssertNotNil(hosted.model.typeExpansionArmForTests())
    }

    func testArmedTabWithoutLeadIsConsumed() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)
        await waitUntil { hosted.model.typeExpansionArmForTests() != nil }

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(hosted.textView.string, "#build ")
        XCTAssertEqual(hosted.model.plainDraft, "#build ")
        XCTAssertNotNil(hosted.model.typeExpansionArmForTests())
        XCTAssertNil(hosted.model.typeLeadPeelForTests())
    }

    func testLeadBearingUniquePrefixTypesItsLeadAndTabIsConsumed() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("w", hosted)
        await waitUntil { hosted.model.plainDraft == "#write Write " }

        // One typed key lands the marker and Bob's lead; the caret follows the lead.
        XCTAssertEqual(hosted.textView.string, "#write Write ")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 13, length: 0))
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertTrue(arm.leadApplied)
        XCTAssertEqual(arm.draft, "#write ")
        XCTAssertEqual(arm.literalDraft, "#w")
        XCTAssertEqual(arm.leadAppliedDraft, "#write Write ")
        XCTAssertEqual(arm.leadAppliedCaretUTF16, 13)
        XCTAssertEqual(
            hosted.model.typeLeadPeelForTests()?.range, NSRange(location: 7, length: 6))
        XCTAssertNil(hosted.model.completionResponse)
        XCTAssertTrue(hosted.model.typeExpansionArmedForKeys)
        XCTAssertTrue(hosted.model.typeExpansionLeadAppliedForKeys)
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(hosted.textView.string, "#write Write ")
        XCTAssertEqual(hosted.model.plainDraft, "#write Write ")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 13, length: 0))
        XCTAssertTrue(hosted.model.typeExpansionArmForTests()?.leadApplied == true)
        XCTAssertNotNil(hosted.model.typeLeadPeelForTests())
    }

    func testLeadBackspaceThenExpansionBackspaceReopensWithoutReexpanding() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("w", hosted)
        await waitUntil { hosted.model.plainDraft == "#write Write " }

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "#write ")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 7, length: 0))
        XCTAssertFalse(hosted.model.typeExpansionArmForTests()?.leadApplied ?? true)
        XCTAssertNil(hosted.model.typeLeadPeelForTests())
        sync(hosted)
        // The marker-only arm is live again, but the landed lead spent the
        // Return grace: Return on `#write ` submits as usual.
        XCTAssertTrue(hosted.model.typeExpansionArmedForKeys)
        XCTAssertFalse(hosted.model.typeExpansionLeadAppliedForKeys)
        XCTAssertFalse(hosted.model.typeExpansionReturnGraceActive)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "#")
        sync(hosted)
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "#")
        await waitUntil { hosted.model.completionResponse?.context == "task_type" }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "#")
        XCTAssertEqual(hosted.textView.string, "#")
    }

    func testSeparatedSuffixBackspaceRestoresParkedMarkerCaret() async throws {
        let hosted = try makeHostedEditor(draft: "# stranded", caretUTF16: 1)
        defer { hosted.panel.orderOut(nil) }

        typeKey("f", hosted)
        await waitUntil { hosted.model.plainDraft == "#fix Fix stranded" }
        XCTAssertEqual(hosted.textView.string, "#fix Fix stranded")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 9, length: 0))

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "#fix stranded")
        XCTAssertEqual(
            hosted.textView.selectedRange(),
            NSRange(location: 4, length: 0),
            "the caret returns to Bob's parked marker position before the separator"
        )
        sync(hosted)
        XCTAssertFalse(hosted.model.typeExpansionArmForTests()?.leadApplied ?? true)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "# stranded")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 1, length: 0))
        sync(hosted)
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "# stranded")
    }

    func testCommandZUndoesLeadThenExpansionAndDoesNotReexpand() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("w", hosted)
        await waitUntil { hosted.model.plainDraft == "#write Write " }

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "#write ")
        sync(hosted)
        XCTAssertFalse(hosted.model.typeExpansionArmForTests()?.leadApplied ?? true)

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "#w")
        sync(hosted)
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "#w")
        await waitUntil { hosted.model.completionResponse?.autoApply != nil }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "#w")
        XCTAssertEqual(hosted.textView.string, "#w")
    }

    func testLeadExpansionAbsorbsOneSpaceAndTypesLettersNormally() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("w", hosted)
        await waitUntil { hosted.model.plainDraft == "#write Write " }

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(characters: " ")))
        XCTAssertEqual(hosted.textView.string, "#write Write ")
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.absorbLeadSpace, false)
        typeKey("x", hosted)
        XCTAssertEqual(hosted.textView.string, "#write Write x")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertNil(hosted.model.typeLeadPeelForTests())
    }

    /// ⌃B (AppKit's `moveBackward:`) steps off the untouched lead, so later
    /// Backspaces delete the lead one character at a time instead of peeling it.
    func testControlBThenBackspaceDeletesTheLeadOneCharacterAtATime() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("w", hosted)
        await waitUntil { hosted.model.plainDraft == "#write Write " }

        let controlB = keyEvent(keyCode: 11, modifiers: .control, characters: "\u{02}")
        XCTAssertNotNil(hosted.controller.routeKeyDown(controlB))
        hosted.textView.moveBackward(nil)
        syncSelection(hosted)
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 12, length: 0))
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertNil(hosted.model.typeLeadPeelForTests())

        for expected in ["#write Writ ", "#write Wri ", "#write Wr ", "#write W ", "#write  "] {
            XCTAssertFalse(hosted.controller.perform(.deleteBackward), expected)
            hosted.textView.deleteBackward(nil)
            sync(hosted)
            XCTAssertEqual(hosted.textView.string, expected)
        }
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 7, length: 0))
        try await settle()
        XCTAssertEqual(hosted.textView.string, "#write  ")
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testBackspaceThenTabReinsertsTheLeadOnTheParkedArm() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("w", hosted)
        await waitUntil { hosted.model.plainDraft == "#write Write " }

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        sync(hosted)
        XCTAssertEqual(hosted.textView.string, "#write ")
        XCTAssertFalse(hosted.model.typeExpansionArmForTests()?.leadApplied ?? true)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(hosted.textView.string, "#write Write ")
        XCTAssertTrue(hosted.model.typeExpansionArmForTests()?.leadApplied == true)
    }

    func testLeadReturnInsideGraceIsConsumed() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("w", hosted)
        await waitUntil { hosted.model.plainDraft == "#write Write " }

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        XCTAssertEqual(hosted.textView.string, "#write Write ")
    }

    func testRouteFirstAndChildLeadExpansionsUseBobOffsets() async throws {
        let routed = try makeHostedEditor(draft: "@sase #")
        defer { routed.panel.orderOut(nil) }
        typeKey("w", routed)
        await waitUntil { routed.model.plainDraft == "@sase #write Write " }
        XCTAssertEqual(routed.textView.string, "@sase #write Write ")

        let childDraft = "#\n- check the lexer"
        let child = try makeHostedEditor(draft: childDraft, caretUTF16: 1)
        defer { child.panel.orderOut(nil) }
        typeKey("w", child)
        await waitUntil { child.model.plainDraft == "#write Write \n- check the lexer" }
        XCTAssertEqual(child.textView.string, "#write Write \n- check the lexer")
        XCTAssertEqual(child.textView.selectedRange(), NSRange(location: 13, length: 0))
        // The marker carried no trailing space, but the lead ends in one.
        XCTAssertNil(child.controller.routeKeyDown(keyEvent(characters: " ")))
        XCTAssertEqual(child.textView.string, "#write Write \n- check the lexer")
        // Backspace peels the lead word and its trailing space in one edit,
        // the same span the menu's lead peel removes.
        XCTAssertTrue(child.controller.perform(.deleteBackward))
        XCTAssertEqual(child.textView.string, "#write \n- check the lexer")
        XCTAssertEqual(child.textView.selectedRange(), NSRange(location: 7, length: 0))
    }

    func testLeadReturnVariantsNeverSubmitAtAnyPace() async throws {
        for modifiers in [NSEvent.ModifierFlags(), .control, .command] {
            let hosted = try makeHostedEditor(draft: "#")
            defer { hosted.panel.orderOut(nil) }
            typeKey("w", hosted)
            // A fresh parse and a matching grammar stamp would let a routed
            // submit write, so only the lead arm can keep `writes` empty.
            await waitUntil {
                hosted.model.plainDraft == "#write Write "
                    && hosted.model.latestParse?.input == hosted.model.plainDraft
                    && !hosted.model.isPreviewing
            }
            hosted.model.installCompatibleCaptureGrammarForTests()
            try await Task.sleep(nanoseconds: 450_000_000)
            XCTAssertFalse(hosted.model.typeExpansionReturnGraceActive)

            XCTAssertNil(
                hosted.controller.routeKeyDown(
                    keyEvent(keyCode: 36, modifiers: modifiers, characters: "\r")
                )
            )
            XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
            XCTAssertEqual(hosted.textView.string, "#write Write ")
        }
    }

    func testHeldReturnLandsLeadAndNeverSubmits() async throws {
        let hosted = try makeHostedEditor(draft: "#", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.installCompatibleCaptureGrammarForTests()
        typeKey("w", hosted)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.heldTypeExpansionReturnForTesting)
        await waitUntil(timeout: 10) { hosted.model.plainDraft == "#write Write " }
        try await settle()
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        XCTAssertEqual(hosted.textView.string, "#write Write ")
        XCTAssertFalse(hosted.model.heldTypeExpansionReturnForTesting)
    }

    func testReturnWithinGraceActsAsTab() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.installCompatibleCaptureGrammarForTests()
        typeKey("b", hosted)
        await waitUntil { hosted.model.typeExpansionArmForTests() != nil }

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertEqual(hosted.textView.string, "#build ")
        XCTAssertTrue(hosted.writes.isEmpty)
        XCTAssertNotNil(hosted.model.typeExpansionArmForTests())
    }

    func testReturnAfterGraceSubmitsTheExpandedDraft() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)
        // Submit needs a fresh parse of the expanded draft and a matching grammar stamp.
        await waitUntil {
            hosted.model.typeExpansionArmForTests() != nil
                && hosted.model.latestParse?.input == hosted.model.plainDraft
                && !hosted.model.isPreviewing
        }
        hosted.model.installCompatibleCaptureGrammarForTests()
        hosted.model.setTypeExpansionAppliedAtForTests(
            ProcessInfo.processInfo.systemUptime - TypeExpansionTiming.returnGrace - 0.05
        )

        XCTAssertFalse(hosted.model.typeExpansionReturnGraceActive)
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        await waitUntil(timeout: 10) { !hosted.writes.isEmpty && !hosted.model.isSubmitting }
        XCTAssertEqual(hosted.writes.count, 1, hosted.record)
        XCTAssertTrue(
            hosted.writes.first?.hasSuffix("-- #build ") == true, hosted.record)
    }

    func testStartNameOvertypeAbsorbsRemainingLettersCaseInsensitively() async throws {
        let hosted = try makeHostedEditor(draft: "=")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)
        await waitUntil { hosted.model.plainDraft == "=build" }
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.remainingOvertype, "uild")

        for letter in ["U", "i", "L", "d"] {
            XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(characters: letter)), letter)
            XCTAssertEqual(hosted.textView.string, "=build", letter)
            XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 6, length: 0), letter)
        }
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.remainingOvertype, "")

        typeKey("x", hosted)
        XCTAssertEqual(hosted.textView.string, "=buildx")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    func testHashAbsorbsOneTrailingSpaceAndNoLetters() async throws {
        let hosted = try makeHostedEditor(draft: "#")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)
        await waitUntil { hosted.model.plainDraft == "#build " }

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(characters: " ")))
        XCTAssertEqual(hosted.textView.string, "#build ")
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.absorbTrailingSpace, false)

        typeKey("x", hosted)
        XCTAssertEqual(hosted.textView.string, "#build x")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    func testReturnHeldInFlightIsDroppedWhenTheDraftChanges() async throws {
        let hosted = try makeHostedEditor(draft: "#", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        typeKey("b", hosted)
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.heldTypeExpansionReturnForTesting)

        hosted.textView.insertText(" ", replacementRange: hosted.textView.selectedRange())
        sync(hosted)
        XCTAssertFalse(hosted.model.heldTypeExpansionReturnForTesting)

        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertTrue(hosted.writes.isEmpty)
    }

    // MARK: - Helpers

    private struct Hosted {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let textView: NSTextView
        let panel: NSPanel
        let recordURL: URL

        var record: String { (try? String(contentsOf: recordURL)) ?? "" }
        var writes: [Substring] {
            record.split(separator: "\n").filter {
                $0.hasPrefix("argv=capture --format json") && !$0.contains("--dry-run")
            }
        }
    }

    private func makeHostedEditor(
        draft: String,
        caretUTF16: Int? = nil,
        completionDelay: String? = nil
    ) throws -> Hosted {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_TYPE_EXPANSION": "1",
        ]
        if let completionDelay {
            environment["FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS"] = completionDelay
        }
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: environment
            ),
            debounceNanoseconds: 0
        )
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.string = draft
        let selectedUTF16 = caretUTF16 ?? (draft as NSString).length
        textView.setSelectedRange(NSRange(location: selectedUTF16, length: 0))
        model.plainDraft = draft
        let selectedUTF8 = utf8Offset(in: draft, utf16Offset: selectedUTF16) ?? draft.utf8.count
        if let index = attributedStringIndex(in: model.attributedDraft, utf8Offset: selectedUTF8) {
            model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
        panel.contentView = textView
        XCTAssertTrue(panel.makeFirstResponder(textView))
        return Hosted(
            model: model,
            controller: controller,
            textView: textView,
            panel: panel,
            recordURL: recordURL
        )
    }

    /// One physical key: the key-down passes through routing, AppKit inserts
    /// it, and the editor binding mirrors the text (never `setPlainDraft`,
    /// which is a programmatic write).
    private func typeKey(_ key: String, _ hosted: Hosted) {
        XCTAssertNotNil(hosted.controller.routeKeyDown(keyEvent(characters: key)), key)
        hosted.textView.insertText(key, replacementRange: hosted.textView.selectedRange())
        sync(hosted)
    }

    private func sync(_ hosted: Hosted) {
        let text = hosted.textView.string
        let location = hosted.textView.selectedRange().location
        let caret = utf8Offset(in: text, utf16Offset: location) ?? text.utf8.count
        hosted.model.attributedDraft = AttributedString(text)
        if let index = attributedStringIndex(in: hosted.model.attributedDraft, utf8Offset: caret) {
            hosted.model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
        hosted.model.editorTextDidChange(cursorUTF8Offset: caret)
    }

    /// Mirrors a native caret move (no text change) into the model.
    private func syncSelection(_ hosted: Hosted) {
        let text = hosted.textView.string
        let location = hosted.textView.selectedRange().location
        let caret = utf8Offset(in: text, utf16Offset: location) ?? text.utf8.count
        if let index = attributedStringIndex(in: hosted.model.attributedDraft, utf8Offset: caret) {
            hosted.model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
        hosted.model.editorSelectionDidChange(cursorUTF8Offset: caret)
    }

    private func keyEvent(
        keyCode: UInt16 = 11,
        modifiers: NSEvent.ModifierFlags = [],
        characters: String
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    /// Lets any late reply land before asserting that nothing expanded.
    private func settle() async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return
            packageRoot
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
}
