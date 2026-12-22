import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Same-capture dependencies (grammar 53) through the panel: `&` opens
/// `In this capture`, Return types `&-`, an unnamed task takes both of Bob's
/// edits in one Undo, and `draft_ref` spans wear their capsule. `fake-bob`
/// serves real fixtures from `Scripts/generate-draft-dependency-fixtures.sh`
/// under `FAKE_BOB_DRAFT_DEPENDENCY`.
@MainActor
final class CaptureDraftDependencyHostedTests: XCTestCase {
    private static let named = "@bob\n- Design the parser ^design\n- Write docs\n- Implement "
    private static let unnamed = "@bob\n- Design the parsør\n- Write docs\n- Implement "

    // MARK: - Picker

    func testAmpersandThenReturnTypesThePreviousReference() async throws {
        let hosted = try makeHostedEditor(draft: Self.named)
        defer { hosted.panel.orderOut(nil) }

        typeKey("&", hosted)
        await waitUntil { hosted.model.pickerPresentation?.sections.first?.kind == .inDraft }

        XCTAssertEqual(hosted.model.picker?.source, .dependency)
        XCTAssertEqual(hosted.model.pickerPresentation?.sections.first?.title, "In this capture")
        XCTAssertEqual(hosted.model.picker?.selectedRowID, "draft:2")
        XCTAssertTrue(hosted.record.contains("--draft-candidates --cursor 58"), hosted.record)

        hosted.model.acceptSelectedPickerRow(submitAfterInsert: false)
        XCTAssertEqual(hosted.textView.string, Self.named + "&- ")
        XCTAssertEqual(hosted.model.plainDraft, Self.named + "&- ")
        XCTAssertEqual(hosted.model.statusText, "Inserted &- ")
        XCTAssertNil(hosted.model.picker)
    }

    func testUnnamedTaskTakesBothEditsAndOneUndoRevertsThem() async throws {
        let hosted = try makeHostedEditor(draft: Self.unnamed)
        defer { hosted.panel.orderOut(nil) }

        typeKey("&", hosted)
        await waitUntil { hosted.model.pickerPresentation?.row(id: "draft:1") != nil }
        let row = try XCTUnwrap(hosted.model.pickerPresentation?.row(id: "draft:1"))
        XCTAssertEqual(
            hosted.model.pickerActionLine(for: row),
            "↩ Inserts &^design-pars-r and names item 1 ^design-pars-r")
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)

        hosted.model.acceptPickerRow(id: "draft:1", submitAfterInsert: false)
        let edited =
            "@bob\n- Design the parsør ^design-pars-r\n- Write docs\n- Implement &^design-pars-r "
        XCTAssertEqual(hosted.textView.string, edited)
        XCTAssertEqual(hosted.model.plainDraft, edited)
        XCTAssertEqual(
            hosted.textView.selectedRange(),
            NSRange(location: (edited as NSString).length, length: 0))
        XCTAssertEqual(hosted.model.statusText, "Inserted &^design-pars-r and named that task")

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, Self.unnamed + "&")
    }

    func testBobWithoutDraftCandidatesStillOpensTheVaultPicker() async throws {
        let hosted = try makeHostedEditor(
            draft: Self.named,
            environment: ["FAKE_BOB_DRAFT_CANDIDATES_UNSUPPORTED": "1"]
        )
        defer { hosted.panel.orderOut(nil) }

        typeKey("&", hosted)
        // `picker` opens first; its rows are prepared off the main actor.
        await waitUntil { hosted.model.pickerPresentation != nil }

        XCTAssertEqual(hosted.model.picker?.source, .dependency)
        XCTAssertEqual(
            hosted.model.pickerPresentation?.sections.map(\.title), ["This note", "sase.md"])
        XCTAssertEqual(hosted.model.processClient?.draftCandidatesKnownUnsupported, true)
        XCTAssertTrue(
            hosted.record.contains("argv=capture-complete --all-tasks --cursor 58"), hosted.record)
    }

    // MARK: - Fallback without a text view

    func testStaleSpliceLeavesTheDraftAlone() throws {
        let model = CapturePanelModel()
        let candidates = try completion("unnamed").candidates
        // Bob answered for `unnamed`; this draft is shorter than its edits.
        model.installDependencyPickerForPreviews(
            candidates: candidates,
            draft: "@bob\n- Design\n- Build &",
            replacement: CaptureRange(start: 22, end: 23)
        )
        model.acceptPickerRow(id: "draft:1", submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "@bob\n- Design\n- Build &")
        XCTAssertFalse(model.pickerVisible)
    }

    func testControlReturnOnAnUnnamedRelationRowLabelsTheInsertedToken() {
        let draft = "- Design\n- Mid\n- Build ~"
        let candidate = CaptureCompletionCandidate(
            replacement: "~^design",
            text: "Design",
            group: "in_draft",
            draftTaskRef: "draft:1",
            inDraft: CaptureDraftTaskPosition(item: 1, relation: "above"),
            draftEdits: [
                CaptureDraftEdit(start: 8, end: 8, replacement: " ^design"),
                CaptureDraftEdit(start: 23, end: 24, replacement: "~^design"),
            ],
            finalCursor: 39,
            actionSummary: "Inserts ~^design and names item 1 ^design"
        )
        let model = CapturePanelModel()
        model.installRelationPickerForPreviews(
            candidates: [candidate],
            draft: draft,
            replacement: CaptureRange(start: 23, end: 24),
            owner: DependencyOwner(kind: "new_task", text: "Build")
        )

        model.openRelationLabelPromptFromPickerRow(id: "draft:1")

        XCTAssertEqual(model.plainDraft, "- Design ^design\n- Mid\n- Build ~^design ")
        XCTAssertEqual(model.relationLabelPrompt?.tokenRange, CaptureRange(start: 31, end: 39))
        XCTAssertEqual(model.relationLabelPrompt?.labelRange, CaptureRange(start: 39, end: 40))
        XCTAssertEqual(model.relationLabelPrompt?.targetText, "Design")
    }

    // MARK: - Editor paint

    func testDraftRefTailsWearACapsuleOnTheirSigilsHue() throws {
        let (text, parse) = try paint("hues")
        XCTAssertEqual(washedStrings(in: text), ["^design", "^design"])
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        for (start, category) in [
            (35, CaptureSemanticCategory.blockedTaskSigil), (56, .relationSigil),
        ] {
            let attributes = try attributes(in: text, draft: parse.input, at: start)
            XCTAssertEqual(
                attributes.backgroundColor,
                CaptureEditorPalette.draftRefWash(category, increaseContrast: contrast))
            XCTAssertEqual(attributes.foregroundColor, CaptureEditorPalette.color(for: category))
        }
        XCTAssertEqual(
            CaptureEditorPalette.draftRefWash(.route, increaseContrast: false),
            CaptureEditorPalette.color(for: .route).opacity(0.13))
        XCTAssertEqual(
            CaptureEditorPalette.draftRefWash(.route, increaseContrast: true),
            CaptureEditorPalette.color(for: .route).opacity(0.24))
    }

    func testCaretUnderlinesTheMatchingEndpoint() throws {
        XCTAssertEqual(underlinedStrings(in: try paint("anchors", cursor: 65).text), ["design"])
        XCTAssertEqual(
            underlinedStrings(in: try paint("anchors", cursor: 28).text), ["-", "^design"])
        XCTAssertEqual(underlinedStrings(in: try paint("anchors", cursor: 10).text), [])
        XCTAssertEqual(underlinedStrings(in: try paint("anchors").text), [])
    }

    func testEndpointUnderlineLeavesWithTheCaret() throws {
        let painted = try paint("anchors", cursor: 65)
        let parse = painted.parse
        var text = painted.text
        let ranges = try XCTUnwrap(validatedSpanRanges(in: parse.input, spans: parse.spans))
        CapturePanelModel.paintHighlighting(
            &text, parse: parse, draft: parse.input, ranges: ranges, cursorUTF8: 10)
        XCTAssertEqual(underlinedStrings(in: text), [])
        // SwiftUI keeps its own underline key, which the clear does not reach.
        XCTAssertTrue(
            text.runs.allSatisfy {
                $0.attributes[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] == nil
            })
    }

    func testClosingThePickerRestoresTheCapsuleItCovered() throws {
        let parse = try parse("hues")
        let ranges = try XCTUnwrap(validatedSpanRanges(in: parse.input, spans: parse.spans))
        var text = AttributedString(parse.input)
        let bounds = try XCTUnwrap(stringRange(in: parse.input, start: 34, end: 42))
        CapturePanelModel.paintDraftRefWash(&text, ranges: ranges, within: bounds)
        XCTAssertEqual(washedStrings(in: text), ["^design"], "only the span the picker covered")
    }

    // MARK: - Helpers

    private struct Hosted {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let textView: NSTextView
        let panel: NSPanel
        let recordURL: URL

        var record: String { (try? String(contentsOf: recordURL, encoding: .utf8)) ?? "" }
    }

    private func makeHostedEditor(
        draft: String,
        environment extra: [String: String] = [:]
    ) throws -> Hosted {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        var environment = extra
        environment["HOME"] = "/tmp"
        environment["PATH"] = "/usr/bin:/bin"
        environment["FAKE_BOB_DRAFT_DEPENDENCY"] = "1"
        environment["FAKE_BOB_RECORD_PATH"] = recordURL.path
        let fakeBob = Self.testsDirectory.appendingPathComponent("Fixtures/fake-bob")
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: fakeBob.path,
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
        textView.setSelectedRange(NSRange(location: (draft as NSString).length, length: 0))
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

    /// One physical key: routing sees the key-down, AppKit inserts it, and the
    /// editor binding mirrors the text.
    private func typeKey(_ key: String, _ hosted: Hosted) {
        let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: key,
            charactersIgnoringModifiers: key,
            isARepeat: false,
            keyCode: 11
        )!
        XCTAssertNotNil(hosted.controller.routeKeyDown(event), key)
        hosted.textView.insertText(key, replacementRange: hosted.textView.selectedRange())
        let text = hosted.textView.string
        let caret =
            utf8Offset(in: text, utf16Offset: hosted.textView.selectedRange().location)
            ?? text.utf8.count
        hosted.model.attributedDraft = AttributedString(text)
        if let index = attributedStringIndex(in: hosted.model.attributedDraft, utf8Offset: caret) {
            hosted.model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
        hosted.model.editorTextDidChange(cursorUTF8Offset: caret)
    }

    private func paint(
        _ name: String,
        cursor: Int? = nil
    ) throws -> (text: AttributedString, parse: CaptureParseResponse) {
        let parse = try parse(name)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: parse.input, spans: parse.spans))
        var text = AttributedString(parse.input)
        XCTAssertFalse(
            CapturePanelModel.paintHighlighting(
                &text, parse: parse, draft: parse.input, ranges: ranges, cursorUTF8: cursor))
        return (text, parse)
    }

    private func attributes(
        in text: AttributedString,
        draft: String,
        at offset: Int
    ) throws -> AttributeContainer {
        let range = try XCTUnwrap(stringRange(in: draft, start: offset, end: offset))
        let index = try XCTUnwrap(AttributedString.Index(range.lowerBound, within: text))
        return try XCTUnwrap(text.runs.first { $0.range.contains(index) }).attributes
    }

    private func washedStrings(in text: AttributedString) -> [String] {
        text.runs.filter { $0.attributes.backgroundColor != nil }
            .map { String(text[$0.range].characters) }
    }

    private func underlinedStrings(in text: AttributedString) -> [String] {
        text.runs.filter { ($0.attributes.underlineStyle ?? []) == .single }
            .map { String(text[$0.range].characters) }
    }

    private static let testsDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    private func fixtureData(_ name: String) throws -> Data {
        try Data(
            contentsOf: Self.testsDirectory
                .appendingPathComponent("Fixtures/draft-dependency-\(name).json"))
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(CaptureParseResponse.self, from: fixtureData("parse-\(name)"))
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: fixtureData("complete-\(name)"))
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
