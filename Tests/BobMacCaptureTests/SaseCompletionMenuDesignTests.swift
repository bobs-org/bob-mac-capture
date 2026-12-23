import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Size, wording and renders of the recipe menu with synthetic rows.
@MainActor
final class SaseCompletionMenuDesignTests: XCTestCase {
    private static let width: CGFloat = 430

    func testRowsScrollPastEightWhileDetailsStayPut() {
        XCTAssertEqual(CapturePanelLayout.saseVisibleRows, 8)
        let three = height(menu(rows: 3))
        let eight = height(menu(rows: 8))
        XCTAssertEqual(eight - three, 5 * CapturePanelLayout.saseRowHeight, accuracy: 1)
        XCTAssertEqual(height(menu(rows: 52)), eight, accuracy: 1)
        XCTAssertEqual(height(menu(rows: 52, selected: 51)), eight, accuracy: 1)
    }

    func testDocumentationStopsAtSixLinesAndFitsTheReservedHeight() {
        let long = (1...40).map { "Demo line \($0)" }.joined(separator: "\n")
        let six = (1...6).map { "Demo line \($0)" }.joined(separator: "\n")
        let plain = height(menu(rows: 8))
        XCTAssertGreaterThan(height(menu(rows: 8, documentation: "Demo")), plain)
        XCTAssertEqual(
            height(menu(rows: 8, documentation: long)), height(menu(rows: 8, documentation: six)),
            accuracy: 1)
        XCTAssertLessThanOrEqual(
            height(menu(rows: 52, documentation: long)), CapturePanelLayout.saseViewportHeight)
    }

    func testDocumentationReadsInlineMarkdown() {
        let styled = SaseCompletionMenuDetails.styled("  **Demo** `value`\nplain ")
        XCTAssertEqual(String(styled.characters), "Demo value\nplain")
        XCTAssertEqual(
            styled.runs.first?.inlinePresentationIntent, .stronglyEmphasized, "\(styled)")
        XCTAssertEqual(String(SaseCompletionMenuDetails.styled("[odd").characters), "[odd")
    }

    func testRenderMenus() throws {
        let list = menu(
            rows: 10, selected: 0,
            documentation: "Paint a **demo**. Takes one `target` and keeps the rest as it is.")
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for contrast in [ColorSchemeContrast.standard, .increased] {
                let suffix = contrast == .increased ? "-increased-contrast" : ""
                try RenderFixtureWriter.writeHosted(
                    framed(list).environment(\._colorSchemeContrast, contrast),
                    name: "sase-recipe-menu\(suffix)",
                    size: CGSize(width: Self.width + 40, height: height(list) + 40),
                    appearance: appearance)
            }
        }
    }

    private func framed(_ menu: SaseCompletionMenuPresentation) -> some View {
        SaseCompletionMenuView(menu: menu) { _ in }
            .frame(width: Self.width)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .capturePanelWellHairline(cornerRadius: 8)
    }

    private func height(_ menu: SaseCompletionMenuPresentation) -> CGFloat {
        NSHostingView(rootView: framed(menu).fixedSize(horizontal: false, vertical: true))
            .fittingSize.height
    }

    private func menu(
        rows count: Int, selected: Int = 0, documentation: String? = nil
    ) -> SaseCompletionMenuPresentation {
        let samples: [(label: String, detail: String?, kind: String, symbol: String)] = [
            ("#paint", nil, "macro", "number"), ("#patch", "(target: word)", "macro", "number"),
            ("#print", "(name: word)", "macro", "number"),
            ("%model", nil, "directive", "percent"), ("%effort", nil, "directive", "percent"),
            ("opal", "Demo", "model", "cpu"), ("@xlarge", "Demo", "role", "at"),
            ("+demo", nil, "project", "folder"), ("~/demo/notes.md", nil, "file", "doc"),
            ("high", nil, "value", "textformat"),
        ]
        let rows = (0..<count).map { index in
            let sample = samples[index % samples.count]
            return CompletionRowContent(
                category: .saseBlockPayload, symbolName: sample.symbol,
                contextLabel: sample.kind, primaryText: sample.label,
                primaryMatchRange: 0..<1, secondaryText: sample.detail, badges: [],
                accessibilityLabel: sample.label,
                accessibilityHint: "Insert this SASE completion")
        }
        return SaseCompletionMenuPresentation(
            rows: rows, selectedIndex: selected, documentation: documentation)
    }
}
