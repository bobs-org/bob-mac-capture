import AppKit
import Foundation
import XCTest

@testable import BobMacCapture
@testable import CaptureCore

@MainActor
final class BobVersionStoreTests: XCTestCase {
    private static let appVersion = "0.1.0+926.gca8f86d"

    private final class IdentityBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: String
        private var reads = 0

        init(_ value: String) {
            self.value = value
        }

        func token() -> String {
            lock.lock()
            defer { lock.unlock() }
            reads += 1
            return value
        }

        func set(_ value: String) {
            lock.lock()
            self.value = value
            lock.unlock()
        }

        func readCount() -> Int {
            lock.lock()
            defer { lock.unlock() }
            return reads
        }
    }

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
        let name = "bob-version-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeClient(
        environment: [String: String] = [:],
        recordURL: URL? = nil,
        identity: IdentityBox? = nil
    ) throws -> BobProcessClient {
        var full = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_VERSION_OUTPUT": "bob 0.8.0",
        ]
        for (key, value) in environment {
            full[key] = value
        }
        if let recordURL {
            full["FAKE_BOB_RECORD_PATH"] = recordURL.path
        }
        let client = BobProcessClient(executablePath: try fakeBobPath(), environment: full)
        if let identity {
            client.identityTokenProvider = { identity.token() }
        }
        return client
    }

    private func makeStore(
        client: BobProcessClient,
        defaults: UserDefaults? = nil,
        appVersion: String? = appVersion
    ) -> BobVersionStore {
        BobVersionStore(
            processClient: client,
            defaults: defaults ?? makeDefaults(),
            appVersion: appVersion
        )
    }

    private func recordedVersionInvocations(_ url: URL) -> [String] {
        guard let text = try? String(contentsOf: url) else {
            return []
        }
        return text.split(separator: "\n").map(String.init).filter {
            $0 == "argv=--version"
        }
    }

    func testLaunchPrefetchesAndShowWithUnchangedIdentitySpawnsNothing() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let identity = IdentityBox("bob-a")
        let client = try makeClient(recordURL: recordURL, identity: identity)
        let store = makeStore(client: client)

        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }
        XCTAssertEqual(store.settingsLabel, "0.8.0")
        XCTAssertEqual(recordedVersionInvocations(recordURL).count, 1)

        store.panelVisibilityDidChange(true)
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(recordedVersionInvocations(recordURL).count, 1)
        XCTAssertEqual(
            store.presentation.accessibilityLabel,
            "Bob, CLI 0.8.0; App 0.1.0 plus 926 commits"
        )
    }

    func testFirstReadShowsPendingNeverSpinner() throws {
        let client = try makeClient(identity: IdentityBox("bob-a"))
        let store = makeStore(client: client)
        XCTAssertEqual(store.presentation.cli.state, .pending)
        XCTAssertEqual(store.presentation.cli.fullText, "…")
        XCTAssertEqual(store.settingsLabel, "Checking…")
        XCTAssertEqual(store.presentation.app.state, .known)
        XCTAssertEqual(store.presentation.app.fullText, Self.appVersion)
        XCTAssertEqual(store.presentation.glyph, .ready)
    }

    func testChangedIdentitySpawnsExactlyOneRead() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let identity = IdentityBox("bob-a")
        let client = try makeClient(recordURL: recordURL, identity: identity)
        let store = makeStore(client: client)
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }

        identity.set("bob-b")
        store.panelVisibilityDidChange(true)
        await waitUntil { self.recordedVersionInvocations(recordURL).count == 2 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(recordedVersionInvocations(recordURL).count, 2)
    }

    func testFailureShowsUnknownAndRetriesOnNextShow() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = try makeClient(
            environment: ["FAKE_BOB_VERSION_EXIT": "1"],
            recordURL: recordURL,
            identity: IdentityBox("bob-a")
        )
        let store = makeStore(client: client)
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.state == .unknown }
        XCTAssertEqual(recordedVersionInvocations(recordURL).count, 1)
        XCTAssertEqual(store.settingsLabel, "Unknown")
        XCTAssertEqual(store.presentation.cli.fullText, "unknown")
        XCTAssertTrue(store.presentation.cli.warnsWholeText)
        XCTAssertEqual(
            store.presentation.accessibilityLabel,
            "Bob, CLI version unknown; App 0.1.0 plus 926 commits"
        )

        store.panelVisibilityDidChange(true)
        await waitUntil { self.recordedVersionInvocations(recordURL).count == 2 }
        XCTAssertEqual(store.presentation.cli.fullText, "unknown")
        XCTAssertEqual(store.settingsLabel, "Unknown")
    }

    func testStampedDirtyCliKeepsWarningToken() async throws {
        let client = try makeClient(
            environment: ["FAKE_BOB_VERSION_OUTPUT": "bob 0.8.0+2.g9b60a31.dirty"],
            identity: IdentityBox("bob-a")
        )
        let store = makeStore(client: client)
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0+2.g9b60a31.dirty" }
        XCTAssertEqual(store.presentation.cli.mainText, "0.8.0+2.g9b60a31")
        XCTAssertEqual(store.presentation.cli.warningToken, ".dirty")
        XCTAssertFalse(store.presentation.cli.warnsWholeText)
    }

    func testRecheckHoldsLastGoodVersionUntilNewReadLands() async throws {
        let client = try makeClient(identity: IdentityBox("bob-a"))
        let store = makeStore(client: client)
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }
        store.reset()
        XCTAssertEqual(store.presentation.cli.fullText, "0.8.0")
        await waitUntil { store.presentation.cli.state == .known }
    }

    func testClientReplacementDropsLateResult() async throws {
        let slow = try makeClient(
            environment: [
                "FAKE_BOB_DELAY_SECONDS": "0.4",
                "FAKE_BOB_VERSION_OUTPUT": "bob 0.7.0",
            ],
            identity: IdentityBox("slow")
        )
        let fast = try makeClient(
            environment: ["FAKE_BOB_VERSION_OUTPUT": "bob 0.9.0"],
            identity: IdentityBox("fast")
        )
        let store = BobVersionStore(
            processClient: slow,
            defaults: makeDefaults(),
            appVersion: Self.appVersion
        )
        store.refresh(reason: .launch)
        store.processClient = fast
        store.reset()
        await waitUntil { store.presentation.cli.fullText == "0.9.0" }
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(store.presentation.cli.fullText, "0.9.0")
        XCTAssertEqual(store.settingsLabel, "0.9.0")
    }

    func testRecheckForcesReread() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = try makeClient(
            recordURL: recordURL,
            identity: IdentityBox("bob-a")
        )
        let store = makeStore(client: client)
        store.refresh(reason: .launch)
        await waitUntil { self.recordedVersionInvocations(recordURL).count == 1 }
        store.reset()
        await waitUntil { self.recordedVersionInvocations(recordURL).count == 2 }
    }

    func testShowPerformsNoSynchronousIdentityStat() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let identity = IdentityBox("bob-a")
        let client = try makeClient(recordURL: recordURL, identity: identity)
        let store = makeStore(client: client)
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }
        XCTAssertEqual(recordedVersionInvocations(recordURL).count, 1)

        // The version lane itself must not stat on the calling thread. A live
        // `controller.show()` also hits CapturePanelModel's parse-identity
        // cache, so this counts the store's visibility path in isolation.
        let readsBefore = identity.readCount()
        store.panelVisibilityDidChange(true)
        XCTAssertEqual(identity.readCount(), readsBefore)

        let model = CapturePanelModel(processClient: client)
        model.bobVersionStore = store
        let controller = CapturePanelController(model: model)
        _ = controller.makePanelIfNeeded()
        controller.show()
        XCTAssertEqual(recordedVersionInvocations(recordURL).count, 1)
    }

    func testUnresolvedClientShowsAppHalf() {
        let store = BobVersionStore(
            processClient: nil,
            defaults: makeDefaults(),
            appVersion: Self.appVersion
        )
        XCTAssertEqual(store.settingsLabel, "Not resolved")
        XCTAssertEqual(store.presentation.cli.state, .notFound)
        XCTAssertEqual(store.presentation.cli.fullText, "not found")
        XCTAssertEqual(store.presentation.glyph, .unresolved)
        XCTAssertEqual(
            store.presentation.accessibilityLabel,
            "Bob, CLI not found; App 0.1.0 plus 926 commits"
        )
        XCTAssertEqual(store.presentation.app.state, .known)
        XCTAssertEqual(
            store.presentation.windowTitle,
            "Bob · CLI not found · APP \(Self.appVersion)"
        )
    }

    func testBobFoundAgainIsPendingUntilItsFirstRead() async throws {
        let store = makeStore(client: try makeClient(identity: IdentityBox("bob-a")))
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }

        store.processClient = nil
        XCTAssertEqual(store.presentation.cli.state, .notFound)
        XCTAssertEqual(store.presentation.glyph, .unresolved)

        // Neither "not found" nor "unknown" is true while the first read of
        // the new executable is still running.
        store.processClient = try makeClient(
            environment: ["FAKE_BOB_VERSION_OUTPUT": "bob 0.9.0"],
            identity: IdentityBox("bob-b")
        )
        XCTAssertEqual(store.presentation.cli.state, .pending)
        XCTAssertEqual(store.presentation.glyph, .ready)
        store.reset()
        XCTAssertEqual(store.presentation.cli.state, .pending)
        await waitUntil { store.presentation.cli.fullText == "0.9.0" }
    }

    func testBobReplacementHoldsLastVersionUntilItsRead() async throws {
        let store = makeStore(client: try makeClient(identity: IdentityBox("bob-a")))
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }

        store.processClient = try makeClient(
            environment: ["FAKE_BOB_VERSION_OUTPUT": "bob 0.9.0"],
            identity: IdentityBox("bob-b")
        )
        store.reset()
        XCTAssertEqual(store.presentation.cli.fullText, "0.8.0")
        await waitUntil { store.presentation.cli.fullText == "0.9.0" }
    }

    func testMissingAppIdentityShowsUnknownApp() async throws {
        let client = try makeClient(identity: IdentityBox("bob-a"))
        let store = makeStore(client: client, appVersion: nil)
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }
        XCTAssertEqual(store.presentation.app.state, .unknown)
        XCTAssertEqual(store.presentation.app.fullText, "unknown")
        XCTAssertEqual(store.presentation.glyph, .ready)
        XCTAssertEqual(
            store.presentation.windowTitle,
            "Bob · CLI 0.8.0 · APP unknown"
        )
    }

    func testCliHighlightPersistsUntilPresentedShowEnds() async throws {
        let defaults = makeDefaults()
        defaults.set("0.7.0", forKey: BobVersionStore.acknowledgedVersionDefaultsKey)
        defaults.set(
            Self.appVersion,
            forKey: BobVersionStore.appAcknowledgedVersionDefaultsKey
        )
        let client = try makeClient(identity: IdentityBox("bob-a"))
        let store = makeStore(client: client, defaults: defaults)
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.updated }
        XCTAssertFalse(store.presentation.app.updated)
        XCTAssertEqual(
            store.presentation.accessibilityLabel,
            "Bob, CLI 0.8.0, updated; App 0.1.0 plus 926 commits"
        )
        store.panelVisibilityDidChange(true)
        XCTAssertTrue(store.presentation.cli.updated)
        store.panelVisibilityDidChange(false)
        XCTAssertFalse(store.presentation.cli.updated)
        XCTAssertEqual(
            defaults.string(forKey: BobVersionStore.acknowledgedVersionDefaultsKey),
            "0.8.0"
        )
    }

    func testAppHighlightIsIndependentOfCli() async throws {
        let defaults = makeDefaults()
        defaults.set("0.8.0", forKey: BobVersionStore.acknowledgedVersionDefaultsKey)
        defaults.set(
            "0.1.0+925.gca8f86d",
            forKey: BobVersionStore.appAcknowledgedVersionDefaultsKey
        )
        let client = try makeClient(identity: IdentityBox("bob-a"))
        let store = makeStore(client: client, defaults: defaults)
        store.refresh(reason: .launch)
        // The app flag is set at init; wait for the CLI read too, or the
        // label assertion races the still-pending first read.
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }
        await waitUntil { store.presentation.app.updated }
        XCTAssertFalse(store.presentation.cli.updated)
        XCTAssertEqual(
            store.presentation.accessibilityLabel,
            "Bob, CLI 0.8.0; App 0.1.0 plus 926 commits, updated"
        )
        store.panelVisibilityDidChange(true)
        store.panelVisibilityDidChange(false)
        XCTAssertFalse(store.presentation.app.updated)
        XCTAssertEqual(
            defaults.string(forKey: BobVersionStore.appAcknowledgedVersionDefaultsKey),
            Self.appVersion
        )
    }

    func testFirstLaunchAdoptsBothHalvesSilently() async throws {
        let client = try makeClient(identity: IdentityBox("bob-a"))
        let store = makeStore(client: client)
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }
        // Neither half tints on a truly first launch: a missing stored value
        // is adopted silently. (Upgraders tint once, covered above, because
        // the stamped CLI string differs from the bare version they stored.)
        XCTAssertFalse(store.presentation.cli.updated)
        XCTAssertFalse(store.presentation.app.updated)
    }

    func testPanelTitleAndSettingsLabelMatchStore() async throws {
        let client = try makeClient(identity: IdentityBox("bob-a"))
        let model = CapturePanelModel(processClient: client)
        let store = makeStore(client: client)
        model.bobVersionStore = store
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.cli.fullText == "0.8.0" }
        XCTAssertEqual(panel.title, "Bob · CLI 0.8.0 · APP \(Self.appVersion)")
        XCTAssertEqual(store.settingsLabel, "0.8.0")
        XCTAssertEqual(
            CaptureSettingsVersions.rowText(for: store.presentation.cli),
            store.settingsLabel
        )
        XCTAssertEqual(
            CaptureSettingsVersions.copyText(
                cli: store.presentation.cli,
                app: store.presentation.app,
                resolvedPath: "/Users/bryan/.cargo/bin/bob",
                homeDirectory: "/Users/bryan"
            ),
            """
            bob-cli 0.8.0
            bob-mac-capture \(Self.appVersion)
            bob: ~/.cargo/bin/bob
            """
        )
    }
}
