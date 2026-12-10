import Foundation
import XCTest

@testable import CaptureCore

/// Pure parent-picker state: filter never mutates the draft, template
/// rows are unpickable, and apply-all splices remaining offsets descending.
final class CaptureRefParentPickerTests: XCTestCase {
    private func target(_ route: String, kind: String = "project") -> CaptureTarget {
        CaptureTarget(
            route: route,
            name: route,
            label: "\(route).md",
            kind: kind,
            relativePath: "\(route).md"
        )
    }

    private func pickableItem(
        item: Int,
        url: String,
        insertAt: Int?
    ) -> CaptureRefParentPickerItem {
        CaptureRefParentPickerItem(
            item: item,
            url: url,
            display: url,
            verdict: "not_found",
            line: item,
            insertAt: insertAt,
            spliceAtEnd: insertAt == nil
        )
    }

    func testFilterDoesNotMutateDraft() {
        var state = CaptureRefParentPickerState(
            draft: "https://example.com/post",
            items: [pickableItem(item: 1, url: "https://example.com/post", insertAt: nil)],
            orderedTargets: [target("sase"), target("bob")]
        )
        let before = state.draft
        state.applyFilter("sa")
        XCTAssertEqual(state.draft, before)
        XCTAssertEqual(state.filteredTargets.map(\.route), ["sase"])
        XCTAssertEqual(state.highlightedRoute, "sase")
    }

    func testNullInsertAtWithoutSpliceAtEndIsUnpickable() {
        let template = CaptureRefParentPickerItem(
            item: 1,
            url: "https://example.com/templated",
            display: "example.com/templated",
            verdict: "not_found",
            line: 1,
            insertAt: nil,
            spliceAtEnd: false
        )
        var state = CaptureRefParentPickerState(
            draft: "{{url}}",
            items: [template],
            orderedTargets: [target("sase")],
            templateRefusalMessage: "template rows need an explicit parent in the template"
        )
        XCTAssertTrue(state.currentIsTemplate)
        XCTAssertNil(state.spliceCurrent(route: "sase"))
        XCTAssertNil(state.spliceRemaining(route: "sase"))
        XCTAssertEqual(
            state.contextLine,
            "template rows need an explicit parent in the template"
        )
        XCTAssertFalse(state.advanceAfterCurrent())
    }

    func testApplyAllSplicesRemainingOffsetsDescending() {
        let draft = "https://a.com\nhttps://b.com"
        var state = CaptureRefParentPickerState(
            draft: draft,
            items: [
                pickableItem(item: 1, url: "https://a.com", insertAt: 13),
                pickableItem(item: 2, url: "https://b.com", insertAt: 27),
            ],
            orderedTargets: [target("sase"), target("bob")]
        )
        XCTAssertEqual(state.highlightedRoute, "sase")
        XCTAssertEqual(
            state.spliceRemaining(route: "sase"),
            "https://a.com @sase\nhttps://b.com @sase"
        )
        XCTAssertEqual(state.spliceCurrent(route: "bob"), "https://a.com @bob\nhttps://b.com")
        XCTAssertTrue(state.advanceAfterCurrent())
        XCTAssertEqual(state.cursor, 1)
        XCTAssertEqual(state.spliceCurrent(route: "sase"), "https://a.com\nhttps://b.com @sase")
        XCTAssertEqual(state.draft, draft)
    }

    func testFirstRunHighlightsFirstEligibleTarget() {
        let state = CaptureRefParentPickerState(
            draft: "https://example.com/post",
            items: [pickableItem(item: 1, url: "https://example.com/post", insertAt: 24)],
            orderedTargets: [target("bob"), target("sase")]
        )
        XCTAssertEqual(state.highlightedRoute, "bob")
        XCTAssertEqual(state.highlightedTarget?.route, "bob")
    }

    func testSequentialChoicesPreserveUnrelatedTaskText() {
        // Mixed draft: an unrelated task plus two bare URLs. Choosing the
        // first item splices only its offset; the remaining refusal carries
        // refreshed offsets and the second choice keeps the task text.
        let draft = "- [ ] buy milk\nhttps://a.com\nhttps://b.com"
        // Byte offsets: task line is 14 bytes, first URL head ends at 28,
        // second URL head ends at 42.
        var first = CaptureRefParentPickerState(
            draft: draft,
            items: [
                pickableItem(item: 1, url: "https://a.com", insertAt: 28),
                pickableItem(item: 2, url: "https://b.com", insertAt: 42),
            ],
            orderedTargets: [target("sase"), target("bob")]
        )
        XCTAssertEqual(
            first.spliceCurrent(route: "sase"),
            "- [ ] buy milk\nhttps://a.com @sase\nhttps://b.com"
        )
        XCTAssertTrue(first.advanceAfterCurrent())
        // After the first accept the remaining refusal reissues the second
        // item with its refreshed offset; accepting it keeps the task.
        let resumed = "- [ ] buy milk\nhttps://a.com @sase\nhttps://b.com"
        var second = CaptureRefParentPickerState(
            draft: resumed,
            items: [pickableItem(item: 2, url: "https://b.com", insertAt: 48)],
            orderedTargets: [target("sase"), target("bob")]
        )
        XCTAssertEqual(
            second.spliceCurrent(route: "sase"),
            "- [ ] buy milk\nhttps://a.com @sase\nhttps://b.com @sase"
        )
        XCTAssertFalse(second.advanceAfterCurrent())
    }
}
