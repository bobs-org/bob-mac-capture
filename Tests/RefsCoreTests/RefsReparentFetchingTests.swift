import Foundation
import XCTest

@testable import CaptureCore
@testable import RefsCore

/// Change Parent transport against fake-bob: exact argv, lanes and
/// timeouts, refusals with nonzero exits, older Bob, and the catalog
/// capability probe scoped to the executable identity.
final class RefsReparentFetchingTests: XCTestCase {
    private var recordURL: URL!

    override func setUp() {
        super.setUp()
        recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("reparent-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: recordURL)
        try? FileManager.default.removeItem(at: recordURL.appendingPathExtension("lock"))
        super.tearDown()
    }

    private func recordedArgv() throws -> [String] {
        try String(contentsOf: recordURL)
            .split(separator: "\n")
            .filter { $0.hasPrefix("argv=") }
            .map { String($0.dropFirst("argv=".count)) }
    }

    func testPreviewAndApplyUseExactArgv() async throws {
        let fetcher = BobRefsFetcher(
            client: try client(environment: ["FAKE_BOB_RECORD_PATH": recordURL.path]))

        let preview = try await fetcher.reparent(
            notePath: "-ref/with spaces.md", route: "bob", dryRun: true)
        let applied = try await fetcher.reparent(
            notePath: "-ref/with spaces.md", route: "bob", dryRun: false)

        XCTAssertEqual(preview.mode, "dry_run")
        XCTAssertEqual(applied.mode, "offline")
        XCTAssertEqual(
            try recordedArgv(),
            [
                "ref reparent -o -f json -d -- -ref/with spaces.md bob",
                "ref reparent -o -f json -- -ref/with spaces.md bob",
            ])
    }

    func testLanesAndTimeouts() {
        XCTAssertEqual(BobRefsFetcher.reparentPreviewLane, "refs-reparent-preview")
        XCTAssertEqual(BobRefsFetcher.reparentLane, "refs-reparent")
        XCTAssertNotEqual(BobRefsFetcher.reparentCapabilityLane, BobRefsFetcher.reparentLane)
        XCTAssertEqual(BobRefsFetcher.reparentTimeout, 120)
        XCTAssertEqual(BobProcessClient.defaultTimeout, 20)
    }

    func testOverlappingAppliesNeverCancelEachOther() async throws {
        let termURL = recordURL.appendingPathExtension("term")
        defer { try? FileManager.default.removeItem(at: termURL) }
        let fetcher = BobRefsFetcher(
            client: try client(environment: [
                "FAKE_BOB_DELAY_SECONDS": "0.3",
                "FAKE_BOB_TERM_PATH": termURL.path,
            ]))
        async let first = fetcher.reparent(notePath: "ref/a.md", route: "bob", dryRun: false)
        async let second = fetcher.reparent(notePath: "ref/a.md", route: "bob", dryRun: false)
        async let preview = fetcher.reparent(notePath: "ref/a.md", route: "sase", dryRun: true)
        let responses = try await [first, second, preview]
        XCTAssertEqual(responses.map(\.ok), [true, true, true])
        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path))
    }

    func testPreviewsWaitForTheInFlightPreviewLane() async throws {
        let termURL = recordURL.appendingPathExtension("term")
        defer { try? FileManager.default.removeItem(at: termURL) }
        let fetcher = BobRefsFetcher(
            client: try client(environment: [
                "FAKE_BOB_DELAY_SECONDS": "0.35",
                "FAKE_BOB_TERM_PATH": termURL.path,
            ]))
        let first = Task {
            try await fetcher.reparent(notePath: "ref/a.md", route: "bob", dryRun: true)
        }
        try await Task.sleep(nanoseconds: 80_000_000)
        let second = try await fetcher.reparent(notePath: "ref/a.md", route: "sase", dryRun: true)
        let firstPreview = try await first.value
        XCTAssertEqual(firstPreview.mode, "dry_run")
        XCTAssertEqual(second.mode, "dry_run")
        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path))
    }

    func testRefusalDecodesDespiteExitOne() async throws {
        let fetcher = BobRefsFetcher(
            client: try client(environment: [
                "FAKE_BOB_REF_REPARENT_FIXTURE": "refs-reparent-refusal.json",
                "FAKE_BOB_REF_REPARENT_EXIT": "1",
            ]))
        let response = try await fetcher.reparent(
            notePath: "ref/papers/v1_open.md", route: "bob", dryRun: true)
        XCTAssertEqual(response.ok, false)
        XCTAssertEqual(response.error?.code, "open_v1_tracker")
    }

    func testPartialApplyDecodesDespiteExitOne() async throws {
        let fetcher = BobRefsFetcher(
            client: try client(environment: [
                "FAKE_BOB_REF_REPARENT_FIXTURE": "refs-reparent-partial.json",
                "FAKE_BOB_REF_REPARENT_EXIT": "1",
            ]))
        let response = try await fetcher.reparent(
            notePath: "ref/papers/live_sase.md", route: "bob", dryRun: false)
        XCTAssertEqual(response.applied, true)
        XCTAssertEqual(response.committed, true)
        XCTAssertEqual(response.error?.code, "partial_apply")
    }

    func testOlderBobAndSchemaMismatchSurfaceAsProblems() async throws {
        let old = BobRefsFetcher(
            client: try client(environment: ["FAKE_BOB_REF_REPARENT_EXIT": "2"]))
        do {
            _ = try await old.reparent(notePath: "ref/a.md", route: "bob", dryRun: true)
            XCTFail("expected an older-bob failure")
        } catch {
            XCTAssertEqual(
                RefsReparentProblemMapping.transportProblem(for: error).code, "bob_too_old")
        }

        let url = recordURL.appendingPathExtension("json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(#"{"schema_version":2,"ok":true,"command":"ref reparent"}"#.utf8).write(to: url)
        let newer = BobRefsFetcher(
            client: try client(environment: ["FAKE_BOB_REF_REPARENT_FIXTURE": url.path]))
        do {
            _ = try await newer.reparent(notePath: "ref/a.md", route: "bob", dryRun: true)
            XCTFail("expected a schema mismatch")
        } catch let error as BobClientError {
            guard case .schemaMismatch(_, let expected, let actual) = error else {
                return XCTFail("\(error)")
            }
            XCTAssertEqual(expected, 1)
            XCTAssertEqual(actual, 2)
        }
    }

    func testMoveBackRunsBobsNormalizedArgvOnTheMutationLane() async throws {
        let fetcher = BobRefsFetcher(
            client: try client(environment: [
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_REF_REPARENT_FIXTURE": "refs-reparent-moved-back.json",
            ]))
        let applied = try RefsReparentModelsTests.response("refs-reparent-applied.json")
        let command = try XCTUnwrap(
            RefsReparentMoveBackCommand(response: applied, notePath: "ref/papers/live_sase.md"))

        let response = try await fetcher.moveBack(command)

        XCTAssertEqual(response.reference?.to?.route, "sase")
        XCTAssertEqual(
            try recordedArgv(),
            ["ref reparent -o -f json ref/papers/live_sase.md sase -b /vault -r /vault/ref"])
    }

    // MARK: - Capability

    func testCapabilityProbesTheCatalogOnceAndRemembersSupport() async throws {
        let fetcher = BobRefsFetcher(
            client: try client(environment: ["FAKE_BOB_RECORD_PATH": recordURL.path]))
        let first = await fetcher.reparentCapability(recheck: false)
        let second = await fetcher.reparentCapability(recheck: false)
        XCTAssertEqual(first, .supported)
        XCTAssertEqual(second, .supported)
        XCTAssertEqual(try recordedArgv(), ["__catalog --protocol 1"])

        let rechecked = await fetcher.reparentCapability(recheck: true)
        XCTAssertEqual(rechecked, .supported)
        XCTAssertEqual(try recordedArgv().count, 2)
    }

    func testOlderBobsHideTheAction() async throws {
        let environments: [[String: String]] = [
            ["FAKE_BOB_CATALOG_UNSUPPORTED": "1"],
            ["FAKE_BOB_CATALOG_FIXTURE": "refs-catalog-no-reparent.json"],
        ]
        for environment in environments {
            let fetcher = BobRefsFetcher(client: try client(environment: environment))
            let capability = await fetcher.reparentCapability(recheck: false)
            XCTAssertEqual(capability, .unsupported, "\(environment)")
        }
    }

    func testTransientFailureRetriesOnTheNextRefresh() async throws {
        let process = try client(environment: [
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_CATALOG_FIXTURE": "/dev/null",
            "FAKE_BOB_CATALOG_EXIT": "1",
        ])
        let fetcher = BobRefsFetcher(client: process)
        let first = await fetcher.reparentCapability(recheck: false)
        let second = await fetcher.reparentCapability(recheck: false)
        XCTAssertEqual(first, .unknown)
        XCTAssertEqual(second, .unknown)
        XCTAssertEqual(try recordedArgv().count, 2)
    }

    func testExecutableReplacementReprobes() async throws {
        let process = try client(environment: [
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_CATALOG_FIXTURE": "refs-catalog-no-reparent.json",
        ])
        let identity = ReparentBox("bob-old")
        process.identityTokenProvider = { identity.value }
        let fetcher = BobRefsFetcher(client: process)

        let old = await fetcher.reparentCapability(recheck: false)
        XCTAssertEqual(old, .unsupported)
        identity.value = "bob-new"
        _ = await fetcher.reparentCapability(recheck: false)
        XCTAssertEqual(try recordedArgv().count, 2)
        identity.value = "bob-old"
        let remembered = await fetcher.reparentCapability(recheck: false)
        XCTAssertEqual(remembered, .unsupported)
        XCTAssertEqual(try recordedArgv().count, 2)
    }

    func testOlderFakeFetchersDefaultToHidden() async throws {
        struct LegacyFetcher: RefsFetching {
            func list(gitDates: Bool) async throws -> RefsListResponse {
                throw RefsFetchingError.unsupported
            }
            func plan() async throws -> RefsPlanResponse { throw RefsFetchingError.unsupported }
            func show(path: String) async throws -> RefsShowResponse {
                throw RefsFetchingError.unsupported
            }
            func scan() async throws -> RefsScanResponse { throw RefsFetchingError.unsupported }
            func rename(notePath: String, name: String) async throws -> RefsRenameResponse {
                throw RefsFetchingError.unsupported
            }
        }
        let legacy = LegacyFetcher()
        let capability = await legacy.reparentCapability(recheck: false)
        XCTAssertEqual(capability, .unsupported)
        do {
            _ = try await legacy.reparent(notePath: "ref/a.md", route: "bob", dryRun: true)
            XCTFail("expected unsupported")
        } catch RefsFetchingError.unsupported {
        }
    }

    private func client(environment: [String: String]) throws -> BobProcessClient {
        BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
                .merging(environment) { _, override in override }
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
}
