import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

@MainActor
final class CapturePanelTranslucencyTests: XCTestCase {
    func testBackdropStyleParsingUsesPopoverForUnknownValues() {
        XCTAssertEqual(CapturePanelBackdropStyle.resolve(nil), .popover)
        XCTAssertEqual(CapturePanelBackdropStyle.resolve("unknown"), .popover)
        XCTAssertEqual(CapturePanelBackdropStyle.resolve("glass"), .glass)
    }

    func testAppearanceSettingsDefaultAndPersist() {
        let suiteName = "CapturePanelTranslucencyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.capturePanelTranslucent)
        XCTAssertEqual(settings.capturePanelBackdrop, "popover")

        settings.capturePanelTranslucent = false
        defaults.set("hudWindow", forKey: "capturePanelBackdrop")
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertFalse(reloaded.capturePanelTranslucent)
        XCTAssertEqual(reloaded.capturePanelBackdrop, "hudWindow")
    }

    func testVisiblePanelAppliesSettingAndAccessibilityFallbacksLive() async throws {
        var reduceTransparency = false
        var increaseContrast = false
        let model = CapturePanelModel()
        let controller = CapturePanelController(
            model: model,
            reduceTransparency: { reduceTransparency },
            increaseContrast: { increaseContrast }
        )
        let panel = controller.makePanelIfNeeded()
        defer { panel.close() }
        panel.orderFrontRegardless()
        XCTAssertTrue(panel.isVisible)

        let hostingView = try XCTUnwrap(panel.contentView as? NSHostingView<CapturePanelView>)
        XCTAssertFalse(panel.isOpaque)
        XCTAssertTrue(panel.backgroundColor.isEqual(NSColor.clear))
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertEqual(panel.alphaValue, 1)
        XCTAssertEqual(hostingView.layer?.backgroundColor?.alpha, 0)
        XCTAssertTrue(hostingView.layer?.isOpaque == false)
        await Task.yield()
        hostingView.layoutSubtreeIfNeeded()
        assertPopoverBackdrop(in: hostingView)
        assertPanelInputBehavior(panel)

        reduceTransparency = true
        controller.refreshAccessibilityDisplayOptions()
        XCTAssertTrue(panel.isOpaque)
        XCTAssertTrue(panel.backgroundColor.isEqual(NSColor.windowBackgroundColor))
        XCTAssertFalse(model.capturePanelTranslucencyEffective)
        XCTAssertTrue(hostingView.layer?.isOpaque == true)
        XCTAssertEqual(
            hostingView.layer?.backgroundColor?.alpha,
            NSColor.windowBackgroundColor.cgColor.alpha
        )
        await Task.yield()
        hostingView.layoutSubtreeIfNeeded()
        XCTAssertTrue(backdropHosts(in: hostingView).isEmpty)
        assertPanelInputBehavior(panel)

        reduceTransparency = false
        controller.refreshAccessibilityDisplayOptions()
        XCTAssertFalse(panel.isOpaque)
        XCTAssertTrue(model.capturePanelTranslucencyEffective)
        await Task.yield()
        hostingView.layoutSubtreeIfNeeded()
        assertPopoverBackdrop(in: hostingView)
        assertPanelInputBehavior(panel)

        increaseContrast = true
        controller.refreshAccessibilityDisplayOptions()
        XCTAssertTrue(model.capturePanelIncreaseContrast)

        controller.setTranslucentBackgroundEnabled(false)
        XCTAssertTrue(panel.isOpaque)
        XCTAssertFalse(model.capturePanelTranslucencyEffective)
        assertPanelInputBehavior(panel)

        controller.setTranslucentBackgroundEnabled(true)
        XCTAssertFalse(panel.isOpaque)
        XCTAssertTrue(model.capturePanelTranslucencyEffective)
        XCTAssertTrue(panel.contentView === hostingView)
        assertPanelInputBehavior(panel)
    }

    func testBackdropPreviewModeKeepsOpaqueImageRendererBase() async throws {
        let model = CapturePanelModel()
        model.capturePanelTranslucencyEffective = true
        let host = NSHostingView(
            rootView: CapturePanelView(model: model, previewMode: true)
                .frame(width: 520, height: 180)
                .background(Color(nsColor: .windowBackgroundColor))
        )
        host.frame = NSRect(x: 0, y: 0, width: 520, height: 180)
        host.layoutSubtreeIfNeeded()
        await Task.yield()
        XCTAssertTrue(backdropHosts(in: host).isEmpty)
    }

    func testTranslucencyDoesNotChangeCompactMetricsOrEyeLine() throws {
        let model = CapturePanelModel()
        model.footerHeight = 40
        let controller = CapturePanelController(
            model: model,
            reduceTransparency: { false }
        )
        let panel = controller.makePanelIfNeeded()
        defer { panel.close() }
        let compact = CapturePanelContentHeightPolicy(displayScale: 1).metrics(
            editorHeight: 42,
            auxiliaryHeight: nil,
            footerHeight: 40
        )

        controller.receiveContentMetrics(compact)
        controller.replayLatestContentMetricsForPresentation()
        let translucentInset = model.titlebarSafeAreaInset
        let translucentTop = panel.frame.maxY

        controller.setTranslucentBackgroundEnabled(false)
        controller.receiveContentMetrics(compact)
        controller.replayLatestContentMetricsForPresentation()
        XCTAssertEqual(model.titlebarSafeAreaInset, translucentInset, accuracy: 0.5)
        XCTAssertEqual(panel.frame.maxY, translucentTop, accuracy: 0.5)
    }

    private func backdropHosts(in view: NSView) -> [CapturePanelBackdropHostView] {
        if let host = view as? CapturePanelBackdropHostView {
            return [host]
        }
        return view.subviews.flatMap { backdropHosts(in: $0) }
    }

    private func assertPopoverBackdrop(
        in view: NSView,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let hosts = backdropHosts(in: view)
        XCTAssertEqual(hosts.count, 1, file: file, line: line)
        let effect = hosts.first?.subviews.first as? NSVisualEffectView
        XCTAssertEqual(effect?.material, .popover, file: file, line: line)
        XCTAssertEqual(effect?.blendingMode, .behindWindow, file: file, line: line)
        XCTAssertEqual(effect?.state, .active, file: file, line: line)
    }

    private func assertPanelInputBehavior(_ panel: NSPanel) {
        XCTAssertEqual(panel.alphaValue, 1)
        XCTAssertFalse(panel.ignoresMouseEvents)
    }
}
