import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Hosted geometry for the capture-panel title overlay: alignment with the
/// traffic lights, centering at both widths, and zero layout change across
/// version states.
@MainActor
final class CapturePanelTitleLayoutTests: XCTestCase {
    private var controllers: [CapturePanelController] = []

    private func fakeBobPath() throws -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func makeDefaults() -> UserDefaults {
        let name = "bob-title-layout-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func makeClient(environment: [String: String] = [:]) throws
        -> BobProcessClient
    {
        var full = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_VERSION_OUTPUT": "bob 0.8.0",
        ]
        for (key, value) in environment {
            full[key] = value
        }
        return BobProcessClient(executablePath: try fakeBobPath(), environment: full)
    }

    private func makeStore(
        environment: [String: String] = [:],
        acknowledged: String? = nil
    ) async throws -> BobVersionStore {
        let defaults = makeDefaults()
        if let acknowledged {
            defaults.set(acknowledged, forKey: BobVersionStore.acknowledgedVersionDefaultsKey)
        }
        let client = try makeClient(environment: environment)
        let store = BobVersionStore(processClient: client, defaults: defaults)
        store.refresh(reason: .launch)
        if environment["FAKE_BOB_VERSION_EXIT"] == "1" {
            await waitUntil { store.settingsLabel == "Unknown" }
        } else if acknowledged != nil {
            await waitUntil { store.presentation.emphasis == .updated }
        } else {
            await waitUntil { store.presentation.versionText == "(0.8.0)" }
        }
        return store
    }

    private func makeHostedPanel(store: BobVersionStore) throws -> (
        CapturePanelModel, CapturePanelController, NSPanel
    ) {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.bobVersionStore = store
        let controller = CapturePanelController(model: model)
        controllers.append(controller)
        let panel = controller.makePanelIfNeeded()
        guard panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame != nil else {
            throw XCTSkip("no visible frame on this host")
        }
        controller.show()
        return (model, controller, panel)
    }

    private func settlePanel(_ panel: NSPanel, timeout: TimeInterval = 5) {
        let deadline = Date().addingTimeInterval(timeout)
        var last: CGFloat = -1_000_000
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
            panel.contentView?.layoutSubtreeIfNeeded()
            let height = panel.frame.height
            if abs(height - last) < 0.5 {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
                panel.contentView?.layoutSubtreeIfNeeded()
                return
            }
            last = height
        }
    }

    private func titleAnchor(in view: NSView?) -> CapturePanelTitleAnchorView? {
        guard let view else {
            return nil
        }
        if let title = view as? CapturePanelTitleAnchorView {
            return title
        }
        for subview in view.subviews {
            if let found = titleAnchor(in: subview) {
                return found
            }
        }
        return nil
    }

    private func waitForTitle(
        _ panel: NSPanel,
        timeout: TimeInterval = 5
    ) -> CapturePanelTitleAnchorView? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            settlePanel(panel, timeout: 0.3)
            if let title = titleAnchor(in: panel.contentView), title.bounds.width > 1 {
                return title
            }
        }
        return titleAnchor(in: panel.contentView)
    }

    private func editableTextViews(in view: NSView?) -> [NSTextView] {
        guard let view else {
            return []
        }
        var out: [NSTextView] = []
        if let textView = view as? NSTextView, textView.isEditable {
            out.append(textView)
        }
        for subview in view.subviews {
            out.append(contentsOf: editableTextViews(in: subview))
        }
        return out
    }

    func testTitleMidYMatchesCloseButton() async throws {
        let store = try await makeStore()
        let (_, _, panel) = try makeHostedPanel(store: store)
        defer { panel.orderOut(nil) }
        guard let title = waitForTitle(panel) else {
            XCTFail("Expected capture-panel title anchor")
            return
        }
        guard let closeButton = panel.standardWindowButton(.closeButton) else {
            XCTFail("Expected close button")
            return
        }
        let titleInWindow = title.convert(title.bounds, to: nil)
        let closeInWindow = closeButton.convert(closeButton.bounds, to: nil)
        XCTAssertEqual(titleInWindow.midY, closeInWindow.midY, accuracy: 1)
    }

    func testTitleCenteredAndClearOfZoomAtBothWidths() async throws {
        let store = try await makeStore()
        let (_, _, panel) = try makeHostedPanel(store: store)
        defer { panel.orderOut(nil) }
        let widths = [
            CapturePanelLayout.panelInitialContentWidth,
            CapturePanelLayout.panelMinimumContentWidth,
        ]
        for width in widths {
            panel.setContentSize(
                NSSize(width: width, height: panel.contentLayoutRect.height)
            )
            guard let title = waitForTitle(panel) else {
                XCTFail("Expected capture-panel title anchor at width \(width)")
                return
            }
            guard let contentView = panel.contentView else {
                XCTFail("Expected content view")
                return
            }
            let titleInWindow = title.convert(title.bounds, to: nil)
            let contentInWindow = contentView.convert(contentView.bounds, to: nil)
            XCTAssertEqual(
                titleInWindow.midX,
                contentInWindow.midX,
                accuracy: 1,
                "title midX at width \(width)"
            )
            if let zoom = panel.standardWindowButton(.zoomButton) {
                let zoomInWindow = zoom.convert(zoom.bounds, to: nil)
                XCTAssertFalse(
                    titleInWindow.intersects(zoomInWindow),
                    "title intersects zoom at width \(width)"
                )
            }
        }
    }

    func testContentMetricsAndEyeLineUnchangedAcrossVersionStates() async throws {
        let unknown = try await makeStore(environment: ["FAKE_BOB_VERSION_EXIT": "1"])
        let quiet = try await makeStore()
        let updated = try await makeStore(acknowledged: "0.7.0")
        XCTAssertNil(unknown.presentation.versionText)
        XCTAssertEqual(quiet.presentation.versionText, "(0.8.0)")
        XCTAssertEqual(quiet.presentation.emphasis, .quiet)
        XCTAssertEqual(updated.presentation.versionText, "(0.8.0)")
        XCTAssertEqual(updated.presentation.emphasis, .updated)

        var snapshots:
            [(
                maxY: CGFloat,
                metrics: CapturePanelContentMetrics?,
                editorMaxY: CGFloat,
                footerHeight: CGFloat
            )] = []
        for store in [unknown, quiet, updated] {
            let (model, controller, panel) = try makeHostedPanel(store: store)
            defer { panel.orderOut(nil) }
            _ = waitForTitle(panel)
            settlePanel(panel)
            let editors = editableTextViews(in: panel.contentView)
            let editorMaxY =
                editors.first.map {
                    $0.convert($0.bounds, to: nil).maxY
                } ?? 0
            snapshots.append(
                (
                    maxY: panel.frame.maxY,
                    metrics: controller.latestContentMetricsForTests,
                    editorMaxY: editorMaxY,
                    footerHeight: model.footerHeight
                )
            )
        }
        XCTAssertEqual(snapshots.count, 3)
        let first = snapshots[0]
        for snapshot in snapshots.dropFirst() {
            XCTAssertEqual(snapshot.maxY, first.maxY, accuracy: 0.5)
            XCTAssertEqual(snapshot.metrics, first.metrics)
            XCTAssertEqual(snapshot.editorMaxY, first.editorMaxY, accuracy: 0.5)
            XCTAssertEqual(snapshot.footerHeight, first.footerHeight, accuracy: 0.5)
        }
    }
}
