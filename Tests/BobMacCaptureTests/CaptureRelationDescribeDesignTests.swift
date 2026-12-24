import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// The relation card's two-line rows and the naming question, drawn from real
/// Bob output: `Tests/Fixtures/relation-describe-*.json`.
@available(macOS 26.0, *)
@MainActor
final class CaptureRelationDescribeDesignTests: XCTestCase {
    private static let width = CapturePanelLayout.relationLabelCardWidth
    private static let sentence = "It uses the other task's code."
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    // MARK: - VoiceOver

    func testRowsSpeakTheirMeaningLast() throws {
        let rows = try completion("open").candidates
        let followUp = try XCTUnwrap(rows.first { $0.label == "follow-up of" })
        XCTAssertEqual(
            RelationLabelPromptCard.rowAccessibilityLabel(
                candidate: followUp, label: "follow-up of", selected: true, ghost: nil),
            "follow-up of, 2 links, inverse followed up by, selected, "
                + "It continues the other task's work.")

        var undescribed = try XCTUnwrap(rows.first { $0.undescribed })
        XCTAssertTrue(
            RelationLabelPromptCard.rowAccessibilityLabel(
                candidate: undescribed, label: "x", selected: false, ghost: nil
            ).hasSuffix(", No description yet"))

        // An older Bob sends neither, and the row says what it always said.
        undescribed = CaptureCompletionCandidate(replacement: "|x", label: "x", count: 1)
        XCTAssertEqual(
            RelationLabelPromptCard.rowAccessibilityLabel(
                candidate: undescribed, label: "x", selected: false, ghost: nil),
            "x, 1 links")
    }

    func testTheFieldSpeaksTheQuestion() throws {
        let model = try question("new", typed: "builds on")
        let window = show(card(model))
        defer { window.close() }
        let field = try XCTUnwrap(labelField(in: window))
        XCTAssertEqual(
            field.accessibilityLabel(), "What does it mean when one task “builds on” another?")
        XCTAssertEqual(field.placeholderString, "One short sentence")

        model.cancelRelationLabelPrompt()
        XCTAssertTrue(
            wait(in: window) { field.accessibilityLabel() == "Search or name a relation" })
        XCTAssertEqual(field.placeholderString, "Search or name a relation")
    }

    // MARK: - Height

    func testTheListGivesUpHeightOnAShortScreen() throws {
        let model = try list()
        let roomy = show(card(model))
        defer { roomy.close() }
        XCTAssertTrue(wait(in: roomy) { self.listHeight(in: roomy) != nil })
        let full = try XCTUnwrap(roomy.contentView?.fittingSize.height)
        // Five rows and their spacing, just under the list's 252 pt limit.
        let rows = CGFloat(CapturePanelLayout.completionVisibleRows)
        let list =
            rows * CapturePanelLayout.completionRowHeight
            + (rows - 1) * RelationLabelListHeightPolicy.rowSpacing
            + 2 * RelationLabelListHeightPolicy.padding
        XCTAssertEqual(listHeight(in: roomy) ?? 0, list, accuracy: 1)

        let short = show(card(model, room: full - 100))
        defer { short.close() }
        XCTAssertTrue(
            wait(in: short) {
                (short.contentView?.fittingSize.height ?? .infinity) <= full - 99
            }, "\(short.contentView?.fittingSize.height ?? -1) of \(full)")
        XCTAssertEqual(listHeight(in: short) ?? 0, list - 100, accuracy: 1)
    }

    // MARK: - Renders

    func testRenderLabelList() throws {
        let model = try list()
        model.selectRelationLabelSuggestion(key: "follow-up of")
        try render(card(model), name: "relation-describe-list")
    }

    func testRenderQuestions() throws {
        try render(card(question("new", typed: "builds on")), name: "relation-describe-question")

        let near = try question("near", typed: "follow-up")
        near.updateRelationLabelField(Self.sentence)
        try render(card(near), name: "relation-describe-question-near")

        let inverse = try question("inverse", typed: "supersedes")
        inverse.updateRelationLabelField(String(repeating: "Too long. ", count: 15))
        try render(card(inverse), name: "relation-describe-question-inverse-too-long")
    }

    func testRenderDraftOffers() throws {
        let model = CapturePanelModel()
        let parse = Self.fixtures.appendingPathComponent("relation-describe-parse-new.json")
        model.latestParse = try JSONDecoder().decode(
            CaptureParseResponse.self, from: Data(contentsOf: parse))
        model.plainDraft = try XCTUnwrap(model.latestParse?.input)
        XCTAssertNotNil(model.undescribedRelation("builds on"))
        let offers = VStack(alignment: .leading, spacing: 16) {
            CaptureUndescribedRelationOffer(model: model, label: "builds on")
            CaptureUndescribedRelationOffer(model: model, label: "builds on", refused: true)
        }
        try render(offers, name: "relation-describe-offers")
    }

    // MARK: - Helpers

    private func card(
        _ model: CapturePanelModel, room: CGFloat = 900
    ) -> some View {
        RelationLabelPromptCard(model: model, room: room)
            .frame(width: Self.width)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func list() throws -> CapturePanelModel {
        let model = CapturePanelModel()
        model.installRelationLabelPromptForPreviews(
            suggestions: try completion("open").candidates, suggestionAuthoredLabel: "")
        return model
    }

    /// Return on a typed label Bob says nobody has described. The catalog
    /// stays underneath, so an offered label keeps its badges and meaning.
    private func question(_ name: String, typed: String) throws -> CapturePanelModel {
        let model = CapturePanelModel()
        model.installRelationLabelPromptForPreviews(
            authoredLabel: typed,
            suggestions: try completion("open").candidates
                + completion(name).candidates.filter(\.typed),
            suggestionAuthoredLabel: typed)
        model.submitRelationLabelPrompt()
        XCTAssertEqual(model.relationLabelPrompt?.describe?.label, typed)
        return model
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        let url = Self.fixtures.appendingPathComponent("relation-describe-complete-\(name).json")
        return try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: Data(contentsOf: url))
    }

    private func render<V: View>(_ view: V, name: String) throws {
        let framed = view.frame(width: Self.width, alignment: .leading).padding(20)
        let height = NSHostingView(rootView: framed).fittingSize.height
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for contrast in [ColorSchemeContrast.standard, .increased] {
                let suffix = contrast == .increased ? "-increased-contrast" : ""
                try RenderFixtureWriter.writeHosted(
                    framed.environment(\._colorSchemeContrast, contrast),
                    name: name + suffix,
                    size: CGSize(width: Self.width + 40, height: height),
                    appearance: appearance)
            }
        }
    }

    private func show<V: View>(_ view: V) -> NSWindow {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: CGSize(width: Self.width, height: 800)),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        host.layoutSubtreeIfNeeded()
        return window
    }

    /// Runs the main loop, so SwiftUI can apply measured heights.
    private func wait(in window: NSWindow, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while !condition() {
            guard Date() < deadline else { return false }
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return true
    }

    private func labelField(in window: NSWindow) -> RelationLabelNSTextField? {
        views(in: window).compactMap { $0 as? RelationLabelNSTextField }.first
    }

    private func listHeight(in window: NSWindow) -> CGFloat? {
        views(in: window).compactMap { $0 as? NSScrollView }.first?.frame.height
    }

    private func views(in window: NSWindow) -> [NSView] {
        var found: [NSView] = []
        var pending = [window.contentView].compactMap { $0 }
        while let view = pending.popLast() {
            found.append(view)
            pending.append(contentsOf: view.subviews)
        }
        return found
    }
}
