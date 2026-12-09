import AppKit
import Foundation
import XCTest

@testable import BobMacCapture
@testable import CaptureCore

@MainActor
final class BobVersionStoreTests: XCTestCase {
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
        let store = BobVersionStore(processClient: client, defaults: makeDefaults())

        store.refresh(reason: .launch)
        await waitUntil { store.presentation.versionText == "(0.8.0)" }
        XCTAssertEqual(store.settingsLabel, "bob 0.8.0")
        XCTAssertEqual(recordedVersionInvocations(recordURL).count, 1)

        store.panelVisibilityDidChange(true)
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(recordedVersionInvocations(recordURL).count, 1)
        XCTAssertEqual(store.presentation.accessibilityLabel, "Bob 0.8.0")
    }

    func testChangedIdentitySpawnsExactlyOneRead() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let identity = IdentityBox("bob-a")
        let client = try makeClient(recordURL: recordURL, identity: identity)
        let store = BobVersionStore(processClient: client, defaults: makeDefaults())
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.versionText == "(0.8.0)" }

        identity.set("bob-b")
        store.panelVisibilityDidChange(true)
        await waitUntil { self.recordedVersionInvocations(recordURL).count == 2 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(recordedVersionInvocations(recordURL).count, 2)
    }

    func testFailureClearsVersionAndRetriesOnNextShow() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = try makeClient(
            environment: ["FAKE_BOB_VERSION_EXIT": "1"],
            recordURL: recordURL,
            identity: IdentityBox("bob-a")
        )
        let store = BobVersionStore(processClient: client, defaults: makeDefaults())
        store.refresh(reason: .launch)
        // Init already publishes Unknown, so wait for the launch spawn rather
        // than the label or the assertion races the process.
        await waitUntil {
            self.recordedVersionInvocations(recordURL).count == 1
                && store.settingsLabel == "Unknown"
        }
        XCTAssertNil(store.presentation.versionText)
        XCTAssertEqual(store.presentation.accessibilityLabel, "Bob, version unknown")

        store.panelVisibilityDidChange(true)
        await waitUntil { self.recordedVersionInvocations(recordURL).count == 2 }
        XCTAssertNil(store.presentation.versionText)
        XCTAssertEqual(store.settingsLabel, "Unknown")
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
        let store = BobVersionStore(processClient: slow, defaults: makeDefaults())
        store.refresh(reason: .launch)
        store.processClient = fast
        store.reset()
        await waitUntil { store.presentation.versionText == "(0.9.0)" }
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(store.presentation.versionText, "(0.9.0)")
        XCTAssertEqual(store.settingsLabel, "bob 0.9.0")
    }

    func testRecheckForcesReread() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = try makeClient(
            recordURL: recordURL,
            identity: IdentityBox("bob-a")
        )
        let store = BobVersionStore(processClient: client, defaults: makeDefaults())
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
        let store = BobVersionStore(processClient: client, defaults: makeDefaults())
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.versionText == "(0.8.0)" }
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

    func testUnresolvedClient() {
        let store = BobVersionStore(processClient: nil, defaults: makeDefaults())
        XCTAssertEqual(store.settingsLabel, "Not resolved")
        XCTAssertEqual(store.presentation.accessibilityLabel, "Bob, not resolved")
        XCTAssertEqual(store.presentation.glyph, .unresolved)
    }

    func testHighlightPersistsUntilPresentedShowEnds() async throws {
        let defaults = makeDefaults()
        defaults.set("0.7.0", forKey: BobVersionStore.acknowledgedVersionDefaultsKey)
        let client = try makeClient(identity: IdentityBox("bob-a"))
        let store = BobVersionStore(processClient: client, defaults: defaults)
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.emphasis == .updated }
        XCTAssertEqual(store.presentation.accessibilityLabel, "Bob 0.8.0, updated")
        store.panelVisibilityDidChange(true)
        XCTAssertEqual(store.presentation.emphasis, .updated)
        store.panelVisibilityDidChange(false)
        XCTAssertEqual(store.presentation.emphasis, .quiet)
        XCTAssertEqual(
            defaults.string(forKey: BobVersionStore.acknowledgedVersionDefaultsKey),
            "0.8.0"
        )
    }

    func testPanelTitleAndSettingsLabelMatchStore() async throws {
        let client = try makeClient(identity: IdentityBox("bob-a"))
        let model = CapturePanelModel(processClient: client)
        let store = BobVersionStore(processClient: client, defaults: makeDefaults())
        model.bobVersionStore = store
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        store.refresh(reason: .launch)
        await waitUntil { store.presentation.versionText == "(0.8.0)" }
        XCTAssertEqual(panel.title, "Bob 0.8.0")
        XCTAssertEqual(store.settingsLabel, "bob 0.8.0")
    }
}
