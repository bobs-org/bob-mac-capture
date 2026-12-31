import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Hosted geometry for the capture-panel title bar: alignment with the traffic
/// lights, the capacity at the right, the version centered or shifted beside it at
/// both widths, and zero layout change across every state, including a dirty build,
/// a full hash, and the widest capacity.
@available(macOS 26.0, *)
@MainActor
final class CapturePanelTitleLayoutTests: XCTestCase {
    private struct TitleCase {
        let name: String
        let versionOutput: String?
        let versionExit: String?
        let delaySeconds: String?
        let acknowledgedCli: String?
        let usesNilClient: Bool
        let expectedCliText: String?
        let expectCliUpdated: Bool
        let capacity: CapturePanelTitleCapacity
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
                usesNilClient: false,
                expectedCliText: "0.8.0+130.g9b60a31",
                expectCliUpdated: false,
                capacity: .fleet(16, of: 56, shows: "16/56", "29%")
            ),
            TitleCase(
                name: "tagged",
                versionOutput: "bob 0.8.0",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                expectedCliText: "0.8.0",
                expectCliUpdated: false,
                capacity: .none
            ),
            TitleCase(
                name: "pending",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                delaySeconds: "120",
                acknowledgedCli: nil,
                usesNilClient: false,
                expectedCliText: "…",
                expectCliUpdated: false,
                capacity: .none
            ),
            TitleCase(
                name: "unknown",
                versionOutput: nil,
                versionExit: "1",
                delaySeconds: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                expectedCliText: "unknown",
                expectCliUpdated: false,
                capacity: .unknown
            ),
            TitleCase(
                name: "notFound",
                versionOutput: nil,
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                usesNilClient: true,
                expectedCliText: "not found",
                expectCliUpdated: false,
                capacity: .unknown
            ),
            TitleCase(
                name: "updatedCli",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: "0.7.0",
                usesNilClient: false,
                expectedCliText: "0.8.0+130.g9b60a31",
                expectCliUpdated: true,
                capacity: .fleet(29, of: 56, queued: 1, shows: "29/56", "52%", note: "1 queued")
            ),
            TitleCase(
                name: "dirtyWorst",
                versionOutput: "bob 0.8.0+130.g9b60a31.dirty",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                expectedCliText: "0.8.0+130.g9b60a31.dirty",
                expectCliUpdated: false,
                capacity: .fleet(
                    30, of: 52, missing: ["hypnos"], shows: "30/52", "58%", note: "without hypnos")
            ),
            TitleCase(
                name: "futureLong",
                versionOutput: "bob 0.10.12+1234.g9b60a31.dirty",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                expectedCliText: "0.10.12+1234.g9b60a31.dirty",
                expectCliUpdated: false,
                capacity: .widest
            ),
            TitleCase(
                name: "futureLongWideName",
                versionOutput: "bob 0.10.12+1234.g9b60a31.dirty",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                expectedCliText: "0.10.12+1234.g9b60a31.dirty",
                expectCliUpdated: false,
                capacity: .wideName
            ),
            TitleCase(
                name: "longHash",
                versionOutput: "bob \(CapturePanelTitleCapacity.longHashVersion)",
                versionExit: nil,
                delaySeconds: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                expectedCliText: CapturePanelTitleCapacity.longHashVersion,
                expectCliUpdated: false,
                capacity: .widest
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
        let store: BobVersionStore
        if titleCase.usesNilClient {
            store = BobVersionStore(
                processClient: nil,
                defaults: defaults
            )
        } else {
            store = BobVersionStore(
                processClient: try makeClient(titleCase),
                defaults: defaults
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

    private func makeHostedPanel(
        store: BobVersionStore, capacityStore: MachineCapacityStore
    ) throws -> (
        CapturePanelModel, CapturePanelController, NSPanel
    ) {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.bobVersionStore = store
        model.machineCapacityStore = capacityStore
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

    private func anchor(
        _ part: CapturePanelTitleAnchorView.Part, in view: NSView?
    ) -> CapturePanelTitleAnchorView? {
        guard let view else {
            return nil
        }
        if let found = view as? CapturePanelTitleAnchorView, found.part == part {
            return found
        }
        for subview in view.subviews {
            if let found = anchor(part, in: subview) {
                return found
            }
        }
        return nil
    }

    private func waitForVersion(
        _ panel: NSPanel,
        timeout: TimeInterval = 5
    ) -> CapturePanelTitleAnchorView? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            settlePanel(panel, timeout: 0.3)
            if let version = anchor(.version, in: panel.contentView), version.bounds.width > 1 {
                return version
            }
        }
        return anchor(.version, in: panel.contentView)
    }

    /// The capacity ends at the editor's right edge. The version is centered whenever
    /// that leaves 12 points before the capacity, and otherwise ends exactly there.
    private func assertPlacement(
        version: NSRect, capacity: NSRect?, content: NSRect, _ message: String
    ) {
        guard let capacity else {
            XCTAssertEqual(
                version.midX, content.midX, accuracy: 1, "version midX without capacity \(message)")
            return
        }
        XCTAssertEqual(
            capacity.maxX, content.maxX - CapturePanelLayout.rootPadding, accuracy: 1,
            "capacity maxX \(message)")
        let limit = capacity.minX - 12
        if content.midX + version.width / 2 <= limit {
            XCTAssertEqual(
                version.midX, content.midX, accuracy: 1, "version midX \(message)")
        } else {
            XCTAssertEqual(version.maxX, limit, accuracy: 1, "version maxX \(message)")
        }
        XCTAssertGreaterThanOrEqual(
            version.minX, content.minX + 79, "version minX \(message)")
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

    /// One panel per title state, measured at both widths: the version and the
    /// capacity share the traffic-lights line, keep their places, and clear the zoom
    /// button, while the eye line and content metrics never move across states.
    func testTitleGeometryAndMetricsInEveryState() async throws {
        var stores: [(TitleCase, BobVersionStore, MachineCapacityStore)] = []
        for titleCase in titleCases {
            stores.append(
                (
                    titleCase, try await makeStore(titleCase),
                    try await titleCase.capacity.makeStore()
                ))
        }
        let widths = [
            CapturePanelLayout.panelInitialContentWidth,
            CapturePanelLayout.panelMinimumContentWidth,
        ]
        var snapshotsByWidth: [CGFloat: [TitleSnapshot]] = [:]
        for (titleCase, store, capacityStore) in stores {
            let name = titleCase.name
            let (model, controller, panel) = try makeHostedPanel(
                store: store, capacityStore: capacityStore)
            defer { panel.orderOut(nil) }
            for width in widths {
                panel.setContentSize(
                    NSSize(width: width, height: panel.contentLayoutRect.height)
                )
                guard let version = waitForVersion(panel) else {
                    XCTFail(
                        "Expected capture-panel version anchor "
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
                let capacity = anchor(.capacity, in: contentView)
                XCTAssertEqual(
                    capacity != nil, titleCase.capacity.fraction != nil,
                    "capacity at width \(width) (\(name))"
                )
                let versionInWindow = version.convert(version.bounds, to: nil)
                let capacityInWindow = capacity.map { $0.convert($0.bounds, to: nil) }
                let closeInWindow = closeButton.convert(closeButton.bounds, to: nil)
                let zoomInWindow = panel.standardWindowButton(.zoomButton).map {
                    $0.convert($0.bounds, to: nil)
                }
                for (part, frame) in [
                    ("version", versionInWindow), ("capacity", capacityInWindow),
                ] as [(String, NSRect?)] {
                    guard let frame else {
                        continue
                    }
                    XCTAssertEqual(
                        frame.midY,
                        closeInWindow.midY,
                        accuracy: 1,
                        "\(part) midY at width \(width) (\(name))"
                    )
                    if let zoomInWindow {
                        XCTAssertFalse(
                            frame.intersects(zoomInWindow),
                            "\(part) intersects zoom at width \(width) (\(name))"
                        )
                    }
                }
                assertPlacement(
                    version: versionInWindow,
                    capacity: capacityInWindow,
                    content: contentView.convert(contentView.bounds, to: nil),
                    "at width \(width) (\(name))"
                )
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
