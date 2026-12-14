import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Hosted geometry for the capture-panel title overlay: alignment with the
/// traffic lights, centering at both widths, and zero layout change across
/// every title state, including both-halves-dirty and a longer future
/// version.
@MainActor
final class CapturePanelTitleLayoutTests: XCTestCase {
    private static let appVersion = "0.1.0+926.gca8f86d"
    private static let dirtyAppVersion = "0.1.0+926.gca8f86d.dirty"

    private struct TitleCase {
        let name: String
        let versionOutput: String?
        let versionExit: String?
        let delaySeconds: String?
        let acknowledgedCli: String?
        let acknowledgedApp: String?
        let appVersion: String?
        let usesNilClient: Bool
        let expectedCliText: String?
        let expectCliUpdated: Bool
        let expectAppUpdated: Bool
    }

    private var controllers: [CapturePanelController] = []

    private var titleCases: [TitleCase] {
        [
            TitleCase(
                name: "clean",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                acknowledgedApp: Self.appVersion,
                appVersion: Self.appVersion,
                usesNilClient: false,
                expectedCliText: "0.8.0+130.g9b60a31",
                expectCliUpdated: false,
                expectAppUpdated: false
            ),
            TitleCase(
                name: "tagged",
                versionOutput: "bob 0.8.0",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                acknowledgedApp: Self.appVersion,
                appVersion: Self.appVersion,
                usesNilClient: false,
                expectedCliText: "0.8.0",
                expectCliUpdated: false,
                expectAppUpdated: false
            ),
            TitleCase(
                name: "pending",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                delaySeconds: "120",
                acknowledgedCli: nil,
                acknowledgedApp: nil,
                appVersion: Self.appVersion,
                usesNilClient: false,
                expectedCliText: "…",
                expectCliUpdated: false,
                expectAppUpdated: false
            ),
            TitleCase(
                name: "unknown",
                versionOutput: nil,
                versionExit: "1",
                delaySeconds: nil,
                acknowledgedCli: nil,
                acknowledgedApp: nil,
                appVersion: Self.appVersion,
                usesNilClient: false,
                expectedCliText: "unknown",
                expectCliUpdated: false,
                expectAppUpdated: false
            ),
            TitleCase(
                name: "notFound",
                versionOutput: nil,
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                acknowledgedApp: nil,
                appVersion: Self.appVersion,
                usesNilClient: true,
                expectedCliText: "not found",
                expectCliUpdated: false,
                expectAppUpdated: false
            ),
            TitleCase(
                name: "updatedCli",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: "0.7.0",
                acknowledgedApp: Self.appVersion,
                appVersion: Self.appVersion,
                usesNilClient: false,
                expectedCliText: "0.8.0+130.g9b60a31",
                expectCliUpdated: true,
                expectAppUpdated: false
            ),
            TitleCase(
                name: "dirtyWorst",
                versionOutput: "bob 0.8.0+130.g9b60a31.dirty",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                acknowledgedApp: Self.dirtyAppVersion,
                appVersion: Self.dirtyAppVersion,
                usesNilClient: false,
                expectedCliText: "0.8.0+130.g9b60a31.dirty",
                expectCliUpdated: false,
                expectAppUpdated: false
            ),
            TitleCase(
                name: "futureLong",
                versionOutput: "bob 0.10.12+1234.g9b60a31.dirty",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                acknowledgedApp: Self.dirtyAppVersion,
                appVersion: Self.dirtyAppVersion,
                usesNilClient: false,
                expectedCliText: "0.10.12+1234.g9b60a31.dirty",
                expectCliUpdated: false,
                expectAppUpdated: false
            ),
            TitleCase(
                name: "updatedApp",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: "0.8.0+130.g9b60a31",
                acknowledgedApp: "0.1.0+925.gca8f86d",
                appVersion: Self.appVersion,
                usesNilClient: false,
                expectedCliText: "0.8.0+130.g9b60a31",
                expectCliUpdated: false,
                expectAppUpdated: true
            ),
        ]
    }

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

    private func makeClient(_ titleCase: TitleCase) throws -> BobProcessClient {
        var full = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_VERSION_OUTPUT": "bob 0.8.0",
        ]
        if let versionOutput = titleCase.versionOutput {
            full["FAKE_BOB_VERSION_OUTPUT"] = versionOutput
        }
        if let versionExit = titleCase.versionExit {
            full["FAKE_BOB_VERSION_EXIT"] = versionExit
        }
        if let delaySeconds = titleCase.delaySeconds {
            full["FAKE_BOB_DELAY_SECONDS"] = delaySeconds
        }
        return BobProcessClient(executablePath: try fakeBobPath(), environment: full)
    }

    private func makeStore(_ titleCase: TitleCase) async throws -> BobVersionStore {
        let defaults = makeDefaults()
        if let acknowledgedCli = titleCase.acknowledgedCli {
            defaults.set(
                acknowledgedCli,
                forKey: BobVersionStore.acknowledgedVersionDefaultsKey
            )
        }
        if let acknowledgedApp = titleCase.acknowledgedApp {
            defaults.set(
                acknowledgedApp,
                forKey: BobVersionStore.appAcknowledgedVersionDefaultsKey
            )
        }
        let store: BobVersionStore
        if titleCase.usesNilClient {
            store = BobVersionStore(
                processClient: nil,
                defaults: defaults,
                appVersion: titleCase.appVersion
            )
        } else {
            store = BobVersionStore(
                processClient: try makeClient(titleCase),
                defaults: defaults,
                appVersion: titleCase.appVersion
            )
        }
        if titleCase.delaySeconds != nil {
            // The read stays in flight for the whole test: the title must be
            // measured while still pending.
            store.refresh(reason: .launch)
            XCTAssertEqual(store.presentation.cli.state, .pending, titleCase.name)
        } else if !titleCase.usesNilClient {
            store.refresh(reason: .launch)
            if titleCase.versionExit != nil {
                await waitUntil { store.presentation.cli.state == .unknown }
            } else {
                await waitUntil {
                    store.presentation.cli.fullText == titleCase.expectedCliText
                }
                await waitUntil {
                    store.presentation.cli.updated == titleCase.expectCliUpdated
                        && store.presentation.app.updated == titleCase.expectAppUpdated
                }
            }
        }
        XCTAssertEqual(
            store.presentation.cli.fullText,
            titleCase.expectedCliText,
            titleCase.name
        )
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

    private struct TitleSnapshot {
        let name: String
        let maxY: CGFloat
        let metrics: CapturePanelContentMetrics?
        let editorMaxY: CGFloat
        let footerHeight: CGFloat
    }

    /// One panel per title state, measured at both widths: the title shares
    /// the traffic-lights line, stays centred, and clears the zoom button,
    /// while the eye line and content metrics never move across states.
    func testTitleGeometryAndMetricsInEveryState() async throws {
        var stores: [(String, BobVersionStore)] = []
        for titleCase in titleCases {
            stores.append((titleCase.name, try await makeStore(titleCase)))
        }
        let widths = [
            CapturePanelLayout.panelInitialContentWidth,
            CapturePanelLayout.panelMinimumContentWidth,
        ]
        var snapshotsByWidth: [CGFloat: [TitleSnapshot]] = [:]
        for (name, store) in stores {
            let (model, controller, panel) = try makeHostedPanel(store: store)
            defer { panel.orderOut(nil) }
            for width in widths {
                panel.setContentSize(
                    NSSize(width: width, height: panel.contentLayoutRect.height)
                )
                guard let title = waitForTitle(panel) else {
                    XCTFail(
                        "Expected capture-panel title anchor "
                            + "at width \(width) (\(name))"
                    )
                    return
                }
                guard let closeButton = panel.standardWindowButton(.closeButton)
                else {
                    XCTFail("Expected close button (\(name))")
                    return
                }
                guard let contentView = panel.contentView else {
                    XCTFail("Expected content view (\(name))")
                    return
                }
                let titleInWindow = title.convert(title.bounds, to: nil)
                let closeInWindow = closeButton.convert(closeButton.bounds, to: nil)
                XCTAssertEqual(
                    titleInWindow.midY,
                    closeInWindow.midY,
                    accuracy: 1,
                    "title midY at width \(width) (\(name))"
                )
                let contentInWindow = contentView.convert(
                    contentView.bounds,
                    to: nil
                )
                XCTAssertEqual(
                    titleInWindow.midX,
                    contentInWindow.midX,
                    accuracy: 1,
                    "title midX at width \(width) (\(name))"
                )
                if let zoom = panel.standardWindowButton(.zoomButton) {
                    let zoomInWindow = zoom.convert(zoom.bounds, to: nil)
                    XCTAssertFalse(
                        titleInWindow.intersects(zoomInWindow),
                        "title intersects zoom at width \(width) (\(name))"
                    )
                }
                settlePanel(panel)
                let editors = editableTextViews(in: panel.contentView)
                let editorMaxY =
                    editors.first.map {
                        $0.convert($0.bounds, to: nil).maxY
                    } ?? 0
                snapshotsByWidth[width, default: []].append(
                    TitleSnapshot(
                        name: name,
                        maxY: panel.frame.maxY,
                        metrics: controller.latestContentMetricsForTests,
                        editorMaxY: editorMaxY,
                        footerHeight: model.footerHeight
                    )
                )
            }
        }
        for width in widths {
            guard let snapshots = snapshotsByWidth[width],
                snapshots.count == stores.count
            else {
                XCTFail("Missing snapshots at width \(width)")
                continue
            }
            let first = snapshots[0]
            for snapshot in snapshots.dropFirst() {
                XCTAssertEqual(
                    snapshot.maxY,
                    first.maxY,
                    accuracy: 0.5,
                    "\(snapshot.name) at \(width)"
                )
                XCTAssertEqual(
                    snapshot.metrics,
                    first.metrics,
                    "\(snapshot.name) at \(width)"
                )
                XCTAssertEqual(
                    snapshot.editorMaxY,
                    first.editorMaxY,
                    accuracy: 0.5,
                    "\(snapshot.name) at \(width)"
                )
                XCTAssertEqual(
                    snapshot.footerHeight,
                    first.footerHeight,
                    "\(snapshot.name) at \(width)"
                )
            }
        }
    }
}
