import XCTest

@testable import CaptureCore

final class BobVersionClientTests: XCTestCase {
    func testBobVersionRecordsArgvAndParsesSuccess() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_VERSION_OUTPUT": "bob 0.8.0",
            ])

        let version = try await client.bobVersion()
        XCTAssertEqual(version, "0.8.0")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=--version"))
    }

    func testBobVersionNonzeroExitReturnsNil() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_VERSION_EXIT": "1",
            ])
        let version = try await client.bobVersion()
        XCTAssertNil(version)
    }

    func testBobVersionGarbageOutputReturnsNil() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_VERSION_OUTPUT": "not a version",
            ])
        let version = try await client.bobVersion()
        XCTAssertNil(version)
    }

    func testBobVersionLaneDoesNotCancelDefaultLane() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_DELAY_SECONDS": "0.4",
                "FAKE_BOB_AGENDA_FIXTURE": "agenda-current.json",
                "FAKE_BOB_VERSION_OUTPUT": "bob 0.8.0",
            ])

        async let agenda = client.run(
            arguments: ["capture-pomodoros", "--format", "json", "--tasks"],
            lane: "default"
        )
        try await Task.sleep(nanoseconds: 50_000_000)
        async let version = client.bobVersion()
        let (agendaResult, parsed) = try await (agenda, version)
        XCTAssertEqual(agendaResult.exitStatus, 0)
        XCTAssertFalse(agendaResult.stdout.isEmpty)
        XCTAssertEqual(parsed, "0.8.0")
    }

    func testBobVersionLaneAndTimeoutMatchContract() {
        XCTAssertEqual(BobProcessClient.bobVersionLane, "bob-version")
        XCTAssertEqual(BobProcessClient.bobVersionTimeout, 5)
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let fakeBob = packageRoot.appendingPathComponent("Fixtures/fake-bob")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: fakeBob.path))
        return fakeBob.path
    }
}
