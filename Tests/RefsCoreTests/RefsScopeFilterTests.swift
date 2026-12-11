import Foundation
import XCTest

@testable import RefsCore

final class RefsScopeFilterTests: XCTestCase {
    private func item(
        _ id: String,
        kind: RefKind = .paper,
        state: RefState = .read,
        parent: String? = nil,
        chain: [RefParentChainEntry]? = nil,
        book: RefBookSummary? = nil,
        title: String? = nil,
        added: String? = "2026-10-01"
    ) -> RefItem {
        RefItem(
            id: id,
            link: "[[\(id)]]",
            rawTitle: title ?? id,
            stem: id,
            kind: kind,
            state: state,
            isBlocked: false,
            pdfPath: "lib/\(id).pdf",
            parentRoute: parent,
            parentChain: chain,
            added: added.flatMap(RefDay.init(parsing:)),
            book: book
        )
    }

    func testHybridPredicateUsesExactRoutesAndASCIICaseFolding() {
        let nested = item(
            "ref/sase_blog",
            parent: "sase_blog",
            chain: [
                .init(route: "sase_blog", kind: "project"),
                .init(route: "sase", kind: "project"),
                .init(route: "dev", kind: "area"),
            ]
        )
        let emptyHome = item(
            "ref/obsidian_ref",
            parent: "obsidian_ref",
            chain: []
        )

        XCTAssertTrue(RefsScopeFilter.route("SASE").admits(nested))
        XCTAssertTrue(RefsScopeFilter.route("sase_blog").admits(nested))
        XCTAssertFalse(RefsScopeFilter.route("sase_ref").admits(nested))
        XCTAssertTrue(RefsScopeFilter.route("obsidian_ref").admits(emptyHome))
        XCTAssertFalse(RefsScopeFilter.route("zorg_ref").admits(emptyHome))
        XCTAssertNotEqual(
            RefsScopeFilter.routeKey(for: "sase"),
            RefsScopeFilter.routeKey(for: "sase_ref")
        )

        let nonASCII = item("ref/non-ascii", parent: "Ärea")
        XCTAssertFalse(RefsScopeFilter.route("ärea").admits(nonASCII))
        XCTAssertTrue(RefsScopeFilter.route("area").admits(item("ref/ascii", parent: "AREA")))
    }

    func testRankerCombinesRouteKindQueryAndNewestBeforeCounting() {
        let nested = item(
            "ref/papers/nested",
            state: .ready,
            parent: "sase_blog",
            chain: [
                .init(route: "sase_blog", kind: "project"),
                .init(route: "sase", kind: "project"),
            ],
            title: "Nested Paper",
            added: "2026-10-03"
        )
        let direct = item(
            "ref/papers/direct",
            state: .reading,
            parent: "SASE",
            chain: [],
            title: "Direct Paper",
            added: "2026-10-02"
        )
        let outside = item(
            "ref/papers/outside",
            state: .ready,
            parent: "dev",
            chain: [.init(route: "dev", kind: "area")],
            title: "Outside Paper"
        )
        let article = item(
            "ref/blogs/article",
            kind: .article,
            state: .next,
            parent: "sase",
            chain: [.init(route: "sase", kind: "project")],
            title: "Nested Article"
        )
        let items = [nested, direct, outside, article]
        let signals = RefsSignals()

        let papers = RefsRanker.listing(
            items,
            query: "",
            scope: .papers,
            scopeFilter: .route("sase"),
            signals: signals
        )
        XCTAssertEqual(papers.totalCount, 2)
        XCTAssertEqual(papers.openCount, 2)
        XCTAssertEqual(Set(papers.orderedIDs), Set([nested.id, direct.id]))

        let search = RefsRanker.listing(
            items,
            query: "nested",
            scope: .papers,
            scopeFilter: .route("sase"),
            signals: signals
        )
        XCTAssertEqual(search.totalCount, 2)
        XCTAssertEqual(search.openCount, 2)
        XCTAssertEqual(search.orderedIDs, [nested.id])

        let newest = RefsRanker.listing(
            items,
            query: "",
            scope: .all,
            scopeFilter: .route("sase"),
            order: .newest,
            signals: signals
        )
        XCTAssertEqual(newest.totalCount, 3)
        XCTAssertEqual(newest.openCount, 3)
        XCTAssertEqual(Set(newest.orderedIDs), Set([nested.id, direct.id, article.id]))
        XCTAssertFalse(newest.orderedIDs.contains(outside.id))
    }

    func testTabsDoNotTurnCollisionsOrUnmatchedRowsIntoScopedMatches() {
        let admitted = item(
            "ref/papers/admitted",
            state: .ready,
            parent: "sase",
            chain: [.init(route: "sase", kind: "project")]
        )
        let outside = item(
            "ref/papers/outside",
            state: .ready,
            parent: "dev",
            chain: [.init(route: "dev", kind: "area")]
        )
        let uniqueTab = RefsOpenTab(
            rowID: admitted.id,
            itemID: admitted.id,
            candidateIDs: [admitted.id],
            fileName: "admitted.pdf",
            windowOrdinal: 0,
            tabOrdinal: 0,
            isCurrent: false,
            pageCaption: nil,
            documentPath: nil,
            match: .path
        )
        let collision = RefsOpenTab(
            rowID: "collision",
            itemID: nil,
            candidateIDs: [admitted.id, outside.id],
            fileName: "collision.pdf",
            windowOrdinal: 0,
            tabOrdinal: 1,
            isCurrent: false,
            pageCaption: nil,
            documentPath: nil,
            match: .collision
        )
        let unmatched = RefsOpenTab(
            rowID: "unmatched",
            itemID: nil,
            candidateIDs: [],
            fileName: "unmatched.pdf",
            windowOrdinal: 0,
            tabOrdinal: 2,
            isCurrent: false,
            pageCaption: nil,
            documentPath: nil,
            match: .none
        )
        let tabs = [uniqueTab, collision, unmatched]

        let filtered = RefsTabsRanker.listing(
            tabs: tabs,
            items: [admitted, outside],
            query: "",
            scope: .all,
            scopeFilter: .route("sase"),
            signals: RefsSignals(),
            recency: RefsTabRecency(),
            highlightsIsFrontmost: false
        )
        XCTAssertEqual(filtered.listing.orderedIDs, [admitted.id])
        XCTAssertEqual(filtered.listing.totalCount, 1)

        let all = RefsTabsRanker.listing(
            tabs: tabs,
            items: [admitted, outside],
            query: "",
            scope: .all,
            signals: RefsSignals(),
            recency: RefsTabRecency(),
            highlightsIsFrontmost: false
        )
        XCTAssertEqual(
            Set(all.listing.orderedIDs),
            Set([admitted.id, collision.rowID, unmatched.rowID])
        )
    }
}

final class RefsScopeFilterPickerTests: XCTestCase {
    private func item(
        _ id: String,
        parent: String? = nil,
        chain: [RefParentChainEntry]? = nil,
        state: RefState = .read,
        kind: RefKind = .paper,
        title: String? = nil,
        book: RefBookSummary? = nil
    ) -> RefItem {
        RefItem(
            id: id,
            link: "[[\(id)]]",
            rawTitle: title ?? id,
            stem: id,
            kind: kind,
            state: state,
            isBlocked: false,
            pdfPath: "lib/\(id).pdf",
            parentRoute: parent,
            parentChain: chain,
            book: book
        )
    }

    func testA4DefaultClearApplyNoMatchAndAlreadyActiveOutcomes() throws {
        let project = item(
            "ref/one",
            parent: "sase_blog",
            chain: [
                .init(route: "sase_blog", kind: "project"),
                .init(route: "sase", kind: "project"),
            ],
            title: "Blogging with Bob"
        )
        var filtered = RefsScopeFilterPicker(
            items: [project],
            kindScope: .all,
            activeFilter: .route("sase")
        )
        XCTAssertTrue(try XCTUnwrap(filtered.selectedRow).isAll)
        XCTAssertEqual(filtered.commit(), .clear)

        let unfiltered = RefsScopeFilterPicker(
            items: [project],
            kindScope: .all,
            activeFilter: .all
        )
        XCTAssertEqual(unfiltered.commit(), .close)

        filtered.editQuery("BLOG")
        XCTAssertEqual(filtered.selectedRow?.route, "sase_blog")
        XCTAssertEqual(filtered.commit(), .apply("sase_blog"))

        filtered.editQuery("does not exist")
        XCTAssertEqual(filtered.visibleRows.map(\.route), [nil])
        XCTAssertEqual(filtered.commit(), .none)

        var alreadyActive = RefsScopeFilterPicker(
            items: [project],
            kindScope: .all,
            activeFilter: .route("SASE_BLOG")
        )
        alreadyActive.editQuery("sase blog")
        XCTAssertEqual(alreadyActive.commit(), .close)
    }

    func testRowsGroupCountsDeduplicateAndOmitBookProjects() throws {
        let items = [
            item(
                "ref/a-parent-path",
                parent: "bob.md",
                state: .ready,
                title: "Path parent"
            ),
            item(
                "ref/b-chain",
                parent: "bob",
                chain: [
                    .init(route: "bob", kind: "project", closed: false),
                    .init(route: "dev", kind: "area"),
                ],
                state: .reading,
                title: "Chain parent"
            ),
            item(
                "ref/c-closed",
                parent: "closed_project",
                chain: [.init(route: "closed_project", kind: "project", closed: true)]
            ),
            item(
                "ref/d-area",
                parent: "dev",
                chain: [.init(route: "dev", kind: "area")],
                state: .next
            ),
            item("ref/e-legacy", parent: "obsidian_ref"),
            item(
                "ref/f-book",
                parent: "dev",
                chain: [
                    .init(route: "book_demo", kind: "project"),
                    .init(route: "dev", kind: "area"),
                ],
                book: RefBookSummary(project: "book_demo.md", total: 3, read: 1, skipped: 0)
            ),
            item("ref/g-article", parent: "dev", state: .ready, kind: .article),
        ]
        let picker = RefsScopeFilterPicker(
            items: items,
            kindScope: .papers,
            activeFilter: .route("closed_project"),
            enrichment: [
                "obsidian_ref": .init(title: "Obsidian References", aliases: ["legacy"])
            ]
        )
        let routeRows = Array(picker.rows.dropFirst())
        XCTAssertEqual(
            routeRows.compactMap { $0.route },
            ["bob", "closed_project", "dev", "obsidian_ref"]
        )

        let bob: RefsScopeFilterPickerRow = try XCTUnwrap(
            routeRows.first(where: { $0.route == "bob" })
        )
        XCTAssertEqual(bob.group, RefsScopeFilterPickerGroup.project)
        XCTAssertEqual(bob.crumb, ["dev"])
        XCTAssertEqual(bob.totalCount, 1)
        XCTAssertEqual(bob.openCount, 1)

        let closed: RefsScopeFilterPickerRow = try XCTUnwrap(
            routeRows.first(where: { $0.route == "closed_project" })
        )
        XCTAssertTrue(closed.closed)
        XCTAssertEqual(closed.group, RefsScopeFilterPickerGroup.project)

        let dev: RefsScopeFilterPickerRow = try XCTUnwrap(
            routeRows.first(where: { $0.route == "dev" })
        )
        XCTAssertEqual(dev.group, RefsScopeFilterPickerGroup.area)
        XCTAssertEqual(dev.totalCount, 3)
        XCTAssertEqual(dev.openCount, 2)

        let legacy: RefsScopeFilterPickerRow = try XCTUnwrap(
            routeRows.first(where: { $0.route == "obsidian_ref" })
        )
        XCTAssertEqual(legacy.group, RefsScopeFilterPickerGroup.collection)
        XCTAssertEqual(legacy.title, "Obsidian References")
        XCTAssertEqual(legacy.aliases, ["legacy"])

        XCTAssertFalse(routeRows.contains { $0.route == "book_demo" })
        XCTAssertEqual(picker.rows[0].totalCount, 6)
        XCTAssertEqual(picker.rows[0].openCount, 3)
    }

    func testQuerySelectsByRouteKeyAndRevalidationUsesFreshItems() throws {
        let original = item(
            "ref/blog",
            parent: "sase_blog",
            chain: [
                .init(route: "sase_blog", kind: "project"),
                .init(route: "sase", kind: "project"),
            ]
        )
        let picker = RefsScopeFilterPicker(
            items: [original],
            kindScope: .all,
            activeFilter: .all,
            enrichment: ["sase_blog": .init(title: "Writing", aliases: ["blog"])]
        )
        var state = picker
        state.editQuery("writing")
        XCTAssertEqual(state.selectedRow?.route, "sase_blog")
        XCTAssertEqual(state.revalidate(route: "sase", items: [original]), .present)
        XCTAssertEqual(state.revalidate(route: "sase", items: []), .vanished)

        XCTAssertTrue(state.select(route: "SASE_BLOG"))
        XCTAssertEqual(state.commit(), .apply("sase_blog"))
        state.moveSelection(by: -1)
        XCTAssertTrue(try XCTUnwrap(state.selectedRow).isAll)
    }
}
