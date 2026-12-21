import Foundation
import XCTest

@testable import CaptureCore

final class SnipstopProcessClientTests: XCTestCase {
    private enum BoundedWaitError: Error {
        case expired
    }

    private func boundedValue<Value: Sendable>(
        _ task: Task<Value, Error>,
        timeout: TimeInterval = 10
    ) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask { try await task.value }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                task.cancel()
                throw BoundedWaitError.expired
            }
            defer { group.cancelAll() }
            guard let value = try await group.next() else {
                throw BoundedWaitError.expired
            }
            return value
        }
    }

    private func validExportJSON() -> String {
        "{\"schema_version\":1,\"profile\":\"capture\",\"revision\":\"sha256:demo\","
            + "\"tab_mode\":\"all\",\"entries\":[{\"trigger\":\"demo\","
            + "\"canonical\":\"demo\",\"match\":\"word\",\"text\":\"hello\","
            + "\"stops_utf16\":[],\"exit_utf16\":5,\"direct_tab\":true,"
            + "\"description\":null}]}"
    }

    private func makeFakeSnipstop(script: String) throws -> String {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("snipstop")
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    func testValidExportReturnsSnapshot() async throws {
        let path = try makeFakeSnipstop(
            script: "#!/bin/sh\nprintf '%s' '\(validExportJSON())'\n")
        let client = SnipstopProcessClient(
            executablePath: path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"])

        let snapshot = try await boundedValue(Task { try await client.exportSnapshot() })
        XCTAssertEqual(snapshot.source, .snipstop)
        XCTAssertEqual(snapshot.entries.count, 1)
        XCTAssertEqual(snapshot.entries.first?.trigger, "demo")
        XCTAssertEqual(snapshot.wordEntriesByTrigger["demo"]?.text, "hello")
    }

    func testSaseScopeUsesScopeExportAndRequiresSaseProfile() async throws {
        let json = validExportJSON().replacingOccurrences(
            of: "\"profile\":\"capture\"",
            with: "\"profile\":\"sase\""
        )
        let path = try makeFakeSnipstop(
            script: "#!/bin/sh\n"
                + "[ \"$1\" = export ] && [ \"$2\" = --scope ] "
                + "&& [ \"$3\" = sase ] || exit 9\n"
                + "printf '%s' '\(json)'\n"
        )
        let client = SnipstopProcessClient(
            executablePath: path,
            scope: .sase,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"])

        let snapshot = try await boundedValue(Task { try await client.exportSnapshot() })
        XCTAssertEqual(snapshot.entries.first?.trigger, "demo")
    }

    func testMalformedJSONThrows() async throws {
        let path = try makeFakeSnipstop(script: "#!/bin/sh\nprintf '%s' 'not json'\n")
        let client = SnipstopProcessClient(
            executablePath: path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"])

        do {
            _ = try await boundedValue(Task { try await client.exportSnapshot() })
            XCTFail("Expected malformedJSON")
        } catch let error as SnipstopProcessError {
            guard case .malformedJSON = error else {
                return XCTFail("Expected malformedJSON, got \(error)")
            }
        }
    }

    func testNonZeroExitThrowsProcessFailed() async throws {
        let path = try makeFakeSnipstop(
            script: "#!/bin/sh\necho boom >&2\nexit 3\n")
        let client = SnipstopProcessClient(
            executablePath: path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"])

        do {
            _ = try await boundedValue(Task { try await client.exportSnapshot() })
            XCTFail("Expected processFailed")
        } catch let error as SnipstopProcessError {
            guard case .processFailed(_, let exitStatus, _) = error else {
                return XCTFail("Expected processFailed, got \(error)")
            }
            XCTAssertEqual(exitStatus, 3)
        }
    }

    func testInvalidUTF16SplitThrowsValidationError() async throws {
        let json =
            "{\"schema_version\":1,\"profile\":\"capture\","
            + "\"revision\":\"sha256:demo\",\"tab_mode\":\"all\",\"entries\":["
            + "{\"trigger\":\"demo\",\"canonical\":\"demo\",\"match\":\"word\","
            + "\"text\":\"🧭x\",\"stops_utf16\":[{\"index\":1,\"location\":1,"
            + "\"length\":0}],\"exit_utf16\":3,\"direct_tab\":true,"
            + "\"description\":null}]}"
        let path = try makeFakeSnipstop(
            script: "#!/bin/sh\nprintf '%s' '\(json)'\n")
        let client = SnipstopProcessClient(
            executablePath: path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"])

        do {
            _ = try await boundedValue(Task { try await client.exportSnapshot() })
            XCTFail("Expected surrogateSplit")
        } catch let error as SnipstopCatalogError {
            XCTAssertEqual(error, .surrogateSplit(trigger: "demo", offset: 1))
        }
    }

    func testTimeoutTerminatesTheProcess() async throws {
        let path = try makeFakeSnipstop(script: "#!/bin/sh\nsleep 30\n")
        let client = SnipstopProcessClient(
            executablePath: path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"],
            timeout: 0.5)

        do {
            _ = try await boundedValue(Task { try await client.exportSnapshot() })
            XCTFail("Expected timedOut")
        } catch let error as SnipstopProcessError {
            guard case .timedOut = error else {
                return XCTFail("Expected timedOut, got \(error)")
            }
        }
    }

    func testOversizeOutputThrows() async throws {
        let script =
            "#!/bin/sh\ni=0\nwhile [ $i -lt 2000 ]; do\n"
            + "echo 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx'\n"
            + "i=$((i+1))\ndone\n"
        let path = try makeFakeSnipstop(script: script)
        let client = SnipstopProcessClient(
            executablePath: path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"],
            maximumOutputBytes: 1024)

        do {
            _ = try await boundedValue(Task { try await client.exportSnapshot() })
            XCTFail("Expected oversize")
        } catch let error as SnipstopProcessError {
            guard case .oversize = error else {
                return XCTFail("Expected oversize, got \(error)")
            }
        }
    }
}
