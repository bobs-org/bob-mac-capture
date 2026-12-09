import XCTest

@testable import CaptureCore

final class KeepStatusClientTests: XCTestCase {
    func testKeepStatusRecordsArgvAndDecodesSnapshot() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_GKEEP_STATUS_FIXTURE": "keep-status-fresh.json",
            ])

        let fetch = try await client.keepStatus()

        guard case .changed(let snapshot, let bytes) = fetch else {
            XCTFail("Expected changed fetch")
            return
        }
        XCTAssertFalse(bytes.isEmpty)
        XCTAssertTrue(snapshot.configured)
        XCTAssertEqual(snapshot.indicator?.tone, .fresh)
        XCTAssertEqual(snapshot.indicator?.count, 3)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=gkeep status -f json"))
        XCTAssertFalse(record.contains("-r"))
    }

    func testKeepStatusRefreshAddsRFlag() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_GKEEP_STATUS_FIXTURE": "keep-status-fresh.json",
            ])

        _ = try await client.keepStatus(refresh: true)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=gkeep status -f json -r"))
    }

    func testKeepStatusIdenticalBytesReturnsUnchanged() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_GKEEP_STATUS_FIXTURE": "keep-status-fresh.json",
            ])

        let first = try await client.keepStatus()
        guard case .changed(let snapshot, let bytes) = first else {
            XCTFail("Expected changed fetch")
            return
        }
        XCTAssertEqual(snapshot.indicator?.count, 3)

        let second = try await client.keepStatus(previous: bytes)
        XCTAssertEqual(second, .unchanged)

        let third = try await client.keepStatus(previous: Data("stale".utf8))
        guard case .changed(let again, _) = third else {
            XCTFail("Expected changed fetch for stale bytes")
            return
        }
        XCTAssertEqual(again, snapshot)
    }

    func testKeepStatusUsesItsOwnLane() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_AGENDA_FIXTURE": "agenda-current.json",
                "FAKE_BOB_GKEEP_STATUS_FIXTURE": "keep-status-fresh.json",
            ])

        _ = try await client.captureAgenda()
        _ = try await client.keepStatus()
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=gkeep status -f json"))
        XCTAssertTrue(record.contains("argv=capture-pomodoros --format json --tasks"))
    }

    func testKeepStatusLaneIsNonCancelling() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_DELAY_SECONDS": "1",
                "FAKE_BOB_GKEEP_STATUS_FIXTURE": "keep-status-fresh.json",
            ])

        // The Keep lane never cancels a previous request: two overlapping
        // reads both land instead of the first being terminated.
        async let first = client.keepStatus()
        async let second = client.keepStatus()
        let (a, b) = try await (first, second)
        guard case .changed(let snapA, _) = a,
            case .changed(let snapB, _) = b
        else {
            XCTFail("Expected both concurrent reads to land")
            return
        }
        XCTAssertEqual(snapA, snapB)
    }

    func testKeepStatusLaneAndTimeoutMatchContract() {
        XCTAssertEqual(BobProcessClient.keepStatusLane, "gkeep-status")
        XCTAssertEqual(BobProcessClient.keepStatusTimeout, 60)
    }

    func testKeepStatusUnsupportedMapsOldBob() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_GKEEP_STATUS_UNSUPPORTED": "1",
            ])

        do {
            _ = try await client.keepStatus()
            XCTFail("Expected unsupportedCommand")
        } catch BobClientError.unsupportedCommand(let command) {
            XCTAssertEqual(command, "gkeep status")
        } catch {
            XCTFail("Expected unsupportedCommand, got \(error)")
        }
    }

    func testKeepStatusFailureThrowsProcessFailed() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_GKEEP_STATUS_FAIL": "1",
            ])

        do {
            _ = try await client.keepStatus()
            XCTFail("Expected processFailed")
        } catch BobClientError.processFailed(_, let exitStatus, _) {
            XCTAssertEqual(exitStatus, 1)
        } catch {
            XCTFail("Expected processFailed, got \(error)")
        }
    }

    func testKeepStatusErrorDocumentThrows() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_GKEEP_STATUS_FIXTURE": "keep-status-error.json",
            ])

        do {
            _ = try await client.keepStatus()
            XCTFail("Expected keepFailed for ok:false")
        } catch BobClientError.keepFailed(let kind, let message, _) {
            XCTAssertEqual(kind, "internal")
            XCTAssertTrue(message.contains("boom"))
        } catch {
            XCTFail("Expected keepFailed, got \(error)")
        }
    }

    func testKeepStatusExit2JSONPreservesTypedError() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_GKEEP_STATUS_ERROR_EXIT2": "1",
            ])

        do {
            _ = try await client.keepStatus()
            XCTFail("Expected keepFailed for exit-2 JSON")
        } catch BobClientError.keepFailed(let kind, let message, _) {
            XCTAssertEqual(kind, "internal")
            XCTAssertTrue(message.contains("boom"))
        } catch {
            XCTFail("Expected keepFailed, got \(error)")
        }
    }

    func testKeepStatusExit2MalformedFallsBackToProcessFailed() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_GKEEP_STATUS_MALFORMED_EXIT2": "1",
            ])

        do {
            _ = try await client.keepStatus()
            XCTFail("Expected processFailed for malformed exit-2")
        } catch BobClientError.processFailed(_, let exitStatus, _) {
            XCTAssertEqual(exitStatus, 2)
        } catch {
            XCTFail("Expected processFailed, got \(error)")
        }
    }

    func testKeepStatusUnsupportedStaysDistinct() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_GKEEP_STATUS_UNSUPPORTED": "1",
            ])

        do {
            _ = try await client.keepStatus()
            XCTFail("Expected unsupportedCommand")
        } catch BobClientError.unsupportedCommand(let command) {
            XCTAssertEqual(command, "gkeep status")
        } catch {
            XCTFail("Expected unsupportedCommand, got \(error)")
        }
    }

    func testKeepStatusSchemaMismatchThrows() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT":
                    #"{"schema_version":2,"ok":true,"configured":true,"keep":{}}"#,
            ])

        do {
            _ = try await client.keepStatus()
            XCTFail("Expected schemaMismatch")
        } catch BobClientError.schemaMismatch(_, let expected, let actual) {
            XCTAssertEqual(expected, 1)
            XCTAssertEqual(actual, 2)
        } catch {
            XCTFail("Expected schemaMismatch, got \(error)")
        }
    }

    func testKeepStatusMalformedJSONThrows() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": "not json",
            ])

        do {
            _ = try await client.keepStatus()
            XCTFail("Expected malformedJSON")
        } catch BobClientError.malformedJSON {
        } catch {
            XCTFail("Expected malformedJSON, got \(error)")
        }
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let fakeBob = packageRoot.appendingPathComponent("Fixtures/fake-bob")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: fakeBob.path))
        return fakeBob.path
    }
}
