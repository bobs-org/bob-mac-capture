import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureRefParentPickerDesignTests: XCTestCase {
    func testHeightPolicyUsesParentCountAndKeepsEmptyStateReadable() {
        let empty = CaptureRefParentPickerHeightPolicy(rowCount: 0)
        let one = CaptureRefParentPickerHeightPolicy(rowCount: 1)
        let many = CaptureRefParentPickerHeightPolicy(rowCount: 20)

        XCTAssertGreaterThan(empty.minimumVisibleHeight, CapturePanelLayout.refParentBarHeight)
        XCTAssertEqual(
            one.listViewportHeight,
            CapturePanelLayout.refParentListPadding * 2
                + CapturePanelLayout.refParentRowHeight
        )
        XCTAssertEqual(many.listViewportHeight, many.maxListHeight)
        XCTAssertLessThan(many.minimumVisibleHeight, many.idealHeight)
    }

    func testHeightPolicyDoesNotShrinkWhenTheFilterHasNoMatches() {
        var picker = CaptureRefParentPickerState(
            draft: "https://example.com/post",
            items: [
                CaptureRefParentPickerItem(
                    item: 1,
                    url: "https://example.com/post",
                    display: "example.com/post",
                    verdict: "not_found",
                    line: 1,
                    insertAt: 24,
                    spliceAtEnd: false
                )
            ],
            orderedTargets: [
                CaptureTarget(
                    route: "sase",
                    name: "sase",
                    label: "sase.md",
                    kind: "project",
                    relativePath: "sase.md"
                )
            ]
        )
        let beforeFilter = CaptureRefParentPickerHeightPolicy(picker: picker)
        picker.applyFilter("no parent matches this")
        let afterFilter = CaptureRefParentPickerHeightPolicy(picker: picker)

        XCTAssertTrue(picker.filteredTargets.isEmpty)
        XCTAssertEqual(beforeFilter, afterFilter)
    }

    func testRouterOwnsFileUnderKeysAndLeavesFilterTypingNative() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(
            refParentPickerVisible: true, pickerVisible: true)

        XCTAssertEqual(
            router.command(for: keyEvent(36), context: context),
            .confirmRefParentPicker
        )
        XCTAssertEqual(
            router.command(for: keyEvent(76, modifiers: .control), context: context),
            .confirmRefParentPickerAndOpen
        )
        XCTAssertEqual(
            router.command(for: keyEvent(36, modifiers: .shift), context: context),
            .confirmRefParentPickerRemaining
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(36, modifiers: [.control, .shift]), context: context),
            .confirmRefParentPickerAndCopy
        )
        XCTAssertEqual(
            router.command(for: keyEvent(53), context: context),
            .cancelRefParentPicker
        )
        XCTAssertEqual(
            router.command(for: keyEvent(33, modifiers: .control), context: context),
            .cancelRefParentPicker
        )
        XCTAssertEqual(
            router.command(for: keyEvent(12), context: context),
            .cancelRefParentPicker
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(12),
                context: CaptureKeyRoutingContext(
                    refParentPickerVisible: true, refParentPickerFilterFocused: true)
            )
        )
        XCTAssertEqual(
            router.command(for: keyEvent(126), context: context),
            .previousRefParentRoute
        )
        XCTAssertEqual(
            router.command(for: keyEvent(125), context: context),
            .nextRefParentRoute
        )
        XCTAssertEqual(
            router.command(for: keyEvent(45, modifiers: .control), context: context),
            .nextRefParentRoute
        )
        XCTAssertEqual(
            router.command(for: keyEvent(35, modifiers: .control), context: context),
            .previousRefParentRoute
        )
        XCTAssertEqual(
            router.command(for: keyEvent(36, repeat: true), context: context),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(17, modifiers: .control), context: context),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(for: keyEvent(42, modifiers: .command), context: context),
            .consumeKey
        )
        XCTAssertNil(router.command(for: keyEvent(0), context: context))
        XCTAssertNil(
            router.command(
                for: keyEvent(45, modifiers: [.control, .shift]), context: context)
        )
    }

    private func keyEvent(
        _ keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        repeat isRepeat: Bool = false
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: isRepeat,
            keyCode: keyCode
        )!
    }
}
