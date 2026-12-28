import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

extension CaptureEditorUnderline {
    /// The parts of a painted value that carry this line.
    func marked(in text: AttributedString) -> [String] {
        text.runs.filter { $0.swiftUI.underlineStyle == style }
            .map { String(text[$0.range].characters) }
    }

    static func allMarked(in text: AttributedString) -> [String] {
        text.runs.filter { $0.swiftUI.underlineStyle != nil }
            .map { String(text[$0.range].characters) }
    }
}

/// One underlined stretch of a live text view.
struct DrawnUnderline: Equatable {
    let text: String
    let pattern: NSUnderlineStyle
    /// The system color it was made from, whatever its opacity.
    var color: NSColor?

    /// What the text view really holds. A painted model proves nothing here:
    /// SwiftUI drops AppKit's underline type on the way to the view.
    @MainActor
    static func all(in view: NSTextView) -> [DrawnUnderline] {
        guard let storage = view.textStorage else { return [] }
        var found: [DrawnUnderline] = []
        storage.enumerateAttribute(
            .underlineStyle, in: NSRange(location: 0, length: storage.length)
        ) { value, range, _ in
            guard let raw = value as? Int, raw != 0 else { return }
            let ink =
                storage.attribute(.underlineColor, at: range.location, effectiveRange: nil)
                as? NSColor
            found.append(
                DrawnUnderline(
                    text: (storage.string as NSString).substring(with: range),
                    pattern: NSUnderlineStyle(rawValue: raw),
                    color: ink.map { systemColor($0, in: view) ?? $0 }))
        }
        return found
    }

    @MainActor
    private static func systemColor(_ ink: NSColor, in view: NSTextView) -> NSColor? {
        func parts(_ color: NSColor) -> [CGFloat] {
            var parts: [CGFloat] = []
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                guard let color = color.usingColorSpace(.sRGB) else { return }
                parts = [color.redComponent, color.greenComponent, color.blueComponent]
            }
            return parts
        }
        let drawn = parts(ink)
        return [NSColor.systemRed, .systemOrange, .systemPurple].first { system in
            let expected = parts(system)
            return drawn.count == 3 && expected.count == 3
                && zip(drawn, expected).allSatisfy { abs($0 - $1) < 0.02 }
        }
    }
}

/// The capture panel with SwiftUI's own `TextEditor`, present but invisible.
@MainActor
struct LiveCapturePanel {
    let controller: CapturePanelController
    let editor: NSTextView
    private let panel: NSPanel

    init(_ model: CapturePanelModel) throws {
        controller = CapturePanelController(model: model)
        panel = controller.makePanelIfNeeded()
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        controller.show()
        let deadline = Date().addingTimeInterval(5)
        var found: NSTextView?
        while found == nil, Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            found = Self.editor(in: panel.contentView)
            if found == nil { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        }
        editor = try XCTUnwrap(found, "the live editor never appeared")
    }

    func close() { panel.orderOut(nil) }

    private static func editor(in view: NSView?) -> NSTextView? {
        if let text = view as? NSTextView, text.isEditable, !text.isFieldEditor { return text }
        return view?.subviews.lazy.compactMap { editor(in: $0) }.first
    }
}

/// Every underline in the draft editor, read from the live text view.
@MainActor
final class CaptureEditorUnderlineHostedTests: XCTestCase {
    /// The debounce outlasts the test, so only the test's own parses land.
    private func quietModel() -> CapturePanelModel {
        CapturePanelModel(
            processClient: BobProcessClient(executablePath: "/usr/bin/false", environment: [:]),
            debounceNanoseconds: 60_000_000_000)
    }

    private func waitUntil(
        _ what: String, timeout: TimeInterval = 10, line: UInt = #line, _ isTrue: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !isTrue() {
            guard Date() < deadline else {
                XCTFail("timed out: \(what)", line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func reading(_ draft: String, _ spans: [CaptureSpan] = []) -> CaptureParseResponse {
        CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: CaptureGrammarGate.minimumRevision, input: draft,
            body: draft, mode: "task", spans: spans)
    }

    private func fixture(
        _ name: String, edit: (inout [String: Any]) -> Void = { _ in }
    ) throws -> CaptureParseResponse {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        var json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        edit(&json)
        return try JSONDecoder().decode(
            CaptureParseResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// Types `shown`'s draft, then checks that its line is drawn, and that it
    /// leaves the text view when `cleared` lands.
    private func assertDrawnThenCleared(
        _ expected: DrawnUnderline,
        shown: CaptureParseResponse, caret: Int? = nil,
        cleared: CaptureParseResponse, clearedCaret: Int? = nil,
        line: UInt = #line
    ) async throws {
        let model = quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let draft = shown.input
        XCTAssertEqual(cleared.input, draft, line: line)
        live.editor.insertText(draft, replacementRange: NSRange(location: 0, length: 0))
        await waitUntil("the draft", line: line) { model.plainDraft == draft }
        XCTAssertEqual(DrawnUnderline.all(in: live.editor), [], line: line)

        model.applyParseForTests(shown, draft: draft, cursorUTF8: caret)
        await waitUntil("a line under \(expected.text)", line: line) {
            DrawnUnderline.all(in: live.editor) == [expected]
        }
        XCTAssertEqual(DrawnUnderline.all(in: live.editor), [expected], line: line)

        model.applyParseForTests(cleared, draft: draft, cursorUTF8: clearedCaret)
        await waitUntil("the line to clear", line: line) {
            DrawnUnderline.all(in: live.editor).isEmpty
        }
        XCTAssertEqual(DrawnUnderline.all(in: live.editor), [], line: line)
        XCTAssertEqual(live.editor.string, draft, line: line)
    }

    func testALinkIsDrawnAndClears() async throws {
        let draft = "See https://example.com/post"
        try await assertDrawnThenCleared(
            DrawnUnderline(text: "https://example.com/post", pattern: .single),
            shown: reading(draft, [CaptureSpan(start: 4, end: 28, kind: "ref_url")]),
            cleared: reading(draft))
    }

    /// Typed text keeps the look of the text it joins, so an edited link stays
    /// underlined until Bob's next parse.
    func testTextThatStopsBeingALinkLosesItsLine() async throws {
        let model = quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let link = "https://example.com"
        live.editor.insertText(link, replacementRange: NSRange(location: 0, length: 0))
        await waitUntil("the draft") { model.plainDraft == link }
        model.applyParseForTests(
            reading(link, [CaptureSpan(start: 0, end: link.utf8.count, kind: "ref_url")]),
            draft: link)
        await waitUntil("the line") {
            DrawnUnderline.all(in: live.editor) == [DrawnUnderline(text: link, pattern: .single)]
        }
        live.editor.insertText("", replacementRange: NSRange(location: 0, length: 8))
        await waitUntil("the edit") { model.plainDraft == "example.com" }
        model.applyParseForTests(reading("example.com"), draft: "example.com")
        await waitUntil("the line to clear") { DrawnUnderline.all(in: live.editor).isEmpty }
        XCTAssertEqual(CaptureEditorUnderline.allMarked(in: model.attributedDraft), [])
    }

    func testANewNotebookSectionIsDrawnAndClears() async throws {
        let draft = "@dev_nvim#Wireguard"
        func section(_ action: String) -> CaptureParseResponse {
            reading(
                draft,
                [
                    CaptureSpan(
                        start: 10, end: 19, kind: "section", notebook: true,
                        sectionAction: action, title: "Wireguard")
                ])
        }
        try await assertDrawnThenCleared(
            DrawnUnderline(
                text: "Wireguard", pattern: [.single, .patternDot], color: .systemPurple),
            shown: section("create"), cleared: section("existing"))
    }

    func testAnUnconfiguredThemeIsDrawnUntilTheCaretIsInIt() async throws {
        let theme = CapturePomodoroThemeRef(
            key: "nope", name: "NOPE", hueSource: "unconfigured", known: false,
            configured: false, start: 8, end: 12)
        let parse = reading(
            "Fix it #nope", [CaptureSpan(start: 7, end: 12, kind: "task_type", themes: [theme])])
        try await assertDrawnThenCleared(
            DrawnUnderline(
                text: "nope", pattern: [.single, .patternDash], color: .systemOrange),
            shown: parse, caret: 0, cleared: parse, clearedCaret: 10)
    }

    func testADraftLinkEndpointIsDrawnWhileTheCaretIsOnItsReference() async throws {
        let parse = try fixture("draft-dependency-parse-anchors")
        try await assertDrawnThenCleared(
            DrawnUnderline(text: "design", pattern: .single),
            shown: parse, caret: 65, cleared: parse, clearedCaret: 10)
    }

    func testATemplateErrorIsDrawnAndClears() async throws {
        let name = "directive-parse-template-arity-error"
        try await assertDrawnThenCleared(
            DrawnUnderline(text: "Acme abc extra", pattern: .single, color: .systemRed),
            shown: try fixture(name),
            cleared: try fixture(name) { $0["diagnostics"] = [Any]() })
    }

    /// The flags alone are not enough: SwiftUI turned autocorrect back on after
    /// typing until the editor disabled it too.
    func testMacOSStillLeavesTheDraftAloneAfterTypingAndPainting() async throws {
        let model = quietModel()
        let live = try LiveCapturePanel(model)
        defer {
            model.closeRetainingDraft()
            live.close()
        }
        let editor = live.editor
        func assertOff(_ when: String, line: UInt = #line) {
            XCTAssertFalse(editor.isAutomaticSpellingCorrectionEnabled, when, line: line)
            XCTAssertFalse(editor.isContinuousSpellCheckingEnabled, when, line: line)
            XCTAssertFalse(editor.isGrammarCheckingEnabled, when, line: line)
            XCTAssertFalse(editor.isAutomaticTextReplacementEnabled, when, line: line)
            XCTAssertFalse(editor.isAutomaticDashSubstitutionEnabled, when, line: line)
            XCTAssertTrue(editor.isAutomaticQuoteSubstitutionEnabled, when, line: line)
        }
        assertOff("on show")
        let draft = "Ask teh dentist --3 "
        for key in draft {
            editor.insertText(String(key), replacementRange: editor.selectedRange())
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        await waitUntil("the draft") { model.plainDraft == draft }
        try await Task.sleep(nanoseconds: 300_000_000)
        assertOff("after typing")
        model.applyParseForTests(
            reading(draft, [CaptureSpan(start: 0, end: 3, kind: "ref_url")]), draft: draft)
        await waitUntil("a paint") { !DrawnUnderline.all(in: editor).isEmpty }
        assertOff("after a paint")
        XCTAssertEqual(editor.string, draft)
    }
}
