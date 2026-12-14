import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Rendered-image review for the capture-panel title: every honest state at
/// both panel widths, in both appearances. Download the CI
/// `render-fixtures` artifact and look at these before landing.
///
/// The dark fixtures show the glyph dimmer than the app does: `ImageRenderer`
/// mistints template images in dark mode. On screen the glyph matches the
/// secondary version text.
@available(macOS 26.0, *)
@MainActor
final class CapturePanelTitleDesignTests: XCTestCase {
    private static let appVersion = "0.1.0+926.gca8f86d"
    private static let dirtyAppVersion = "0.1.0+926.gca8f86d.dirty"

    private struct TitleState {
        let name: String
        let versionOutput: String?
        let versionExit: String?
        let acknowledgedCli: String?
        let acknowledgedApp: String?
        let appVersion: String?
        let usesNilClient: Bool
        let refreshes: Bool
        let expectedCliText: String
    }

    private var states: [TitleState] {
        [
            TitleState(
                name: "normal",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                acknowledgedCli: nil,
                acknowledgedApp: Self.appVersion,
                appVersion: Self.appVersion,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.8.0+130.g9b60a31"
            ),
            TitleState(
                name: "updated-cli",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                acknowledgedCli: "0.7.0",
                acknowledgedApp: Self.appVersion,
                appVersion: Self.appVersion,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.8.0+130.g9b60a31"
            ),
            TitleState(
                name: "updated-app",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                acknowledgedCli: "0.8.0+130.g9b60a31",
                acknowledgedApp: "0.1.0+925.gca8f86d",
                appVersion: Self.appVersion,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.8.0+130.g9b60a31"
            ),
            TitleState(
                name: "dirty",
                versionOutput: "bob 0.8.0+130.g9b60a31.dirty",
                versionExit: nil,
                acknowledgedCli: nil,
                acknowledgedApp: Self.dirtyAppVersion,
                appVersion: Self.dirtyAppVersion,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.8.0+130.g9b60a31.dirty"
            ),
            TitleState(
                name: "unstamped",
                versionOutput: "bob 0.8.0+unstamped",
                versionExit: nil,
                acknowledgedCli: nil,
                acknowledgedApp: Self.appVersion,
                appVersion: Self.appVersion,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.8.0+unstamped"
            ),
            TitleState(
                name: "unknown",
                versionOutput: nil,
                versionExit: "1",
                acknowledgedCli: nil,
                acknowledgedApp: nil,
                appVersion: Self.appVersion,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "unknown"
            ),
            TitleState(
                name: "not-found",
                versionOutput: nil,
                versionExit: nil,
                acknowledgedCli: nil,
                acknowledgedApp: nil,
                appVersion: Self.appVersion,
                usesNilClient: true,
                refreshes: false,
                expectedCliText: "not found"
            ),
            TitleState(
                name: "pending",
                versionOutput: "bob 0.8.0+130.g9b60a31",
                versionExit: nil,
                acknowledgedCli: nil,
                acknowledgedApp: nil,
                appVersion: Self.appVersion,
                usesNilClient: false,
                refreshes: false,
                expectedCliText: "…"
            ),
            TitleState(
                name: "future-long",
                versionOutput: "bob 0.10.12+1234.g9b60a31.dirty",
                versionExit: nil,
                acknowledgedCli: nil,
                acknowledgedApp: Self.dirtyAppVersion,
                appVersion: Self.dirtyAppVersion,
                usesNilClient: false,
                refreshes: true,
                expectedCliText: "0.10.12+1234.g9b60a31.dirty"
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
        if let acknowledgedApp = state.acknowledgedApp {
            defaults.set(
                acknowledgedApp,
                forKey: BobVersionStore.appAcknowledgedVersionDefaultsKey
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
            defaults: defaults,
            appVersion: state.appVersion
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
            for width in [760, 620] as [CGFloat] {
                let view = CapturePanelTitleView(store: store, showsAnchor: false)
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
}
