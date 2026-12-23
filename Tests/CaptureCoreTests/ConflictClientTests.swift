import XCTest

@testable import CaptureCore

final class ConflictClientTests: XCTestCase {
    private func client(_ environment: [String: String] = [:]) -> BobProcessClient {
        let fakeBob = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
        let base = ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        return BobProcessClient(
            executablePath: fakeBob.path,
            environment: base.merging(environment) { _, new in new })
    }

    private func failure(_ environment: [String: String]) async -> BobClientError? {
        do {
            _ = try await client(environment).conflicts()
            return nil
        } catch {
            return error as? BobClientError
        }
    }

    func testAsksForTheListAndDecodesIt() async throws {
        let record = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        let report = try await client([
            "FAKE_BOB_RECORD_PATH": record.path, "FAKE_BOB_CONFLICTS_FIXTURE": "task.json",
        ]).conflicts()
        XCTAssertEqual(report.items.map(\.title), ["Oil the hinges"])
        XCTAssertTrue(
            try String(contentsOf: record, encoding: .utf8).contains("argv=conflicts -f json"))
    }

    func testAnOlderBobIsUnsupportedNotBroken() async {
        let error = await failure(["FAKE_BOB_CONFLICTS_UNSUPPORTED": "1"])
        XCTAssertEqual(error, .unsupportedCommand("conflicts"))
    }

    func testBobsOwnErrorKeepsItsCodeAndMessage() async {
        let error = await failure(["FAKE_BOB_CONFLICTS_FIXTURE": "error.json"])
        guard case .conflictsFailed("journal_unreadable", let message) = error else {
            return XCTFail("Expected Bob's error, got \(String(describing: error))")
        }
        XCTAssertTrue(message.hasPrefix("cannot read the conflict journal"))
    }

    func testOtherFailuresStayDistinct() async throws {
        guard
            case .processFailed(_, 1, let stderr) = await failure([
                "FAKE_BOB_CONFLICTS_FAIL": "1"
            ])
        else {
            return XCTFail("Expected processFailed")
        }
        XCTAssertTrue(stderr.contains("fake conflicts failed"))

        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try #"{"ok": true, "schema_version": 2}"#.write(to: file, atomically: true, encoding: .utf8)
        guard
            case .schemaMismatch(_, 1, 2) = await failure([
                "FAKE_BOB_CONFLICTS_FIXTURE": file.path
            ])
        else {
            return XCTFail("Expected schemaMismatch")
        }
        try "not json".write(to: file, atomically: true, encoding: .utf8)
        guard case .malformedJSON = await failure(["FAKE_BOB_CONFLICTS_FIXTURE": file.path]) else {
            return XCTFail("Expected malformedJSON")
        }
    }

    func testTheReviewLinkCarriesNoAction() {
        XCTAssertEqual(ObsidianOpenURL.conflicts?.absoluteString, "obsidian://bob-conflicts")
    }
}
