import XCTest

@testable import CaptureCore

final class CaptureSettingsVersionsTests: XCTestCase {
    private typealias Title = CapturePanelTitlePresentation
    private let app = Title.appHalf(
        state: .known,
        version: "0.1.0+926.gca8f86c",
        updated: false
    )
    private let home = "/Users/bryan"

    private func cli(
        _ state: Title.HalfState,
        version: String? = nil
    ) -> Title.Half {
        Title.cliHalf(state: state, version: version, updated: false)
    }

    func testRowTextCoversEveryCliState() {
        XCTAssertEqual(
            CaptureSettingsVersions.rowText(for: cli(.pending)),
            "Checking…"
        )
        XCTAssertEqual(
            CaptureSettingsVersions.rowText(for: cli(.unknown)),
            "Unknown"
        )
        XCTAssertEqual(
            CaptureSettingsVersions.rowText(for: cli(.notFound)),
            "Not resolved"
        )
        XCTAssertEqual(
            CaptureSettingsVersions.rowText(
                for: cli(.known, version: "0.8.0+130.g9b60a31")
            ),
            "0.8.0+130.g9b60a31"
        )
        XCTAssertEqual(
            CaptureSettingsVersions.rowText(for: cli(.known, version: "0.8.0")),
            "0.8.0"
        )
        XCTAssertEqual(
            CaptureSettingsVersions.rowText(
                for: cli(.known, version: "0.8.0+130.g9b60a31.dirty")
            ),
            "0.8.0+130.g9b60a31.dirty"
        )
        XCTAssertEqual(
            CaptureSettingsVersions.rowText(
                for: cli(.known, version: "0.8.0+unstamped")
            ),
            "0.8.0+unstamped"
        )
    }

    func testRowTextForUnknownApp() {
        let half = Title.appHalf(state: .unknown, version: nil, updated: false)
        XCTAssertEqual(CaptureSettingsVersions.rowText(for: half), "Unknown")
        XCTAssertEqual(CaptureSettingsVersions.copyToken(for: half), "unknown")
    }

    func testCopyKnownVersionsIncludesAbbreviatedPath() {
        let text = CaptureSettingsVersions.copyText(
            cli: cli(.known, version: "0.8.0+130.g9b60a31"),
            app: app,
            resolvedPath: "/Users/bryan/.cargo/bin/bob",
            homeDirectory: home
        )
        XCTAssertEqual(
            text,
            """
            bob-cli 0.8.0+130.g9b60a31
            bob-mac-capture 0.1.0+926.gca8f86c
            bob: ~/.cargo/bin/bob
            """
        )
    }

    func testCopyOmitsPathWhenNotResolved() {
        let text = CaptureSettingsVersions.copyText(
            cli: cli(.notFound),
            app: app,
            resolvedPath: "/Users/bryan/.cargo/bin/bob",
            homeDirectory: home
        )
        XCTAssertEqual(
            text,
            """
            bob-cli not resolved
            bob-mac-capture 0.1.0+926.gca8f86c
            """
        )
    }

    func testCopyUnknownOmitsNothingButThePathWhenMissing() {
        let text = CaptureSettingsVersions.copyText(
            cli: cli(.unknown),
            app: app,
            resolvedPath: nil,
            homeDirectory: home
        )
        XCTAssertEqual(
            text,
            """
            bob-cli unknown
            bob-mac-capture 0.1.0+926.gca8f86c
            """
        )
    }

    func testCopyUnknownKeepsResolvedPath() {
        let text = CaptureSettingsVersions.copyText(
            cli: cli(.unknown),
            app: app,
            resolvedPath: "/Users/bryan/.cargo/bin/bob",
            homeDirectory: home
        )
        XCTAssertEqual(
            text,
            """
            bob-cli unknown
            bob-mac-capture 0.1.0+926.gca8f86c
            bob: ~/.cargo/bin/bob
            """
        )
    }

    func testCopyPendingUsesCheckingAndKeepsPath() {
        let text = CaptureSettingsVersions.copyText(
            cli: cli(.pending),
            app: app,
            resolvedPath: "/opt/bob",
            homeDirectory: home
        )
        XCTAssertEqual(
            text,
            """
            bob-cli checking
            bob-mac-capture 0.1.0+926.gca8f86c
            bob: /opt/bob
            """
        )
    }

    func testCopyEmptyPathOmitsBobLine() {
        let text = CaptureSettingsVersions.copyText(
            cli: cli(.known, version: "0.8.0"),
            app: app,
            resolvedPath: "",
            homeDirectory: home
        )
        XCTAssertEqual(
            text,
            """
            bob-cli 0.8.0
            bob-mac-capture 0.1.0+926.gca8f86c
            """
        )
    }

    func testCopyNeverIncludesVaultOrEnvironment() {
        let text = CaptureSettingsVersions.copyText(
            cli: cli(.known, version: "0.8.0"),
            app: app,
            resolvedPath: "/Users/bryan/.cargo/bin/bob",
            homeDirectory: home
        )
        XCTAssertFalse(text.contains("BOB_DIR"))
        XCTAssertFalse(text.contains("vault"))
        XCTAssertFalse(text.contains("/Users/bryan/bob"))
        XCTAssertFalse(text.contains("PATH="))
    }

    func testAbbreviatedPathEdges() {
        XCTAssertEqual(
            CaptureSettingsVersions.abbreviatedPath(
                "/Users/bryan",
                homeDirectory: home
            ),
            "~"
        )
        XCTAssertEqual(
            CaptureSettingsVersions.abbreviatedPath(
                "/Users/bryan/.cargo/bin/bob",
                homeDirectory: "/Users/bryan/"
            ),
            "~/.cargo/bin/bob"
        )
        XCTAssertEqual(
            CaptureSettingsVersions.abbreviatedPath(
                "/opt/bob",
                homeDirectory: home
            ),
            "/opt/bob"
        )
        XCTAssertEqual(
            CaptureSettingsVersions.abbreviatedPath(
                "/Users/bryan/.cargo/bin/bob",
                homeDirectory: ""
            ),
            "/Users/bryan/.cargo/bin/bob"
        )
    }

    func testCopyTaggedReleaseAndUnstampedApp() {
        let unstamped = Title.appHalf(
            state: .known,
            version: "0.1.0+unstamped",
            updated: false
        )
        let text = CaptureSettingsVersions.copyText(
            cli: cli(.known, version: "0.8.0"),
            app: unstamped,
            resolvedPath: "/Users/bryan/.cargo/bin/bob",
            homeDirectory: home
        )
        XCTAssertEqual(
            text,
            """
            bob-cli 0.8.0
            bob-mac-capture 0.1.0+unstamped
            bob: ~/.cargo/bin/bob
            """
        )
    }
}
