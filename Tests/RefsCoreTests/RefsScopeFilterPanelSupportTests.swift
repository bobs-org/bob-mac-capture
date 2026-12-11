import Foundation
import XCTest

@testable import RefsCore

/// The pure pieces behind the ⌘P scope filter card: its key map, its
/// copy, and the listing reconciliation a refresh runs when a reference
/// leaves the active scope.
final class RefsScopeFilterPanelSupportTests: XCTestCase {
    private func item(
        _ id: String,
        state: RefState = .read,
        parent: String? = nil,
        chain: [RefParentChainEntry]? = nil,
        added: String? = "2026-10-01"
    ) -> RefItem {
        RefItem(
            id: id,
            link: "[[\(id)]]",
            rawTitle: id,
            stem: id,
            kind: .paper,
            state: state,
            isBlocked: false,
            pdfPath: "lib/\(id).pdf",
            parentRoute: parent,
            parentChain: chain,
            added: added.flatMap(RefDay.init(parsing:))
        )
    }

    func testKeyMap() {
        func command(
            _ keyCode: UInt16, _ modifiers: RefsCopyKeyModifiers = [],
            marked: Bool = false, filterFocused: Bool = true
        ) -> RefsScopeFilterKeyCommand? {
            RefsScopeFilterKeyMap.command(
                keyCode: keyCode, modifiers: modifiers,
                hasMarkedText: marked, filterIsFocused: filterFocused)
        }
        XCTAssertEqual(command(36), .submit)
        XCTAssertEqual(command(76), .submit)
        XCTAssertEqual(command(36, .capsLock), .submit)
        XCTAssertNil(command(36, .command), "⌘Return never commits a scope")
        XCTAssertEqual(command(53), .cancel)
        XCTAssertEqual(command(33, .control), .cancel)
        XCTAssertNil(command(12), "q types into the focused filter")
        XCTAssertEqual(command(12, filterFocused: false), .cancel)
        XCTAssertEqual(command(125), .move(1))
        XCTAssertEqual(command(126), .move(-1))
        XCTAssertEqual(command(45, .control), .move(1))
        XCTAssertEqual(command(38, .control), .move(1))
        XCTAssertEqual(command(35, .control), .move(-1), "Ctrl-P stays move previous")
        XCTAssertEqual(command(40, .control), .move(-1))
        XCTAssertEqual(command(48), .ignore, "Tab never opens a PDF")
        XCTAssertEqual(command(48, .shift), .ignore)
        XCTAssertEqual(command(48, marked: true), .ignore)
        XCTAssertNil(command(48, .control), "Ctrl+Tab reaches the panel switch")
        XCTAssertEqual(command(35, .command), .ignore, "a repeated ⌘P never stacks a card")
        XCTAssertEqual(command(35, [.command, .capsLock]), .ignore)
        XCTAssertNil(command(35, marked: true), "IME owns the p key")
        XCTAssertNil(command(36, marked: true), "IME composition owns Return")
        XCTAssertNil(command(53, marked: true))
        XCTAssertNil(command(0), "printable keys type into the filter")
    }

    func testPresentationCopy() throws {
        XCTAssertEqual(RefsScopeFilterPresentation.cardTitle, "Filter by project or area")
        XCTAssertEqual(
            RefsScopeFilterPresentation.appliedAnnouncement(route: "sase", count: 259),
            "Filtered to sase, 259 references")
        XCTAssertEqual(
            RefsScopeFilterPresentation.appliedAnnouncement(route: "dev", count: 1),
            "Filtered to dev, 1 reference")
        XCTAssertEqual(
            RefsScopeFilterPresentation.emptyState(route: "sase", kindLabel: nil, query: ""),
            "No references in sase — ⌘P or ⌫ clears")
        XCTAssertEqual(
            RefsScopeFilterPresentation.emptyState(
                route: "sase", kindLabel: "Chats", query: " agent "),
            "No Chats in sase match “agent” — ⌘P clears")

        let items = [
            item(
                "ref/a", state: .reading, parent: "sase_blog",
                chain: [
                    .init(route: "sase_blog", kind: "project"),
                    .init(route: "sase", kind: "project"),
                    .init(route: "dev", kind: "area"),
                ]),
            item("ref/b", parent: "obsidian_ref", chain: []),
        ]
        let picker = RefsScopeFilterPicker(items: items, kindScope: .all, activeFilter: .all)
        let blog = try XCTUnwrap(picker.rows.first { $0.route == "sase_blog" })
        XCTAssertEqual(RefsScopeFilterPresentation.crumb(blog), "dev › sase")
        XCTAssertEqual(RefsScopeFilterPresentation.badge(blog), "project")
        XCTAssertEqual(RefsScopeFilterPresentation.countCaption(blog), "1 open · 1 reference")
        XCTAssertEqual(
            RefsScopeFilterPresentation.rowLabel(blog, isActive: true, isSelected: false),
            "sase_blog, project, in dev › sase, 1 open · 1 reference, current scope")
        let collection = try XCTUnwrap(picker.rows.first { $0.route == "obsidian_ref" })
        XCTAssertEqual(RefsScopeFilterPresentation.badge(collection), "collection")
        XCTAssertNil(RefsScopeFilterPresentation.crumb(collection))
        XCTAssertNil(RefsScopeFilterPresentation.badge(picker.rows[0]))
        XCTAssertEqual(
            RefsScopeFilterPresentation.rowLabel(picker.rows[0], isActive: false, isSelected: true),
            "All references, 1 open · 2 references, selected")
        XCTAssertEqual(
            RefsScopeFilterPresentation.movedOutBanner(
                title: "Paper", scope: "sase", destination: "areas/beta"),
            "“Paper” now lives under areas/beta, outside sase. The scope stays — ⌘P changes it.")
        XCTAssertEqual(
            RefsScopeFilterPresentation.movedOutBanner(title: "Paper", scope: "sase"),
            "“Paper” is no longer in sase. The scope stays — ⌘P changes it.")
    }

    func testRemovingKeepsOrderSectionsAndReplacesCounts() {
        let listing = RefsListing(
            mode: .browse,
            scope: .all,
            sections: [
                RefsSection(kind: .reading, ids: ["a", "b"]),
                RefsSection(kind: .ready, ids: ["c"]),
                RefsSection(kind: .library, ids: ["d", "e"]),
            ],
            orderedIDs: ["a", "b", "c", "d", "e"],
            matches: [:],
            totalCount: 5,
            openCount: 3,
            unavailableIDs: ["e"]
        )
        let trimmed = listing.removing(ids: ["b", "c", "e"], totalCount: 2, openCount: 1)
        XCTAssertEqual(trimmed.orderedIDs, ["a", "d"])
        XCTAssertEqual(trimmed.sections.map(\.ids), [["a"], ["d"]])
        XCTAssertEqual(trimmed.sections.map(\.kind), [.reading, .library])
        XCTAssertEqual(trimmed.totalCount, 2)
        XCTAssertEqual(trimmed.openCount, 1)
        XCTAssertTrue(trimmed.unavailableIDs.isEmpty)
        XCTAssertFalse(trimmed.contains(id: "c"))
        XCTAssertEqual(trimmed.sectionIndex(for: "d"), 1)
        XCTAssertEqual(listing.removing(ids: [], totalCount: 0, openCount: 0), listing)
    }
}
