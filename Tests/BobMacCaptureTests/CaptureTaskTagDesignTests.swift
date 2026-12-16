import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Compact `%o:` TAGS menu geometry at 1, 6, 20, and 100 tags, and gated
/// PNG review of the real fixtures.
final class CaptureTaskTagDesignTests: XCTestCase {
    private static let menus = [
        ("task-tag-complete-hide.json", 1),
        ("task-tag-complete-sigil.json", 6),
        ("task-tag-complete-catalog-20.json", 20),
        ("task-tag-complete-catalog-100.json", 100),
    ]

    func testTagsViewportShowsSixCompactRowsAndScrollsPastThem() {
        XCTAssertEqual(CapturePanelLayout.taskTagRowHeight, 38)
        XCTAssertEqual(CapturePanelLayout.taskTagHeaderHeight, 22)
        XCTAssertEqual(CapturePanelLayout.taskTagFooterHeight, 28)
        // 12 + 22 + rows*38 + (rows-1)*2 + 28
        XCTAssertEqual(CapturePanelLayout.taskTagViewportHeight(rowCount: 1), 100)
        XCTAssertEqual(CapturePanelLayout.taskTagViewportHeight(rowCount: 6), 300)
        XCTAssertEqual(CapturePanelLayout.taskTagViewportHeight(rowCount: 20), 300)
        XCTAssertEqual(CapturePanelLayout.taskTagViewportHeight(rowCount: 100), 300)
        XCTAssertEqual(
            CapturePanelLayout.taskTagViewportHeight(rowCount: 0),
            CapturePanelLayout.taskTagViewportHeight(rowCount: 1)
        )
    }

    /// The hosted menu is exactly as tall as the shell reserves, so the
    /// footer stays visible however long Bob's catalog grows.
    @MainActor
    func testHostedMenuMatchesTheShellViewport() throws {
        for (fixture, count) in Self.menus {
            let response = try decodeCompletion(fixture)
            XCTAssertEqual(response.candidates.count, count, fixture)
            let menu = try XCTUnwrap(
                CaptureTaskTagMenuPresentation(response: response, selectedIndex: nil), fixture)
            let host = NSHostingView(
                rootView: CaptureTaskTagMenuView(
                    presentation: menu, selectedIndex: nil, onSelect: { _ in }
                )
                .frame(width: 520)
            )
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(
                host.fittingSize.height,
                CapturePanelLayout.taskTagViewportHeight(rowCount: count),
                accuracy: 1,
                fixture
            )
        }
    }

    @MainActor
    func testRenderTagsMenus() throws {
        var renders: [(String, CaptureTaskTagMenuPresentation, Int?)] = []
        for (fixture, count) in Self.menus where count > 1 {
            let response = try decodeCompletion(fixture)
            let selected = count == 6 ? nil : 7
            let menu = try XCTUnwrap(
                CaptureTaskTagMenuPresentation(response: response, selectedIndex: selected))
            renders.append(("capture-task-tag-menu-\(count)", menu, selected))
        }
        let typed = try decodeCompletion("task-tag-complete-h.json")
        renders.append(
            (
                "capture-task-tag-menu-typed",
                try XCTUnwrap(CaptureTaskTagMenuPresentation(response: typed, selectedIndex: 0)),
                0
            ))
        let signed = try decodeCompletion("task-tag-complete-agent-signed.json")
        renders.append(
            (
                "capture-task-tag-menu-agent-signed",
                try XCTUnwrap(CaptureTaskTagMenuPresentation(response: signed, selectedIndex: 0)),
                0
            ))

        for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
            for (name, menu, selected) in renders {
                try RenderFixtureWriter.writeHosted(
                    CaptureTaskTagMenuView(
                        presentation: menu, selectedIndex: selected, onSelect: { _ in }),
                    name: name,
                    size: CGSize(
                        width: 520,
                        height: CapturePanelLayout.taskTagViewportHeight(
                            rowCount: menu.rows.count)
                    ),
                    appearance: appearance
                )
            }
        }
    }

    private func decodeCompletion(_ name: String) throws -> CaptureCompletionResponse {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        return try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data(contentsOf: fixtures.appendingPathComponent(name))
        )
    }
}
