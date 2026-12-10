import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Rendered-image review for task-home route-scope menus: Bob's header
/// (label, description, digit legend), breadcrumb and summary rows, the
/// `root` pill inside `Projects`, a long stem, the empty state with its
/// broader-digit hint, and an older Bob's header-only album menu, at full
/// and minimum panel widths in both appearances. Real Bob replies from
/// `Scripts/generate-home-scope-fixtures.sh`.
@available(macOS 26.0, *)
@MainActor
final class CaptureHomeRouteScopeDesignTests: XCTestCase {
    func testRenderLeafScopeWithCrumbsAndSummaries() throws {
        try render(
            "home-scope-complete-leaf-bare.json",
            draft: "@4",
            selected: 2,
            name: "home-scope-leaf"
        )
    }

    func testRenderProjectScopeWithRootPills() throws {
        try render(
            "home-scope-complete-project-bare.json",
            draft: "@6",
            selected: 0,
            name: "home-scope-project"
        )
    }

    func testRenderRootScopeWithAreasAndInbox() throws {
        try render(
            "home-scope-complete-root-bare.json",
            draft: "@5",
            selected: 0,
            name: "home-scope-root"
        )
    }

    func testRenderEmptyLeafScopeWithBroaderHint() throws {
        try render(
            "home-scope-complete-leaf-empty.json",
            draft: "@4xyz",
            selected: nil,
            name: "home-scope-leaf-empty"
        )
    }

    func testRenderOlderBobAlbumScopeKeepsTheTitleOnlyHeader() throws {
        try render(
            "route-scope-complete-album-bare.json",
            draft: "@1",
            selected: 0,
            name: "home-scope-older-bob-albums"
        )
    }

    /// Draws the scoped list's header and rows in a flat stack with the
    /// list's width, material, and corner radius: `ImageRenderer` leaves a
    /// `ScrollView` blank, so `CompletionList` itself renders empty.
    private func render(
        _ fixture: String,
        draft: String,
        selected: Int?,
        name: String
    ) throws {
        let model = CapturePanelModel()
        model.plainDraft = draft
        model.completionResponse = try decodeCompletion(fixture)
        model.selectedCompletionIndex = selected
        let scope = try XCTUnwrap(model.routeScopeMenuPresentation(), fixture)
        let contents = (model.completionResponse?.candidates ?? []).map {
            model.rowContent(for: $0)
        }
        let list = VStack(alignment: .leading, spacing: 2) {
            CaptureRouteScopeMenuHeader(scope: scope)
            ForEach(Array(contents.enumerated()), id: \.offset) { index, content in
                CompletionRow(content: content, selected: index == selected)
            }
        }
        .padding(6)
        .frame(width: 430, alignment: .topLeading)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        for width in [760, 620] as [CGFloat] {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                try RenderFixtureWriter.write(
                    list,
                    name: "\(name)-\(Int(width))",
                    width: width,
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
        let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
        return try JSONDecoder().decode(CaptureCompletionResponse.self, from: data)
    }
}
