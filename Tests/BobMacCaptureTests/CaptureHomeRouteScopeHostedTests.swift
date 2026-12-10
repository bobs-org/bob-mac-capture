import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted task-home route scopes (`@4` leaf projects, `@5` root notes, `@6`
/// projects, `@7` areas). Bob owns every kind, label, description, legend,
/// breadcrumb, role, and overtype; the panel defers the warm route cache,
/// presents Bob's header, rows, and empty states, and absorbs Bob's
/// `overtype` after a continuation-less home expansion. `fake-bob` serves
/// real fixtures from `Scripts/generate-home-scope-fixtures.sh` under
/// `FAKE_BOB_ROUTE_SCOPE=home` (menus) and `home-expand`.
@MainActor
final class CaptureHomeRouteScopeHostedTests: XCTestCase {
    // MARK: - Menus

    func testBareLeafScopeDefersToBobAndShowsItsHeaderAndHomeRows() async throws {
        let recordURL = temporaryURL()
        let model = try menuModel(recordURL: recordURL)
        installTargetCache(on: model)

        type("@4", into: model)
        await waitUntil { model.completionResponse?.routeScope?.key == "4" }

        XCTAssertTrue(
            recordLog(recordURL).contains(
                "argv=capture-complete --all-tasks --cursor 2 --format json -- @4\n"
            )
        )
        XCTAssertTrue(model.completionVisible)
        let presentation = try XCTUnwrap(model.routeScopeMenuPresentation())
        XCTAssertEqual(presentation.title, "Leaf projects")
        XCTAssertEqual(presentation.description, "Projects that report under another project")
        XCTAssertEqual(presentation.legend.filter(\.isActive).map(\.text), ["4 Leaf projects"])
        XCTAssertEqual(
            presentation.accessibilityLabel,
            "Leaf projects menu, Projects that report under another project, 6 results"
        )

        let monitor = try row("sase_monitor", in: model)
        XCTAssertEqual(monitor.primaryText, "sase_monitor")
        XCTAssertEqual(monitor.secondaryText, "dev › sase")
        XCTAssertEqual(monitor.detailText, "Watch long commands without blocking a turn")
        XCTAssertEqual(monitor.badges, ["project", "wip"])
        XCTAssertNil(monitor.roleBadge)
        XCTAssertTrue(monitor.accessibilityLabel.contains("under dev, sase"))
        XCTAssertTrue(monitor.accessibilityLabel.contains("leaf role"))
    }

    func testProjectsScopeMarksRootProjectsWithTheRootPill() async throws {
        let model = try menuModel(recordURL: temporaryURL())
        type("@6", into: model)
        await waitUntil { model.completionResponse?.routeScope?.kind == "project" }

        XCTAssertEqual(model.routeScopeMenuPresentation()?.title, "Projects")
        XCTAssertNil(model.routeScopeMenuPresentation()?.broader)
        XCTAssertEqual(try row("sase_blog", in: model).roleBadge, "root")
        XCTAssertEqual(try row("sase_blog", in: model).secondaryText, "dev › sase")
        XCTAssertEqual(try row("bob", in: model).roleBadge, "root")
        XCTAssertNil(try row("bob_git", in: model).roleBadge)
        XCTAssertEqual(try row("bob_git", in: model).secondaryText, "dev › bob")
    }

    func testRootAndAreaScopesListInboxAreasWithoutRestatingTheRole() async throws {
        let model = try menuModel(recordURL: temporaryURL())
        type("@5", into: model)
        await waitUntil { model.completionResponse?.routeScope?.kind == "root" }
        XCTAssertEqual(model.routeScopeMenuPresentation()?.title, "Root notes")
        XCTAssertEqual(
            model.completionResponse?.candidates.map(\.route),
            ["mac_inbox", "cash", "dev", "job", "bob", "job_2026", "sase", "sase_blog"]
        )
        XCTAssertNil(try row("sase_blog", in: model).roleBadge)
        XCTAssertNil(try row("mac_inbox", in: model).secondaryText)
        XCTAssertEqual(try row("mac_inbox", in: model).badges, ["inbox"])

        type("@7", into: model)
        await waitUntil { model.completionResponse?.routeScope?.kind == "area" }
        XCTAssertEqual(model.routeScopeMenuPresentation()?.title, "Areas")
        XCTAssertEqual(
            model.completionResponse?.candidates.map(\.route),
            ["mac_inbox", "cash", "dev", "job"]
        )
        XCTAssertEqual(try row("cash", in: model).detailText, "Money in and out")
    }

    func testEmptyLeafScopeStaysOpenAndNamesTheBroaderDigit() async throws {
        let model = try menuModel(recordURL: temporaryURL())
        installTargetCache(on: model)

        type("@4xyz", into: model)
        await waitUntil { model.completionResponse?.routeScope?.key == "4" }

        XCTAssertEqual(model.completionResponse?.candidates.count, 0)
        XCTAssertTrue(model.completionVisible)
        XCTAssertTrue(model.completionShellVisible)
        XCTAssertNil(model.selectedCompletionIndex)
        let presentation = try XCTUnwrap(model.routeScopeMenuPresentation())
        XCTAssertEqual(presentation.emptyStateText, "No leaf projects match “xyz”")
        XCTAssertEqual(presentation.broaderHint, "Try @6 for Projects")
        XCTAssertEqual(presentation.legend.count, 7)
        XCTAssertFalse(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "@4xyz")

        type("@7xyz", into: model)
        await waitUntil { model.completionResponse?.routeScope?.key == "7" }
        XCTAssertEqual(model.routeScopeMenuPresentation()?.broaderHint, "Try @5 for Root notes")

        type("@5xyz", into: model)
        await waitUntil { model.completionResponse?.routeScope?.key == "5" }
        XCTAssertEqual(
            model.routeScopeMenuPresentation()?.emptyStateText, "No root notes match “xyz”")
        XCTAssertNil(model.routeScopeMenuPresentation()?.broaderHint)
    }

    func testAcceptingAHomeRowInsertsTheBareStemAndOpensNoMenu() async throws {
        let recordURL = temporaryURL()
        let model = try menuModel(recordURL: recordURL)
        installTargetCache(on: model)

        type("@4mon", into: model)
        await waitUntil {
            model.completionResponse?.routeScope?.key == "4"
                && model.selectedCompletionIndex == 0
        }
        XCTAssertEqual(model.completionResponse?.candidates.first?.matchKind, "segment")
        XCTAssertEqual(try row("sase_monitor", in: model).primaryMatchRange, 5..<8)

        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "@sase_monitor")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 13)
        XCTAssertNil(model.completionResponse)
        await waitUntil {
            self.recordLog(recordURL).contains(
                "argv=capture-parse --format json -- @sase_monitor\n")
        }
        XCTAssertFalse(
            recordLog(recordURL).contains("argv=capture-complete --all-tasks --cursor 13")
        )
    }

    // MARK: - Expansion and absorption

    func testSegmentOvertypeAbsorbsTheRestOfTheLeafStem() async throws {
        let hosted = try makeHostedEditor(draft: "@4mo")
        defer { hosted.panel.orderOut(nil) }

        typeKey("n", hosted)

        await waitUntil { hosted.model.plainDraft == "@sase_monitor" }
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 13, length: 0))
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.context, "route")
        XCTAssertEqual(arm.literalDraft, "@4mon")
        XCTAssertEqual(arm.peeledDraft, "@4mo")
        XCTAssertNil(arm.lead)
        XCTAssertFalse(arm.continuesIntoMenu)
        XCTAssertEqual(arm.overtype, "itor")
        XCTAssertEqual(arm.remainingOvertype, "itor")

        // Tab is consumed while armed: no menu row and no editor assist.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(hosted.textView.string, "@sase_monitor")

        // Fast typing past the expansion never leaves `@sase_monitoritor`.
        for letter in ["i", "T", "o", "R"] {
            XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(characters: letter)), letter)
            XCTAssertEqual(hosted.textView.string, "@sase_monitor", letter)
            XCTAssertEqual(
                hosted.textView.selectedRange(), NSRange(location: 13, length: 0), letter)
        }
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.remainingOvertype, "")

        // A home row opens no menu: the expanded draft is parsed only.
        await waitUntil {
            hosted.record.contains("argv=capture-parse --format json -- @sase_monitor\n")
        }
        XCTAssertFalse(
            hosted.record.contains(
                "argv=capture-complete --all-tasks --cursor 13 --format json -- @sase_monitor\n"
            )
        )
        XCTAssertNil(hosted.model.completionResponse)

        typeKey(" ", hosted)
        XCTAssertEqual(hosted.textView.string, "@sase_monitor ")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testOvertypeAbsorbsDashDigitsAndUnderscoresCaseInsensitively() async throws {
        let post = try makeHostedEditor(draft: "@4pos")
        defer { post.panel.orderOut(nil) }
        typeKey("t", post)
        await waitUntil { post.model.plainDraft == "@sase_blog_post-2027" }
        XCTAssertEqual(post.model.typeExpansionArmForTests()?.remainingOvertype, "-2027")
        for (key, keyCode) in [("-", 27), ("2", 19), ("0", 29), ("2", 19), ("7", 26)]
            as [(String, UInt16)]
        {
            XCTAssertNil(post.controller.routeKeyDown(keyEvent(keyCode: keyCode, characters: key)))
            XCTAssertEqual(post.textView.string, "@sase_blog_post-2027", key)
        }
        XCTAssertEqual(post.model.typeExpansionArmForTests()?.remainingOvertype, "")

        let job = try makeHostedEditor(draft: "@4jo")
        defer { job.panel.orderOut(nil) }
        typeKey("b", job)
        await waitUntil { job.model.plainDraft == "@job_email_recruiters" }
        XCTAssertEqual(
            job.model.typeExpansionArmForTests()?.remainingOvertype, "_email_recruiters")
        for (key, keyCode) in [("_", 27), ("E", 11), ("m", 11)] as [(String, UInt16)] {
            XCTAssertNil(job.controller.routeKeyDown(keyEvent(keyCode: keyCode, characters: key)))
            XCTAssertEqual(job.textView.string, "@job_email_recruiters", key)
        }
        XCTAssertEqual(job.model.typeExpansionArmForTests()?.remainingOvertype, "ail_recruiters")

        // A key that differs leaves absorption: it types normally.
        typeKey("x", job)
        XCTAssertEqual(job.textView.string, "@job_email_recruitersx")
        XCTAssertNil(job.model.typeExpansionArmForTests())
    }

    func testAreaStemPrefixExpansionAbsorbsItsOvertype() async throws {
        let hosted = try makeHostedEditor(draft: "@7")
        defer { hosted.panel.orderOut(nil) }
        typeKey("c", hosted)

        await waitUntil { hosted.model.plainDraft == "@cash" }
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.peeledDraft, "@7")
        XCTAssertFalse(arm.continuesIntoMenu)
        XCTAssertEqual(arm.remainingOvertype, "ash")
        for letter in ["a", "S", "h"] {
            XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(characters: letter)), letter)
            XCTAssertEqual(hosted.textView.string, "@cash", letter)
        }
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testBackspacePeelsToTheTypedQueryWithoutReExpanding() async throws {
        // `@4mon` peels to `@4mo`, which Bob would expand again for a typed
        // key. The peel is no typed key and suppresses that draft.
        let hosted = try makeHostedEditor(draft: "@4mo")
        defer { hosted.panel.orderOut(nil) }
        typeKey("n", hosted)
        await waitUntil { hosted.model.plainDraft == "@sase_monitor" }
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.peelText, "4mo")
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "@4mo")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 4, length: 0))
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "@4mo")
        sync(hosted)

        await waitUntil {
            hosted.model.completionResponse?.autoApply != nil
                && hosted.model.plainDraft == "@4mo"
        }
        try await settle()
        XCTAssertEqual(hosted.textView.string, "@4mo")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.routeScopeMenuPresentation()?.title, "Leaf projects")

        // The peel is one native edit: Undo puts the expansion back.
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "@sase_monitor")
    }

    func testCommandZRestoresTheTypedQueryWithoutReExpanding() async throws {
        let hosted = try makeHostedEditor(draft: "@4mo")
        defer { hosted.panel.orderOut(nil) }
        typeKey("n", hosted)
        await waitUntil { hosted.model.plainDraft == "@sase_monitor" }

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "@4mon")
        sync(hosted)
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "@4mon")

        await waitUntil {
            hosted.model.completionResponse?.autoApply != nil
                && hosted.model.plainDraft == "@4mon"
        }
        try await settle()
        XCTAssertEqual(hosted.textView.string, "@4mon")
        XCTAssertEqual(hosted.model.routeScopeMenuPresentation()?.title, "Leaf projects")
    }

    func testHomeArmKeepsTabAfterTheGrace() async throws {
        let hosted = try makeHostedEditor(draft: "@4mo")
        defer { hosted.panel.orderOut(nil) }
        typeKey("n", hosted)
        await waitUntil { hosted.model.plainDraft == "@sase_monitor" }
        hosted.model.setTypeExpansionAppliedAtForTests(
            ProcessInfo.processInfo.systemUptime - TypeExpansionTiming.returnGrace - 0.05
        )
        // A row with no continuation keeps the type rule: armed until moved.
        XCTAssertTrue(hosted.model.typeExpansionArmedForKeys)
        XCTAssertFalse(hosted.model.typeExpansionReturnGraceActive)
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(hosted.textView.string, "@sase_monitor")
    }

    func testHeldReturnInFlightNeverSubmitsTheScopeToken() async throws {
        let hosted = try makeHostedEditor(draft: "@4mo", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.installCompatibleCaptureGrammarForTests()
        typeKey("n", hosted)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.heldTypeExpansionReturnForTesting)
        XCTAssertEqual(hosted.textView.string, "@4mon")

        await waitUntil(timeout: 10) { hosted.model.plainDraft == "@sase_monitor" }
        await waitUntil { !hosted.model.heldTypeExpansionReturnForTesting }
        try await settle()
        // The held key resolves inside the Return grace as Tab on the armed
        // expansion: nothing submits, least of all the `@4mon` scope token.
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        XCTAssertEqual(hosted.textView.string, "@sase_monitor")
    }

    // MARK: - Races

    func testDelayedRepliesYieldToTheLatestTypedKey() async throws {
        // Both `@4mo` and `@4mon` would expand; only the latest key's may.
        let hosted = try makeHostedEditor(draft: "@4m", completionDelay: "0.3")
        defer { hosted.panel.orderOut(nil) }
        typeKey("o", hosted)
        typeKey("n", hosted)

        await waitUntil(timeout: 10) { hosted.model.plainDraft == "@sase_monitor" }
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.literalDraft, "@4mon")
        XCTAssertEqual(arm.peelText, "4mo")
        XCTAssertEqual(arm.remainingOvertype, "itor")
        try await settle()
        XCTAssertEqual(hosted.textView.string, "@sase_monitor")
    }

    func testAReorderedStaleReplyNeverReExpands() async throws {
        // `@4mo` answers last: its `auto_apply` (overtype `nitor`) belongs to
        // a draft the user already typed past, so it must not land.
        let hosted = try makeHostedEditor(
            draft: "@4m",
            slowDraft: "@4mo",
            slowSeconds: "0.8"
        )
        defer { hosted.panel.orderOut(nil) }
        typeKey("o", hosted)
        typeKey("n", hosted)

        await waitUntil(timeout: 10) { hosted.model.plainDraft == "@sase_monitor" }
        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertEqual(hosted.textView.string, "@sase_monitor")
        XCTAssertEqual(hosted.model.plainDraft, "@sase_monitor")
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.literalDraft, "@4mon")
        XCTAssertEqual(arm.remainingOvertype, "itor")
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testCaretMoveBeforeTheReplyDoesNotExpand() async throws {
        let hosted = try makeHostedEditor(draft: "@4mo", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        typeKey("n", hosted)

        hosted.textView.setSelectedRange(NSRange(location: 1, length: 0))
        syncSelection(hosted)

        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertEqual(hosted.textView.string, "@4mon")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    func testDotAliasThenRapidFourMonExpandsAndAbsorbs() async throws {
        let hosted = try makeHostedEditor(draft: "", completionDelay: "0.2")
        defer { hosted.panel.orderOut(nil) }

        typeKey(".", hosted, keyCode: 47)
        await waitUntil { hosted.textView.string == "@" && hosted.model.plainDraft == "@" }
        // `4`, `m`, `o`, and `n` land back to back, before Bob answers `@4`.
        typeKey("4", hosted, keyCode: 21)
        typeKey("m", hosted)
        typeKey("o", hosted)
        typeKey("n", hosted)

        await waitUntil(timeout: 10) { hosted.model.plainDraft == "@sase_monitor" }
        XCTAssertEqual(hosted.textView.string, "@sase_monitor")
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.literalDraft, "@4mon")
        XCTAssertEqual(arm.peeledDraft, "@4mo")
        XCTAssertEqual(arm.remainingOvertype, "itor")
        for letter in ["i", "t", "o", "r"] {
            XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(characters: letter)), letter)
        }
        XCTAssertEqual(hosted.textView.string, "@sase_monitor")
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testBareHomeDigitNeverExpandsAndUnderlinesBobsAccelerators() async throws {
        let hosted = try makeHostedEditor(draft: "@")
        defer { hosted.panel.orderOut(nil) }
        typeKey("4", hosted, keyCode: 21)

        await waitUntil { hosted.model.completionResponse?.routeScope?.kind == "leaf" }
        let rows = try XCTUnwrap(hosted.model.completionResponse?.candidates)
        XCTAssertEqual(rows.map(\.accelerator), ["g", "j", "a", "p", "me", "mo"])
        let monitor = hosted.model.rowContent(for: rows[5])
        XCTAssertEqual(monitor.primaryText, "sase_monitor")
        XCTAssertEqual(monitor.acceleratorRange, 5..<7)
        XCTAssertEqual(monitor.secondaryText, "dev › sase")
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "@4")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    // MARK: - Menu helpers

    private func menuModel(recordURL: URL) throws -> CapturePanelModel {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_ROUTE_SCOPE": "home",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        return model
    }

    private func type(_ draft: String, into model: CapturePanelModel) {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
    }

    private func row(_ route: String, in model: CapturePanelModel) throws -> CompletionRowContent {
        let candidate = try XCTUnwrap(
            model.completionResponse?.candidates.first { $0.route == route }, route)
        return model.rowContent(for: candidate)
    }

    /// Warm cache rows that would answer an unscoped `@` locally. Scoped
    /// drafts must still go to Bob.
    private func installTargetCache(on model: CapturePanelModel) {
        let targets = ["sase_monitor", "sase_memory", "bob_git", "cash"].map { stem in
            CaptureTarget(
                route: stem,
                name: stem,
                label: "\(stem).md",
                kind: stem == "cash" ? "area" : "project",
                relativePath: "\(stem).md"
            )
        }
        model.updateTargetCacheSnapshot(
            CaptureTargetsSnapshot(
                targets: CaptureTargetsResponse(ok: true, targets: targets),
                refreshedAt: Date(),
                stale: false,
                errorDescription: nil
            )
        )
    }

    private func recordLog(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    // MARK: - Hosted helpers

    private struct Hosted {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let textView: NSTextView
        let panel: NSPanel
        let recordURL: URL

        var record: String { (try? String(contentsOf: recordURL, encoding: .utf8)) ?? "" }
        var writes: [Substring] {
            record.split(separator: "\n").filter {
                $0.hasPrefix("argv=capture --format json") && !$0.contains("--dry-run")
            }
        }
    }

    private func makeHostedEditor(
        draft: String,
        completionDelay: String? = nil,
        slowDraft: String? = nil,
        slowSeconds: String? = nil
    ) throws -> Hosted {
        let recordURL = temporaryURL()
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_ROUTE_SCOPE": "home-expand",
        ]
        if let completionDelay {
            environment["FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS"] = completionDelay
        }
        if let slowDraft {
            environment["FAKE_BOB_ROUTE_SCOPE_SLOW_DRAFT"] = slowDraft
            environment["FAKE_BOB_ROUTE_SCOPE_SLOW_SECONDS"] = slowSeconds ?? "0.8"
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
        let selectedUTF16 = (draft as NSString).length
        textView.setSelectedRange(NSRange(location: selectedUTF16, length: 0))
        model.plainDraft = draft
        if let index = attributedStringIndex(
            in: model.attributedDraft, utf8Offset: draft.utf8.count)
        {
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
    /// it, and the editor binding mirrors the text.
    private func typeKey(_ key: String, _ hosted: Hosted, keyCode: UInt16 = 11) {
        XCTAssertNotNil(
            hosted.controller.routeKeyDown(keyEvent(keyCode: keyCode, characters: key)), key)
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
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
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
