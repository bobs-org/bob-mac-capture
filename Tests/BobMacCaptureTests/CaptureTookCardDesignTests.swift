import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureTookCardDesignTests: XCTestCase {
    private func decodeOffer(_ name: String) throws -> CapturePastRecord {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        let response = try JSONDecoder().decode(
            CaptureCommandResponse.self,
            from: Data(contentsOf: url)
        )
        guard case .success(let success) = response else {
            throw NSError(domain: "CaptureTookCardDesignTests", code: 1)
        }
        return try XCTUnwrap(success.pastRecord)
    }

    @available(macOS 26.0, *)
    func testRenderTookCardAtSupportedWidthsAndAppearances() throws {
        try render(
            "took-offer-clean.json",
            name: "capture-took-card-clean",
            widths: [760, CapturePanelLayout.panelMinimumContentWidth]
        )
        var trim = CaptureTookSelectionState(offer: try decodeOffer("took-offer-trim.json"))
        _ = trim.apply(.digit(2))
        try render(selection: trim, name: "capture-took-card-trim-warning", widths: [760])
        try render(
            "took-offer-off-clock.json",
            name: "capture-took-card-off-clock",
            widths: [760]
        )
        var raw = CaptureTookSelectionState(offer: try decodeOffer("took-offer-clean.json"))
        raw.apply(.beginRawEdit)
        try render(selection: raw, name: "capture-took-card-raw", widths: [760])
        var annotated = CaptureTookSelectionState(
            offer: try decodeOffer("took-offer-annotated-gap.json"))
        let lunch = try XCTUnwrap(annotated.slots.firstIndex { $0.gap?.note != nil })
        annotated.highlight(slotIndex: lunch, optionN: 1)
        _ = annotated.apply(.digit(1))
        try render(
            selection: annotated,
            name: "capture-took-card-annotated",
            widths: [CapturePanelLayout.panelMinimumContentWidth]
        )
        var refused = CaptureTookSelectionState(offer: try decodeOffer("took-offer-refusal.json"))
        _ = refused.apply(.digit(9))
        try render(selection: refused, name: "capture-took-card-refuse", widths: [760])
    }

    @available(macOS 26.0, *)
    func testLongTitleAndNoteKeepHeightFixedAcrossWarningAndEditing() throws {
        var offer = try decodeOffer("took-offer-annotated-gap.json")
        let longNote = String(repeating: "lunch with the team ", count: 15)
        let json = String(decoding: try JSONEncoder().encode(offer), as: UTF8.self)
        offer = try JSONDecoder().decode(
            CapturePastRecord.self,
            from: Data(json.replacingOccurrences(of: "lunch", with: longNote).utf8)
        )
        offer = CapturePastRecord(
            supported: offer.supported,
            eligible: offer.eligible,
            reason: offer.reason,
            task: CapturePastRecordTask(
                path: "dev.md",
                blockID: "task",
                title:
                    "Read a very long Claude reset support request that should truncate instead of wrapping the Took card header into the ribbon"
            ),
            source: offer.source,
            name: offer.name,
            clock: offer.clock,
            hue: offer.hue,
            asOf: offer.asOf,
            defaultChoice: offer.defaultChoice,
            slots: offer.slots,
            ribbon: offer.ribbon
        )
        var selection = CaptureTookSelectionState(offer: offer)
        let lunch = try XCTUnwrap(selection.slots.firstIndex { $0.gap?.note != nil })
        selection.highlight(slotIndex: lunch, optionN: 1)
        let clean = selection
        XCTAssertNil(selection.apply(.digit(1)))
        XCTAssertTrue(selection.warningText?.contains(longNote) == true)
        var editing = selection
        editing.apply(.beginRawEdit)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let width = CapturePanelLayout.panelMinimumContentWidth
            let heights = [clean, selection, editing].map { state in
                let host = NSHostingView(
                    rootView: TookCardFixtureHost(selection: state).frame(width: width)
                )
                host.appearance = NSAppearance(named: appearance)
                host.layoutSubtreeIfNeeded()
                return host.fittingSize.height
            }
            XCTAssertLessThan(heights[0], 420)
            XCTAssertGreaterThan(heights[0], 120)
            XCTAssertEqual(heights[0], heights[1])
            XCTAssertEqual(heights[0], heights[2])
        }
        try render(
            selection: selection,
            name: "capture-took-card-long-title",
            widths: [CapturePanelLayout.panelMinimumContentWidth]
        )
    }

    @available(macOS 26.0, *)
    func testRibbonRendersBesideTheCard() throws {
        let selection = CaptureTookSelectionState(offer: try decodeOffer("took-offer-clean.json"))
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            try RenderFixtureWriter.write(
                CaptureTookRibbonView(input: selection.ribbonInput)
                    .padding(12)
                    .frame(width: 640),
                name: "capture-took-ribbon-clean",
                width: 640,
                appearance: appearance
            )
        }
    }

    @available(macOS 26.0, *)
    func testAccessibilityAnnouncementCombinesSelectionAndWarning() throws {
        var selection = CaptureTookSelectionState(offer: try decodeOffer("took-offer-trim.json"))
        _ = selection.apply(.digit(2))
        XCTAssertTrue(selection.cardAccessibilityLabel.contains("Took,"))
        XCTAssertTrue(selection.selectionAnnouncement.contains("How long did it take?"))
        XCTAssertTrue(selection.selectionAnnouncement.contains("MEET"))
        XCTAssertTrue(selection.warningIsActive)
        XCTAssertEqual(selection.clockDescription, "Worked")
        let host = NSHostingView(rootView: TookCardFixtureHost(selection: selection))
        host.frame = NSRect(x: 0, y: 0, width: 640, height: 280)
        host.layoutSubtreeIfNeeded()
        XCTAssertFalse(host.fittingSize.width.isNaN)
    }

    @available(macOS 26.0, *)
    private func render(
        _ fixture: String,
        name: String,
        widths: [CGFloat]
    ) throws {
        try render(
            selection: CaptureTookSelectionState(offer: try decodeOffer(fixture)),
            name: name,
            widths: widths
        )
    }

    @available(macOS 26.0, *)
    private func render(
        selection: CaptureTookSelectionState,
        name: String,
        widths: [CGFloat]
    ) throws {
        let view = TookCardFixtureHost(selection: selection)
        for width in widths {
            try RenderFixtureWriter.write(view, name: name, width: width, appearance: .aqua)
            try RenderFixtureWriter.write(view, name: name, width: width, appearance: .darkAqua)
        }
    }
}

@available(macOS 26.0, *)
private struct TookCardFixtureHost: View {
    @State private var selection: CaptureTookSelectionState

    init(selection: CaptureTookSelectionState) {
        _selection = State(initialValue: selection)
    }

    var body: some View {
        CaptureTookCard(selection: $selection, previewMode: true, onIntent: { _ in })
            .padding(18)
    }
}
