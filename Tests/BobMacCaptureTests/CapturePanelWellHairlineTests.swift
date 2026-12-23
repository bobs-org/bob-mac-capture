import AppKit
import SwiftUI
import XCTest

@testable import BobMacCapture
@testable import CaptureCore

/// Every top-level Capture card must share one outline that honors Increase Contrast.
@MainActor
final class CapturePanelWellHairlineTests: XCTestCase {
    func testOutlineStrengthensWithSystemContrast() {
        XCTAssertEqual(CapturePanelWellHairline.opacity(systemContrast: .standard), 0.08)
        XCTAssertEqual(CapturePanelWellHairline.opacity(systemContrast: .increased), 0.25)
    }

    func testInsetOutlineMatchesAStrokeBorder() throws {
        let shape = RoundedRectangle(cornerRadius: CapturePanelLayout.pickerCornerRadius)
        for y in 0..<3 {
            XCTAssertEqual(
                try pixel(
                    of: swatch.capturePanelWellHairline(
                        cornerRadius: CapturePanelLayout.pickerCornerRadius, inset: true),
                    row: y
                ),
                try pixel(
                    of: swatch.overlay(
                        shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)),
                    row: y
                ),
                "row \(y)"
            )
        }
    }

    func testEveryTopLevelCardOutlineHonorsIncreaseContrast() throws {
        for (name, card) in try topLevelCards() {
            let standard = try outlineDarkening(of: card)
            let increased = try outlineDarkening(
                of: card.environment(\._colorSchemeContrast, .increased))

            XCTAssertGreaterThan(standard, 0.02, name)
            XCTAssertGreaterThan(increased, standard * 2, name)
        }
    }

    // MARK: - Cards

    private func topLevelCards() throws -> [(name: String, card: AnyView)] {
        let pickerModel = CapturePanelModel()
        pickerModel.installPickerForPreviews(candidates: [])

        let pullInModel = CapturePanelModel()
        let notePull = try notePullFixture()
        pullInModel.installPullInChoiceForPreviews(
            offers: notePull.successors, pullIn: notePull.pullIn, draft: "@sase")
        let pullInChoice = try XCTUnwrap(pullInModel.pullInChoice)

        let inboxChoice = CaptureInboxRouteChoiceState(candidates: [], destinations: [])
        let refParent = CaptureRefParentPickerState(
            draft: "https://example.com/post", items: [], orderedTargets: [])
        let moveChoice = CaptureMoveChoiceState(
            slot: CaptureMoveChoiceSlot(parent: "cash.md", destination: "cash_new.md"))

        return [
            ("picker", AnyView(CapturePickerCard(model: pickerModel))),
            (
                "pull-in",
                AnyView(
                    CapturePullInChoiceCard(
                        model: pullInModel, choice: pullInChoice, previewMode: true))
            ),
            (
                "move",
                AnyView(CaptureMoveChoiceCard(choice: .constant(moveChoice), previewMode: true))
            ),
            (
                "inbox route",
                AnyView(
                    CaptureInboxRouteChoiceCard(
                        model: CapturePanelModel(), choice: inboxChoice, previewMode: true))
            ),
            (
                "ref parent",
                AnyView(
                    CaptureRefParentPickerCard(
                        model: CapturePanelModel(), picker: refParent, previewMode: true))
            ),
            (
                "mail close",
                AnyView(
                    CaptureMailCloseCard(
                        report: CaptureMailCloseReport(title: "Close email task"),
                        message: nil, onConfirm: {}, onOpenGmail: {}, onCancel: {}))
            ),
            (
                "agent todo",
                AnyView(
                    CaptureAgentTodoCard(
                        report: CaptureAgentTodoReport(title: "Arm #agent with 1 TODO?"),
                        message: nil, onConfirm: {}, onCancel: {}))
            ),
            ("snippets", AnyView(CaptureSnippetPickerView(model: CapturePanelModel()))),
        ]
    }

    private func notePullFixture() throws -> (
        successors: [TaskCompleteUnblocked], pullIn: CapturePullIn
    ) {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/note-pull-np1.json")
        let response = try JSONDecoder().decode(
            CaptureCommandResponse.self, from: Data(contentsOf: url))
        guard case .success(let success) = response else {
            throw NSError(domain: "CapturePanelWellHairlineTests", code: 1)
        }
        return (
            try XCTUnwrap(success.notePull).successors,
            try XCTUnwrap(success.pullIn)
        )
    }

    // MARK: - Pixels

    /// The inset between a rendered view and the image edge, in points.
    private static let margin: CGFloat = 20

    private var swatch: some View {
        Color.clear.frame(width: 60, height: 40)
    }

    /// The color `row` pixels below the view's top edge at its horizontal center.
    private func pixel(of view: some View, row: Int) throws -> [Double] {
        let scale: CGFloat = 2
        let renderer = ImageRenderer(
            content:
                view
                .padding(Self.margin)
                .background(Color.orange)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = scale
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        let y = Int(Self.margin * scale) + row
        let color = try XCTUnwrap(
            bitmap.colorAt(x: bitmap.pixelsWide / 2, y: y)?.usingColorSpace(.sRGB))
        return [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init)
    }

    /// How much darker the card's top edge is than the fill just inside it. Measured within one
    /// render because system Increase Contrast also makes the material itself more solid.
    private func outlineDarkening(of card: some View) throws -> Double {
        let sized = card.frame(width: 600)
        let edge = luminance(try pixel(of: sized, row: 0))
        let fill = luminance(try pixel(of: sized, row: 3))
        return 1 - edge / fill
    }

    private func luminance(_ rgb: [Double]) -> Double {
        0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
    }
}
