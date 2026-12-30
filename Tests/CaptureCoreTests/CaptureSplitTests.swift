import Foundation
import XCTest

@testable import CaptureCore

final class CaptureSplitTests: XCTestCase {
    private let input = "Caf\u{e9}🧪\r\n\r\nGo 🧭"
    private let success = #"""
        {"ok":true,"schema_version":1,"grammar":66,"count":2,
         "item":{"index":1,"range":{"start":0,"end":9},"context":0,"text":"Caf\u00e9🧪","cursor":9},
         "rest":{"text":"Go 🧭","cursor":7,"count":1}}
        """#
    private let refusal = #"""
        {"ok":false,"schema_version":1,"grammar":66,"count":2,
         "item":{"index":1,"range":{"start":0,"end":9}},
         "code":"split_linked","message":"Capture both together."}
        """#

    private func decode(_ json: String, exit: Int32 = 0, cursor: Int = 9) throws
        -> CaptureSplitResponse
    {
        let result = BobProcessResult(
            generation: 1, command: ["bob", "capture-split"], exitStatus: exit,
            stdout: json, stderr: ""
        )
        return try CaptureSplitResponse.decode(
            result, input: input, cursor: cursor, using: JSONDecoder()
        )
    }

    private func client(_ record: URL, _ overrides: [String: String] = [:]) -> BobProcessClient {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
        let environment = [
            "HOME": record.deletingLastPathComponent().path,
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": record.path,
        ]
        return BobProcessClient(
            executablePath: fixtures.path,
            environment: environment.merging(overrides) { _, value in value }
        )
    }

    func testSplitAndEveryCaptureStepPreserveComposedBytes() async throws {
        let record = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        let splitter = client(record, ["FAKE_BOB_STDOUT": success])
        // Caret between CRLFs clamps to the preceding item's end.
        let reply = try await splitter.captureSplit(input, cursor: 11)
        guard case .success(let split) = reply else { return XCTFail("Expected split") }
        XCTAssertEqual(split.item.cursor, 9)
        XCTAssertEqual(split.rest?.cursor, 7)
        let draft = split.item.text
        XCTAssertTrue(draft.utf8.elementsEqual(input.utf8.prefix(9)))

        let bob = client(record, ["FAKE_BOB_REFUSE_OVERRIDE_FLAG_UNSUPPORTED": "1"])
        let parsed = try await bob.captureParse(draft)
        XCTAssertTrue(parsed.input.utf8.elementsEqual(draft.utf8))
        _ = try await bob.captureLivePreview(draft, priorityRollSeed: "seed")
        _ = try await bob.capture(draft, dryRun: true)
        _ = try await bob.capture(draft, refuseOverride: true)
        let calls = try Data(contentsOf: record)
        let splitCall = "argv=capture-split --cursor 11 --format json\nstdin=\(input)\n"
        XCTAssertNotNil(calls.range(of: Data(splitCall.utf8)))
        for args in [
            "capture-parse --format json", "capture --dry-run --no-clip --format json",
            "capture --format json --dry-run", "capture --format json --refuse-override",
            "capture --format json",
        ] {
            XCTAssertNotNil(calls.range(of: Data("argv=\(args)\nstdin=\(draft)\n".utf8)), args)
        }
    }

    func testLargeSplitDrainsStdinAndSurvivesAnEarlyExit() async throws {
        let record = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        let draft = input + String(repeating: "🧪", count: 50_000) + "\r\n"
        let bob = client(record, ["FAKE_BOB_STDOUT": refusal, "FAKE_BOB_EXIT": "1"])
        _ = try await bob.captureSplit(draft, cursor: 0)
        let calls = try Data(contentsOf: record)
        XCTAssertNotNil(calls.range(of: Data("stdin=\(draft)\n".utf8)))

        // A child that rejects the request before reading stdin can close the
        // pipe during the first write. SIGPIPE must not take down the panel.
        let earlyExit = BobProcessClient(executablePath: "/usr/bin/false", environment: [:])
        do {
            _ = try await earlyExit.captureSplit(draft, cursor: 0)
            XCTFail("Expected process failure")
        } catch BobClientError.processFailed(_, let status, _) {
            XCTAssertEqual(status, 1)
        }
    }

    func testRefusalAndUnknownCommandAreDistinct() async throws {
        let record = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        let bob = client(record, ["FAKE_BOB_STDOUT": refusal, "FAKE_BOB_EXIT": "1"])
        let reply = try await bob.captureSplit(input, cursor: 5)
        guard case .refusal(let reason) = reply else { return XCTFail("Expected refusal") }
        XCTAssertEqual(reason.code, "split_linked")
        XCTAssertEqual(reason.item?.index, 1)
        XCTAssertEqual(reason.message, "Capture both together.")
        XCTAssertFalse(bob.captureSplitKnownUnsupported)

        let old = client(
            record,
            ["FAKE_BOB_STDERR": "unrecognized subcommand 'capture-split'", "FAKE_BOB_EXIT": "2"]
        )
        old.identityTokenProvider = { "old" }
        for _ in 0..<2 {
            do {
                _ = try await old.captureSplit("Task", cursor: 0)
                XCTFail("Expected an upgrade error")
            } catch BobClientError.unsupportedCommand(let command) {
                XCTAssertEqual(command, "capture-split")
            }
        }
        let calls = try String(contentsOf: record, encoding: .utf8)
        XCTAssertEqual(calls.components(separatedBy: "argv=capture-split").count - 1, 2)
        XCTAssertTrue(calls.contains("argv=capture-split --cursor 0 --format json\nstdin=Task\n"))
        XCTAssertTrue(old.captureSplitKnownUnsupported)
        old.identityTokenProvider = { "replacement" }
        XCTAssertFalse(old.captureSplitKnownUnsupported)
    }

    func testSingletonAndRefusalWithoutAnItem() throws {
        let single = #"""
            {"ok":true,"schema_version":1,"grammar":66,"count":1,
             "item":{"index":1,"range":{"start":0,"end":9},"context":0,
                     "text":"Caf\u00e9🧪\r\n\r\nGo 🧭","cursor":13},"rest":null}
            """#
        guard case .success(let split) = try decode(single, cursor: 13) else {
            return XCTFail("Expected passthrough")
        }
        XCTAssertNil(split.rest)
        XCTAssertTrue(split.item.text.utf8.elementsEqual(input.utf8))
        XCTAssertThrowsError(try decode(single, cursor: 9))
        let header = #"""
            {"ok":false,"schema_version":1,"grammar":66,"count":0,"item":null,
             "code":"split_no_item","message":"Choose an item."}
            """#
        guard case .refusal(let reason) = try decode(header, exit: 1) else {
            return XCTFail("Expected header refusal")
        }
        XCTAssertNil(reason.item)
    }

    func testMalformedRepliesCannotBeUsedAsSplits() throws {
        XCTAssertThrowsError(try decode(success, exit: 1))
        XCTAssertThrowsError(try decode(success, exit: 2))
        XCTAssertThrowsError(try decode(refusal))
        XCTAssertThrowsError(try decode(success, cursor: 6))
        XCTAssertThrowsError(try decode(success, cursor: -1))
        XCTAssertThrowsError(try decode(success, cursor: Int.max))
        XCTAssertThrowsError(try decode(refusal.replacingOccurrences(of: "9", with: "6"), exit: 1))
        for (key, replacement) in [
            (#""schema_version":1"#, #""schema_version":2"#),
            (#""index":1"#, #""index":0"#),
            (#""index":1"#, #""index":3"#),
            (#""count":2"#, #""count":1"#),
            (#""count":1"#, #""count":0"#),
            (#""start":0"#, #""start":-1"#),
            (#""end":9"#, #""end":6"#),
            (#""end":9"#, #""end":999"#),
            (#""cursor":9"#, #""cursor":6"#),
            (#""cursor":7"#, #""cursor":4"#),
            (#""context":0"#, #""context":4"#),
            (#""context":0"#, #""context":-1"#),
            (#"Caf\u00e9"#, #"Cafe\u0301"#),
            (#"Caf\u00e9"#, #"Car\u00e9"#),
            (#""rest":"#, #""unknown":"#),
        ] {
            let bad = success.replacingOccurrences(of: key, with: replacement)
            XCTAssertThrowsError(try decode(bad), replacement)
        }
    }
}
