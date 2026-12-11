import AppKit
import SwiftUI
import XCTest

@testable import BobMacCapture
@testable import RefsCore

/// Rendered-image review for the ⌘P scope filter: the search-bar token
/// beside the kind capsule, the picker card in the wide inspector column
/// and in the compact list column, a typed query, and the scoped empty
/// state. Writes PNGs through `RenderFixtureWriter` when
/// `BOB_MAC_CAPTURE_RENDER_DIR` is set; otherwise the test skips after
/// asserting the model states.
@MainActor
final class RefsScopeFilterDesignTests: XCTestCase {
    func testScopeFilterTokenAndCardToPNG() throws {
        let now = Date(timeIntervalSince1970: 1_791_460_800)
        let model = makeModel(now: now)
        let items = makeItems()
        let signals = RefsSignals(now: now)

        model.installForPreviews(
            items: items,
            signals: signals,
            query: "",
            scope: .papers,
            selectedID: "ref/papers/blog_paper.md",
            banner: nil,
            refreshState: .idle,
            scopeFilter: .route("sase")
        )
        XCTAssertEqual(
            Set(model.listing.orderedIDs),
            ["ref/papers/blog_paper.md", "ref/papers/sase_paper.md"])
        try writeAll([("refs-scope-filter-token-880", 880)], model: model)

        model.openScopeFilterCard()
        let card = try XCTUnwrap(model.scopeFilterCard)
        XCTAssertEqual(card.rows.first?.isAll, true)
        XCTAssertTrue(card.rows.contains { $0.closed })
        try writeAll(
            [
                ("refs-scope-filter-card-880", 880),
                ("refs-scope-filter-card-700", 700),
                ("refs-scope-filter-card-1344", 1344),
            ], model: model)

        model.editScopeFilterQuery("blog")
        XCTAssertEqual(model.scopeFilterCard?.selectedRow?.route, "sase_blog")
        try writeAll([("refs-scope-filter-card-typed-880", 880)], model: model)

        model.installForPreviews(
            items: items,
            signals: signals,
            query: "",
            scope: .all,
            selectedID: nil,
            banner: nil,
            refreshState: .idle,
            scopeFilter: .route("retired_ref")
        )
        XCTAssertTrue(model.listing.orderedIDs.isEmpty)
        try writeAll([("refs-scope-filter-empty-880", 880)], model: model)
        if renderDirectory == nil {
            throw XCTSkip("Set BOB_MAC_CAPTURE_RENDER_DIR to render the scope filter images.")
        }
    }

    private var renderDirectory: String? {
        let value = ProcessInfo.processInfo.environment["BOB_MAC_CAPTURE_RENDER_DIR"]
        return value?.isEmpty == false ? value : nil
    }

    /// Renders each fixture when a render directory is set. Without one
    /// it returns, so every model assertion still runs before the skip.
    private func writeAll(_ renders: [(String, CGFloat)], model: RefsPanelModel) throws {
        guard renderDirectory != nil else { return }
        for (name, width) in renders {
            let view = RefsPanelView(
                model: model,
                animatePresentation: false,
                previewMode: true,
                previewWidth: width
            )
            .frame(width: width)
            for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                try RenderFixtureWriter.write(
                    view, name: name, width: width, appearance: appearance)
            }
        }
    }

    private func makeModel(now: Date) -> RefsPanelModel {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let library = RefsLibrary(
            fetcher: nil,
            snapshotStore: RefsSnapshotStore(
                fileURL: root.appendingPathComponent("refs-snapshot.json")
            ),
            openLogStore: RefsOpenLogStore(
                fileURL: root.appendingPathComponent("refs-open-log.json")
            ),
            newMarkStore: RefsNewMarkStore(
                fileURL: root.appendingPathComponent("refs-new-marks.json")
            ),
            vaultRoot: { root.appendingPathComponent("vault") },
            fileExists: { _ in true },
            spotlight: FakeSpotlight(),
            now: { now }
        )
        return RefsPanelModel(
            library: library,
            opener: FakeOpener(),
            highlights: FakeLocator(appURL: nil),
            pasteboard: FakePasteboard(),
            now: { now }
        )
    }

    private func makeItems() -> [RefItem] {
        func item(
            _ stem: String,
            title: String,
            kind: RefKind = .paper,
            state: RefState,
            parent: String,
            chain: [RefParentChainEntry]
        ) -> RefItem {
            let folder = kind == .paper ? "papers" : "chat"
            return RefItem(
                id: "ref/\(folder)/\(stem).md",
                link: "[[ref/\(folder)/\(stem)]]",
                rawTitle: title,
                stem: stem,
                kind: kind,
                state: state,
                isBlocked: false,
                pdfPath: "lib/\(folder)/\(stem).pdf",
                parentLabel: parent,
                parentRoute: parent,
                parentChain: chain,
                added: RefDay(year: 2026, month: 10, day: 1)
            )
        }
        let dev = RefParentChainEntry(route: "dev", kind: "area")
        let sase = RefParentChainEntry(route: "sase", kind: "project")
        return [
            item(
                "blog_paper", title: "Writing Agents That Remember", state: .reading,
                parent: "sase_blog",
                chain: [.init(route: "sase_blog", kind: "project"), sase, dev]),
            item(
                "sase_paper", title: "Structured Agentic Software Engineering",
                state: .ready, parent: "sase", chain: [sase, dev]),
            item(
                "sase_chat", title: "Why sase ace Is Slow", kind: .chat, state: .next,
                parent: "sase", chain: [sase, dev]),
            item(
                "harness_paper", title: "Harness Engineering", state: .read,
                parent: "old_harness",
                chain: [.init(route: "old_harness", kind: "project", closed: true), dev]),
            item(
                "dev_paper", title: "Build Systems à la Carte", state: .read,
                parent: "dev", chain: [dev]),
            item(
                "obsidian_paper", title: "Linking Your Thinking", state: .ready,
                parent: "obsidian_ref", chain: []),
        ]
    }
}
