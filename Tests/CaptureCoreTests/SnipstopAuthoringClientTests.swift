import Foundation
import XCTest

@testable import CaptureCore

final class SnipstopAuthoringClientTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    /// A stand-in that records its arguments and stdin, then runs `script`.
    private func client(
        _ script: String,
        timeouts: SnipstopAuthoringTimeouts = SnipstopAuthoringTimeouts()
    ) throws -> SnipstopProcessClient {
        let url = directory.appendingPathComponent("snipstop")
        let record = "cd '\(directory.path)' && printf '%s\\n' \"$@\" > args && cat > stdin"
        try "#!/bin/sh\n\(record)\n\(script)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: url.path)
        return SnipstopProcessClient(
            executablePath: url.path,
            environment: ["HOME": directory.path, "PATH": "/usr/bin:/bin"],
            authoringTimeouts: timeouts)
    }

    /// Answers with a recorded reply.
    private func client(replying fixture: String, exit: Int32 = 0) throws -> SnipstopProcessClient {
        try SnippetAuthoringFixtures.data(fixture)
            .write(to: directory.appendingPathComponent("reply"))
        return try client("cat reply; exit \(exit)")
    }

    private func recorded(_ name: String) throws -> String {
        try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }

    private func arguments() throws -> [String] {
        try recorded("args").split(separator: "\n").map(String.init)
    }

    private func add(_ text: String) -> SnipstopSaveRequest {
        SnipstopSaveRequest(verb: .add, trigger: "cpan", scope: .global, text: text)
    }

    func testTextTravelsOnStdinUnchanged() async throws {
        let text = "-- \"pay\" $1 to\nthe `capture` panel 🧭\\"
        _ = try await client(replying: "check-ready").check(add(text))
        XCTAssertEqual(try recorded("stdin"), text)
        XCTAssertEqual(
            try arguments(),
            ["add", "--json", "--scope", "global", "--dry-run", "--", "cpan", "-"])

        _ = try await client(replying: "escape-money").escape("pay $10")
        XCTAssertEqual(try recorded("stdin"), "pay $10")
        XCTAssertEqual(try arguments(), ["escape", "--json", "-"])
    }

    func testASaveAddsOrEditsForReal() async throws {
        let reply = try await client(replying: "save-add").save(add("text"))
        XCTAssertNotNil(reply.savedRevision)
        XCTAssertEqual(
            try arguments(), ["add", "--json", "--scope", "global", "--", "cpan", "-"])

        _ = try await client(replying: "save-edit").save(
            SnipstopSaveRequest(
                verb: .edit, trigger: "q", scope: .sase, text: "text", expectedDigest: "abc"))
        XCTAssertEqual(
            try arguments(),
            [
                "edit", "--json", "--scope", "sase", "--expected-digest", "abc",
                "--body", "-", "--", "q",
            ])
    }

    func testRefusalsArriveBesideANonZeroExit() async throws {
        let taken = try await client(replying: "check-taken", exit: 1).check(add("text"))
        XCTAssertEqual(taken.refusal?.kind, .alreadyExists)
        let conflict = try await client(replying: "save-edit-conflict", exit: 3).save(add("text"))
        XCTAssertEqual(conflict.refusal?.kind, .conflict)
        let held = try await client(replying: "publish-other-edits", exit: 1)
            .publish(SnipstopPublishRequest(expectedTriggers: ["cpan"]))
        guard case .report(let report) = held else { return XCTFail("Held is still a report") }
        XCTAssertEqual(report.status, .held)
    }

    func testPublishNamesWhatItMayTake() async throws {
        let client = try client(replying: "publish-pushed")
        _ = try await client.publish(SnipstopPublishRequest(expectedTriggers: ["cpan", "--"]))
        XCTAssertEqual(try arguments(), ["publish", "--json", "--expect=cpan", "--expect=--"])
        _ = try await client.publish(
            SnipstopPublishRequest(includesEverything: true, pushes: false))
        XCTAssertEqual(try arguments(), ["publish", "--json", "--all", "--no-push"])
        _ = try await client.publish(SnipstopPublishRequest(isDryRun: true))
        XCTAssertEqual(try arguments(), ["publish", "--json", "--dry-run"])
    }

    func testAnOlderSnipstopThatDoesNotKnowTheCommandFails() async throws {
        let client = try client("echo \"error: unrecognized subcommand 'escape'\" >&2; exit 2")
        do {
            _ = try await client.escape("text")
            XCTFail("Expected processFailed")
        } catch SnipstopProcessError.processFailed(_, let exitStatus, let stderr) {
            XCTAssertEqual(exitStatus, 2)
            XCTAssertTrue(stderr.contains("unrecognized subcommand"))
        }
    }

    func testAReplyWithoutItsFactsIsNotTrusted() async throws {
        let client = try client("echo '{\"ok\": true, \"command\": \"add\"}'")
        do {
            _ = try await client.save(add("text"))
            XCTFail("Expected malformedJSON")
        } catch SnipstopProcessError.malformedJSON {}
    }

    func testEachKindOfCommandHasItsOwnLimit() async throws {
        let hung = SnipstopAuthoringTimeouts(check: 0.2, save: 0.3, publish: 0.4)
        let client = try client("exec sleep 30", timeouts: hung)
        func limit(_ run: () async throws -> Void) async throws -> TimeInterval? {
            do {
                try await run()
                return nil
            } catch SnipstopProcessError.timedOut(_, let seconds) {
                return seconds
            }
        }
        let limits = [
            try await limit { _ = try await client.escape("text") },
            try await limit { _ = try await client.check(add("text")) },
            try await limit { _ = try await client.publish(.init(isDryRun: true)) },
            try await limit { _ = try await client.save(add("text")) },
            try await limit { _ = try await client.publish(.init()) },
        ]
        XCTAssertEqual(limits, [0.2, 0.2, 0.2, 0.3, 0.4])
    }

    func testAChildThatIgnoresTerminationIsKilled() async throws {
        let client = try client(
            "trap '' TERM; echo $$ > pid; while :; do sleep 0.05; done",
            timeouts: SnipstopAuthoringTimeouts(check: 0.3))
        do {
            _ = try await client.escape("text")
            XCTFail("Expected timedOut")
        } catch SnipstopProcessError.timedOut {}
        let pid = try XCTUnwrap(
            Int32(try recorded("pid").trimmingCharacters(in: .whitespacesAndNewlines)))
        let deadline = Date().addingTimeInterval(5)
        while kill(pid, 0) == 0, Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNotEqual(kill(pid, 0), 0)
    }

    /// Hiding the panel must not cut a save in half, but an outdated check can go.
    func testCancellingStopsAChecksProcessAndNotASaves() async throws {
        for (isSave, survives) in [(true, true), (false, false)] {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent("started"))
            try? FileManager.default.removeItem(at: directory.appendingPathComponent("finished"))
            try SnippetAuthoringFixtures.data("save-add")
                .write(to: directory.appendingPathComponent("reply"))
            let client = try client("touch started; sleep 0.5; touch finished; cat reply")
            let request = add("text")
            let task = Task {
                isSave ? try await client.save(request) : try await client.check(request)
            }
            let started = directory.appendingPathComponent("started").path
            let deadline = Date().addingTimeInterval(5)
            while !FileManager.default.fileExists(atPath: started), Date() < deadline {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            task.cancel()
            let result = await task.result
            XCTAssertEqual((try? result.get()) != nil, survives)
            XCTAssertEqual(
                FileManager.default.fileExists(
                    atPath: directory.appendingPathComponent("finished").path), survives)
        }
    }
}
