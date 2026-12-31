import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Rendered-image review for the capture-panel title bar: every honest state at
/// both panel widths, in both appearances. Download the CI
/// `render-fixtures` artifact and look at these before landing.
///
/// The dark fixtures show the glyph dimmer than the app does: `ImageRenderer`
/// mistints template images in dark mode. On screen the glyph matches the
/// secondary version text.
@available(macOS 26.0, *)
@MainActor
final class CapturePanelTitleDesignTests: XCTestCase {
    private struct TitleState {
        let name: String
        let versionOutput: String?
        let versionExit: String?
        let acknowledgedCli: String?
        let usesNilClient: Bool
        let refreshes: Bool
        let expectedCliText: String
        var capacity = CapturePanelTitleCapacity.none
    }

    private var states: [TitleState] {
        versionStates + capacityStates
    }

    private var versionStates: [TitleState] {
        [
            TitleState(
                name: "normal",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.8.0+130.g9b60a31"
            ),
            TitleState(
                name: "updated-cli",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                acknowledgedCli: "0.7.0",
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.8.0+130.g9b60a31"
            ),
            TitleState(
                name: "dirty",
                versionOutput: "bob 0.8.0+130.g9b60a31.dirty",
                versionExit: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.8.0+130.g9b60a31.dirty"
            ),
            TitleState(
                name: "unstamped",
                versionOutput: "bob 0.8.0+unstamped",
                versionExit: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.8.0+unstamped"
            ),
            TitleState(
                name: "unknown",
                versionOutput: nil,
                versionExit: "1",
                acknowledgedCli: nil,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "unknown"
            ),
            TitleState(
                name: "not-found",
                versionOutput: nil,
                versionExit: nil,
                acknowledgedCli: nil,
                usesNilClient: true,
                refreshes: false,
                expectedCliText: "not found"
            ),
            TitleState(
                name: "pending",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                refreshes: false,
                expectedCliText: "…"
            ),
            TitleState(
                name: "future-long",
                versionOutput: "bob 0.10.12+1234.g9b60a31.dirty",
                versionExit: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.10.12+1234.g9b60a31.dirty",
                capacity: .widest
            ),
            TitleState(
                name: "long-hash",
                versionOutput: "bob \(CapturePanelTitleCapacity.longHashVersion)",
                versionExit: nil,
                acknowledgedCli: nil,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: CapturePanelTitleCapacity.longHashVersion,
                capacity: .widest
            ),
        ]
    }

    /// The same clean build beside every form of the fleet's total.
    private var capacityStates: [TitleState] {
        let fleets: [(String, CapturePanelTitleCapacity)] = [
            ("empty", .fleet(0, of: 56, shows: "0/56", "0%")),
            ("idle", .fleet(16, of: 56, shows: "16/56", "29%")),
            ("queued", .fleet(29, of: 56, queued: 1, shows: "29/56", "52%", note: "1 queued")),
            ("busy", Self.busy),
            (
                "nearly-full",
                .fleet(54, of: 56, queued: 3, shows: "54/56", "96%", note: "3 queued")
            ),
            ("full", .fleet(56, of: 56, queued: 4, shows: "56/56", "100%", note: "4 queued")),
            ("over", .fleet(58.24, of: 56, shows: "58.24/56", "104%")),
            (
                "partial",
                .fleet(
                    30, of: 52, missing: ["hypnos"], shows: "30/52", "58%", note: "without hypnos")
            ),
            ("no-reading", .unknown),
            ("wide-name", .wideName),
        ]
        return fleets.map { name, capacity in
            cleanBuild(name: "cap-\(name)", capacity: capacity)
        }
    }

    private static let busy = CapturePanelTitleCapacity.fleet(
        41, of: 56, queued: 5, shows: "41/56", "73%", note: "5 queued")

    private func cleanBuild(name: String, capacity: CapturePanelTitleCapacity) -> TitleState {
        TitleState(
            name: name,
            versionOutput: "bob 0.10.0+391.g896af0d",
            versionExit: nil,
            acknowledgedCli: nil,
            usesNilClient: false,
            refreshes: true,
            expectedCliText: "0.10.0+391.g896af0d",
            capacity: capacity
        )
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
        let name = "bob-title-design-\(UUID().uuidString)"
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

    private func makeStore(_ state: TitleState) async throws -> BobVersionStore {
        let defaults = makeDefaults()
        if let acknowledgedCli = state.acknowledgedCli {
            defaults.set(
                acknowledgedCli,
                forKey: BobVersionStore.acknowledgedVersionDefaultsKey
            )
        }
        let client: BobProcessClient?
        if state.usesNilClient {
            client = nil
        } else {
            var environment = [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_VERSION_OUTPUT": "bob 0.8.0",
            ]
            if let versionOutput = state.versionOutput {
                environment["FAKE_BOB_VERSION_OUTPUT"] = versionOutput
            }
            if let versionExit = state.versionExit {
                environment["FAKE_BOB_VERSION_EXIT"] = versionExit
            }
            client = try BobProcessClient(
                executablePath: fakeBobPath(),
                environment: environment
            )
        }
        let store = BobVersionStore(
            processClient: client,
            defaults: defaults
        )
        if state.refreshes {
            store.refresh(reason: .launch)
            if state.versionExit != nil {
                await waitUntil { store.presentation.cli.state == .unknown }
            } else {
                await waitUntil {
                    store.presentation.cli.fullText == state.expectedCliText
                }
            }
        }
        XCTAssertEqual(
            store.presentation.cli.fullText,
            state.expectedCliText,
            state.name
        )
        return store
    }

    func testRenderTitleStates() async throws {
        for state in states {
            let store = try await makeStore(state)
            let capacityStore = try await state.capacity.makeStore()
            for width in [760, 620] as [CGFloat] {
                let view = CapturePanelTitleBarView(
                    store: store, capacityStore: capacityStore, showsAnchors: false
                )
                .padding(.vertical, 6)
                .environment(\.controlActiveState, .key)
                try RenderFixtureWriter.write(
                    view,
                    name: "panel-title-\(state.name)-\(Int(width))",
                    width: width,
                    appearance: .aqua
                )
                try RenderFixtureWriter.write(
                    view,
                    name: "panel-title-\(state.name)-\(Int(width))",
                    width: width,
                    appearance: .darkAqua
                )
            }
        }
    }

    /// Increase Contrast outlines the gauge and darkens the note.
    func testRenderIncreasedContrast() async throws {
        let state = cleanBuild(name: "contrast", capacity: Self.busy)
        let store = try await makeStore(state)
        let capacityStore = try await state.capacity.makeStore()
        for width in [760, 620] as [CGFloat] {
            for appearance in [
                .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ] as [NSAppearance.Name] {
                try RenderFixtureWriter.writeHosted(
                    CapturePanelTitleBarView(
                        store: store, capacityStore: capacityStore, showsAnchors: false
                    )
                    .padding(.vertical, 6)
                    .environment(\.controlActiveState, .key)
                    .environment(\._colorSchemeContrast, .increased),
                    name: "panel-title-cap-busy-contrast-\(Int(width))",
                    size: CGSize(width: width, height: 32),
                    appearance: appearance
                )
            }
        }
    }
}
