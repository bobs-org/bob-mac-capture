import AppKit
import Foundation
import SwiftUI
import XCTest

@testable import BobMacCapture
@testable import RefsCore

@MainActor
final class RefsCopyComponentsTests: XCTestCase {
    func testFakePasteboardRecordsPayloadsAndCanFail() {
        let pasteboard = FakePasteboard()
        XCTAssertTrue(pasteboard.write(.text("[[ref/chat/a]]")))
        let file = URL(fileURLWithPath: "/vault/lib/chat/a.pdf")
        XCTAssertTrue(pasteboard.write(.fileURL(file)))
        XCTAssertEqual(
            pasteboard.payloads,
            [.text("[[ref/chat/a]]"), .fileURL(file)]
        )
        XCTAssertEqual(pasteboard.strings, ["[[ref/chat/a]]"])

        pasteboard.copy("legacy")
        XCTAssertEqual(pasteboard.strings.last, "legacy")

        pasteboard.failWrites = true
        XCTAssertFalse(pasteboard.write(.text("nope")))
        XCTAssertEqual(pasteboard.strings.last, "legacy")
        XCTAssertEqual(pasteboard.payloads.count, 3)
    }

    func testHUDFrameCentersOnHost() {
        let host = NSRect(x: 100, y: 200, width: 880, height: 560)
        let size = NSSize(width: 240, height: 48)
        let frame = RefsCopyHUDController.frame(centeredOn: host, size: size)
        XCTAssertEqual(frame.width, 240)
        XCTAssertEqual(frame.height, 48)
        XCTAssertEqual(frame.midX, host.midX)
        XCTAssertEqual(frame.midY, host.midY)
        XCTAssertEqual(frame.origin.x, 100 + (880 - 240) / 2)
        XCTAssertEqual(frame.origin.y, 200 + (560 - 48) / 2)
    }

    func testBottomCenterPlacementCentersHorizontallyAndClampsInsideHost() {
        let host = NSRect(x: -1440, y: 120, width: 900, height: 640)
        let size = NSSize(width: 260, height: 44)
        let frame = RefsGlassToastController.frame(bottomCenterIn: host, inset: 16, size: size)
        XCTAssertEqual(frame.width, 260)
        XCTAssertEqual(frame.height, 44)
        XCTAssertEqual(frame.midX, host.midX)
        XCTAssertEqual(frame.minY, host.minY + 16)
        XCTAssertTrue(host.contains(frame))

        let narrowHost = NSRect(x: 50, y: 80, width: 180, height: 60)
        let clamped = GlassPanelHost.frame(
            size: NSSize(width: 320, height: 48),
            placement: .bottomCenter(in: narrowHost, inset: 16)
        )
        XCTAssertEqual(clamped.width, 148)
        XCTAssertEqual(clamped.height, 28)
        XCTAssertEqual(clamped.midX, narrowHost.midX)
        XCTAssertEqual(clamped.minY, narrowHost.minY + 16)
        XCTAssertTrue(narrowHost.contains(clamped))

        let tinyHost = NSRect(x: 10, y: 20, width: 40, height: 20)
        let tiny = GlassPanelHost.frame(
            size: NSSize(width: 100, height: 48),
            placement: .bottomCenter(in: tinyHost, inset: 16)
        )
        XCTAssertGreaterThanOrEqual(tiny.minX, tinyHost.minX)
        XCTAssertLessThanOrEqual(tiny.maxX, tinyHost.maxX)
        XCTAssertGreaterThanOrEqual(tiny.minY, tinyHost.minY)
        XCTAssertLessThanOrEqual(tiny.maxY, tinyHost.maxY)
    }

    func testBackgroundTabAndInfoToastStyles() {
        XCTAssertEqual(RefsGlassToastStyle.backgroundTab.symbolName, "plus.square.on.square")
        XCTAssertEqual(
            RefsGlassToastStyle.backgroundTab.color,
            Color(red: 0.376, green: 0.647, blue: 0.980)
        )
        XCTAssertEqual(RefsGlassToastStyle.info.symbolName, "info.circle")
        XCTAssertEqual(RefsGlassToastStyle.info.color, .secondary)
    }

    func testShowBottomCenterTimingAndAccessibilityPreferences() {
        let host = NSRect(x: 100, y: 100, width: 800, height: 600)

        let animated = RefsGlassToastController(
            reduceMotion: { false },
            reduceTransparency: { false }
        )
        defer { animated.dismiss() }
        animated.showBottomCenter(
            title: "Opened in background",
            value: "docs.paperclip.ing/guides",
            detail: "artifacts",
            style: .backgroundTab,
            in: host
        )
        XCTAssertEqual(
            animated.lastPresentationMetrics,
            RefsGlassToastController.PresentationMetrics(
                holdDuration: 1.5,
                fadeInDuration: 0.1,
                fadeOutDuration: 0.3,
                rises: true,
                opaqueFallback: false
            )
        )
        XCTAssertTrue(animated.isGlassEffectActive)

        animated.showBottomCenter(
            title: "No clickable links in view",
            style: .info,
            in: host
        )
        XCTAssertEqual(animated.lastPresentationMetrics?.holdDuration, 1.2)

        animated.showBottomCenter(
            title: "Allow Chrome control",
            style: .warning,
            holdDuration: 2.5,
            in: host
        )
        XCTAssertEqual(animated.lastPresentationMetrics?.holdDuration, 2.5)

        let reducedMotion = RefsGlassToastController(
            reduceMotion: { true },
            reduceTransparency: { false }
        )
        defer { reducedMotion.dismiss() }
        reducedMotion.showBottomCenter(
            title: "Opened in background",
            value: "docs.paperclip.ing/guides",
            style: .backgroundTab,
            in: host
        )
        XCTAssertEqual(
            reducedMotion.lastPresentationMetrics,
            RefsGlassToastController.PresentationMetrics(
                holdDuration: 1.5,
                fadeInDuration: 0,
                fadeOutDuration: 0,
                rises: false,
                opaqueFallback: false
            )
        )

        let opaque = RefsGlassToastController(
            reduceMotion: { false },
            reduceTransparency: { true }
        )
        defer { opaque.dismiss() }
        opaque.showBottomCenter(
            title: "Opened in background",
            value: "docs.paperclip.ing/guides",
            style: .backgroundTab,
            in: host
        )
        XCTAssertEqual(opaque.lastPresentationMetrics?.opaqueFallback, true)
        XCTAssertFalse(opaque.isGlassEffectActive)
    }

    func testEmptyValueToastOmitsSecondRowAndStaysCompact() {
        let oneLine = NSHostingController(
            rootView: RefsGlassToastView(
                title: "No clickable links in view",
                value: "",
                detail: nil,
                style: .info,
                previewMode: true
            )
        )
        let twoLine = NSHostingController(
            rootView: RefsGlassToastView(
                title: "Opened in background",
                value: "docs.paperclip.ing/guides",
                detail: nil,
                style: .backgroundTab,
                previewMode: true
            )
        )
        let oneLineSize = oneLine.sizeThatFits(in: CGSize(width: 480, height: 200))
        let twoLineSize = twoLine.sizeThatFits(in: CGSize(width: 480, height: 200))
        XCTAssertGreaterThan(oneLineSize.height, 0)
        XCTAssertLessThan(oneLineSize.height, twoLineSize.height)
    }

    func testHUDPanelNeverTakesKey() {
        let panel = RefsCopyHUDController.makePanel()
        XCTAssertTrue(panel.styleMask.contains(.borderless))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertTrue(panel.isFloatingPanel)
        XCTAssertEqual(panel.level.rawValue, NSWindow.Level.floating.rawValue)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(panel.collectionBehavior.contains(.transient))
        XCTAssertTrue(panel.collectionBehavior.contains(.ignoresCycle))
        XCTAssertFalse(panel.isOpaque)
        XCTAssertFalse(panel.hasShadow)
    }

    func testClosedTabToastStyleUsesCloseGlyph() {
        XCTAssertEqual(RefsGlassToastStyle.closedTab.symbolName, "xmark.square.fill")
        XCTAssertEqual(RefsGlassToastStyle.closedTab.color, .secondary)
        let withDetail = RefsTabClosePresentation.toast(
            title: "Attention Is All You Need",
            canReopen: true
        )
        let withoutDetail = RefsTabClosePresentation.toast(
            title: "Attention Is All You Need",
            canReopen: false
        )
        XCTAssertEqual(withDetail.detail, "⇧⌘T reopens")
        XCTAssertNil(withoutDetail.detail)
        let lastQuit = RefsTabClosePresentation.lastToast(
            title: "Attention Is All You Need",
            highlightsQuit: true
        )
        let lastOpen = RefsTabClosePresentation.lastToast(
            title: "Attention Is All You Need",
            highlightsQuit: false
        )
        XCTAssertEqual(lastQuit.detail, "Highlights quit")
        XCTAssertNil(lastOpen.detail)
        _ = RefsGlassToastView(
            title: withoutDetail.title,
            value: withoutDetail.value,
            detail: withoutDetail.detail,
            style: .closedTab,
            previewMode: true
        )
        _ = RefsGlassToastView(
            title: lastOpen.title,
            value: lastOpen.value,
            detail: lastOpen.detail,
            style: .closedTab,
            previewMode: true
        )
    }

    func testCopyCardMetricsMatchTokens() {
        let metrics = RefsVisualTokens.copyCardMetrics
        XCTAssertEqual(metrics.headerHeight, 44)
        XCTAssertEqual(metrics.rowHeight, 24)
        XCTAssertEqual(metrics.separatorHeight, 9)
        XCTAssertEqual(metrics.notesHeaderHeight, 22)
        XCTAssertEqual(metrics.messageLineHeight, 20)
        XCTAssertEqual(metrics.verticalPadding, 36)
        XCTAssertEqual(RefsVisualTokens.copyCardPickerRowHeight, 36)
        XCTAssertEqual(RefsVisualTokens.copyCardKeycapSize, 18)
        XCTAssertEqual(RefsVisualTokens.copyCardLabelWidth, 92)
        XCTAssertEqual(RefsVisualTokens.copyHUDMaxValueWidth, 380)
        XCTAssertEqual(RefsVisualTokens.copyCardCodeWellRadius, 8)
        XCTAssertEqual(RefsVisualTokens.copyCardCodeWellHeaderHeight, 18)
        XCTAssertEqual(RefsVisualTokens.copyCardCodeLineHeight, 16)
        XCTAssertEqual(RefsVisualTokens.copyCardCodeFontSize, 12)
        XCTAssertEqual(RefsVisualTokens.copyCardCodeFadeWidth, 8)
        XCTAssertEqual(RefsVisualTokens.copyCardLanguageChipMinWidth, 52)
    }

    func testLongCodeAndLinkPreviewLinesDoNotWidenCopyCard() throws {
        let column = 880 - RefsVisualTokens.listWidth(panelWidth: 880)
        for card in [try longCodePickerCard(), longLinkPickerCard()] {
            let hosted = NSHostingController(
                rootView: RefsCopyCardView(card: card, previewMode: true)
            )
            let size = hosted.sizeThatFits(in: CGSize(width: column, height: 480))
            XCTAssertLessThanOrEqual(size.width, column + 0.5)
        }
    }

    private func longCodePickerCard() throws -> RefsCopyCard {
        let item = makeItem()
        let line = String(repeating: "x", count: 400)
        let response = try JSONDecoder().decode(
            RefsCodeResponse.self,
            from: JSONSerialization.data(withJSONObject: [
                "reference": ["path": item.id, "title": item.rawTitle],
                "status": "available",
                "blocks": [["n": 1, "summary": line, "text": line]],
            ])
        )
        var card = RefsCopyCard(
            token: 1,
            item: item,
            absolutePDFPath: nil,
            pdfExists: false,
            notes: .unavailable,
            noteCapacity: 0,
            code: .loaded(response)
        )
        _ = card.handle(.key(.codePicker))
        return card
    }

    private func longLinkPickerCard() -> RefsCopyCard {
        let item = makeItem()
        let url = "https://example.com/" + String(repeating: "long-path-segment/", count: 30)
        let response = RefsLinksResponse(
            reference: RefsCodeReference(path: item.id, title: item.rawTitle),
            status: .available,
            links: [RefsLink(number: 1, url: url, label: "Long URL", site: "example.com")]
        )
        var card = RefsCopyCard(
            token: 2,
            item: item,
            absolutePDFPath: nil,
            pdfExists: false,
            notes: .unavailable,
            noteCapacity: 0,
            links: .loaded(response)
        )
        _ = card.handle(.key(.linkPicker))
        return card
    }

    private func makeItem() -> RefItem {
        RefItem(
            id: "ref/chat/preview.md",
            link: "[[ref/chat/preview]]",
            rawTitle: "Long preview regression",
            stem: "preview",
            markerID: .absent,
            kind: .chat,
            state: .ready,
            isBlocked: false,
            pdfPath: "lib/chat/preview.pdf",
            sourceMarkdown: ".bob/ref-sources/chat/preview/source.md"
        )
    }
}