import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Rendered-image review for Settings › Bob: both version rows and Copy
/// Versions in light and dark. Download the CI `render-fixtures` artifact
/// and look at these before landing. Uses `writeHosted` because Form
/// fields are AppKit-backed.
@available(macOS 26.0, *)
@MainActor
final class SettingsBobSectionDesignTests: XCTestCase {
    private static let appVersion = "0.1.0+926.gca8f86c"

    private func fakeBobPath() throws -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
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

    private func makeDefaults() -> UserDefaults {
        let name = "settings-bob-design-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeSettings(resolvedPath: String) -> AppSettings {
        let settings = AppSettings(defaults: makeDefaults())
        settings.resolvedBobPath = resolvedPath
        return settings
    }

    private func makeStore(
        versionOutput: String = "bob 0.8.0+130.g9b60a31",
        refresh: Bool
    ) async throws -> BobVersionStore {
        let client = try BobProcessClient(
            executablePath: fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_VERSION_OUTPUT": versionOutput,
            ]
        )
        let store = BobVersionStore(
            processClient: client,
            defaults: makeDefaults(),
            appVersion: Self.appVersion
        )
        if refresh {
            store.refresh(reason: .launch)
            await waitUntil { store.presentation.cli.fullText == "0.8.0+130.g9b60a31" }
        }
        return store
    }

    private func sectionView(
        store: BobVersionStore,
        resolvedPath: String = "/Users/bryan/.cargo/bin/bob",
        copied: Bool = false
    ) -> some View {
        Form {
            SettingsBobSection(
                settings: makeSettings(resolvedPath: resolvedPath),
                bobVersionStore: store,
                homeDirectory: "/Users/bryan",
                copiedOverride: copied
            )
        }
        .formStyle(.columns)
        .frame(width: 620, alignment: .topLeading)
    }

    func testRenderSettingsBobSection() async throws {
        let known = try await makeStore(refresh: true)
        let pending = try await makeStore(refresh: false)
        let cases: [(String, BobVersionStore, Bool)] = [
            ("known", known, false),
            ("pending", pending, false),
            ("copied", known, true),
        ]
        for (name, store, copied) in cases {
            let view = sectionView(store: store, copied: copied)
            try RenderFixtureWriter.writeHosted(
                view,
                name: "settings-bob-\(name)",
                size: CGSize(width: 620, height: 280),
                appearance: .aqua
            )
            try RenderFixtureWriter.writeHosted(
                view,
                name: "settings-bob-\(name)",
                size: CGSize(width: 620, height: 280),
                appearance: .darkAqua
            )
        }
    }
}
