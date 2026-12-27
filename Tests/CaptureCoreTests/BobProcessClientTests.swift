import Foundation
import XCTest

@testable import CaptureCore

/// Minimal versioned envelope for the `decodeReport` tests.
private struct DecodeReportStub: Decodable, SchemaVersioned {
    var schemaVersion: Int
    var name: String?

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case name
    }
}

final class BobProcessClientTests: XCTestCase {
    private enum BoundedWaitError: Error {
        case expired
    }

    private func boundedValue<Value: Sendable>(
        _ task: Task<Value, Error>,
        timeout: TimeInterval = 5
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

    func testCloseAliasProbeDoesNotCancelAnEditorRewrite() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let release = directory.appendingPathComponent("release")
        let record = directory.appendingPathComponent("calls")
        defer { try? Data().write(to: release) }
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": record.path,
                "FAKE_BOB_REWRITE_RELEASE_PATH": release.path,
            ]
        )
        let probe = Task {
            try await client.captureRewrite("xx", cursor: 2, lane: "close-alias-probe")
        }
        let edit = Task { try await client.captureRewrite("xs", cursor: 2) }
        let deadline = Date().addingTimeInterval(4)
        var sawBoth = false
        while Date() < deadline {
            let calls = (try? String(contentsOf: record)) ?? ""
            if calls.contains("-- xx"), calls.contains("-- xs") {
                sawBoth = true
                break
            }
            await Task.yield()
        }
        XCTAssertTrue(sawBoth, "Both subprocesses must start before either reply is released")
        try Data().write(to: release)
        let probeReply = try await boundedValue(probe)
        let editReply = try await boundedValue(edit)
        XCTAssertEqual(probeReply.text, "x!")
        XCTAssertEqual(editReply.text, "x*")
    }

    func testCaptureParseRunsDirectArgvAndDecodesJSON() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureParse("Call bank @Cash+")

        XCTAssertEqual(response.body, "Call bank")
        XCTAssertEqual(response.mode, "incomplete")
        XCTAssertEqual(response.needs, ["task"])
        XCTAssertEqual(response.spans.map(\.kind), ["sub_bullet_route", "interactive_placeholder"])
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- Call bank @Cash+"))
        XCTAssertTrue(record.contains("PATH=/usr/bin:/bin"))
    }

    func testCaptureRelatedUsesItsOwnJSONCommandAndDraftArgument() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_RELATED_FIXTURE": "capture-related/recapture.json",
            ]
        )

        let draft = "Install new UPS battery"
        let response = try await client.captureRelated(draft)

        XCTAssertEqual(response.schemaVersion, 1)
        XCTAssertEqual(response.items.first?.matches.first?.band, .sameTitle)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-related --format json -- \(draft)"))
    }

    func testCaptureRelatedUnsupportedCommandIsRememberedForThisBobIdentity() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_RELATED_UNSUPPORTED": "1",
            ]
        )

        for _ in 0..<2 {
            do {
                _ = try await client.captureRelated("some task")
                XCTFail("Expected unsupported command")
            } catch BobClientError.unsupportedCommand(let command) {
                XCTAssertEqual(command, "capture-related")
            }
        }

        XCTAssertTrue(client.captureRelatedKnownUnsupported)
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-related").count - 1, 1)
    }

    func testNewCaptureRelatedCallWaitsForTheInFlightRelatedLane() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let termURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_TERM_PATH": termURL.path,
                "FAKE_BOB_RELATED_DELAY_SECONDS": "0.4",
            ]
        )

        let first = Task { try await client.captureRelated("first draft") }
        let firstDeadline = Date().addingTimeInterval(2)
        while Date() < firstDeadline {
            if let record = try? String(contentsOf: recordURL),
                record.contains("argv=capture-related --format json -- first draft")
            {
                break
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let second = Task { try await client.captureRelated("second draft") }
        let firstResponse = try await boundedValue(first)
        let secondResponse = try await boundedValue(second)

        XCTAssertTrue(firstResponse.ok)
        XCTAssertTrue(secondResponse.ok)
        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path))
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-related").count - 1, 2)
    }

    func testLatestWinsParseLetsTheInFlightRequestLandThenRunsTheNewest() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let termURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_TERM_PATH": termURL.path,
                "FAKE_BOB_DELAY_SECONDS": "0.35",
            ]
        )

        let first = Task { try await client.captureParse("first") }
        let firstDeadline = Date().addingTimeInterval(2)
        while Date() < firstDeadline {
            if let record = try? String(contentsOf: recordURL),
                record.contains("argv=capture-parse --format json -- first")
            {
                break
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let second = Task { try await client.captureParse("second") }
        let firstParse = try await boundedValue(first)
        let secondParse = try await boundedValue(second)

        XCTAssertEqual(firstParse.input, "first")
        XCTAssertEqual(secondParse.input, "second")
        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path))
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-parse").count - 1, 2)
    }

    func testLatestWinsKeepsOnlyTheNewestPendingRequest() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_DELAY_SECONDS": "0.35",
            ]
        )

        let first = Task { try await client.captureParse("first") }
        let firstDeadline = Date().addingTimeInterval(2)
        while Date() < firstDeadline {
            if let record = try? String(contentsOf: recordURL),
                record.contains("argv=capture-parse --format json -- first")
            {
                break
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let second = Task { try await client.captureParse("second") }
        try await Task.sleep(nanoseconds: 40_000_000)
        let third = Task { try await client.captureParse("third") }

        let firstParse = try await boundedValue(first)
        XCTAssertEqual(firstParse.input, "first")
        do {
            _ = try await boundedValue(second)
            XCTFail("The superseded pending parse should not run")
        } catch is CancellationError {
            // Latest-wins dropped the middle request.
        }
        let thirdParse = try await boundedValue(third)
        XCTAssertEqual(thirdParse.input, "third")
        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("argv=capture-parse --format json -- second"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture-parse").count - 1, 2)
    }

    func testCancelledAfterTurnGrantReleasesTheLane() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        client.laneTurnGrantedHookForTests = {
            withUnsafeCurrentTask { $0?.cancel() }
        }

        let cancelled = Task { try await client.captureParse("cancelled") }
        do {
            _ = try await boundedValue(cancelled)
            XCTFail("The parse cancelled after its turn was granted should not run")
        } catch is CancellationError {
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }

        client.laneTurnGrantedHookForTests = nil
        let nextTask = Task { try await client.captureParse("next") }
        let next = try await boundedValue(nextTask)
        XCTAssertEqual(next.input, "next")
        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("argv=capture-parse --format json -- cancelled"))
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- next"))
    }

    func testCancellingAnInFlightRewriteLetsTheProbeRun() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_REWRITE_DELAY_SECONDS": "0.35",
            ]
        )

        let first = Task { try await client.captureRewrite("first", cursor: 5) }
        let firstDeadline = Date().addingTimeInterval(2)
        while Date() < firstDeadline {
            if let record = try? String(contentsOf: recordURL),
                record.contains("argv=capture-rewrite")
            {
                break
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        first.cancel()
        let probe = try await boundedValue(
            Task { try await client.captureRewrite("probe", cursor: 5) }
        )
        XCTAssertEqual(probe.input, "probe")
        do {
            _ = try await boundedValue(first)
        } catch is CancellationError {
        } catch {
            // SIGTERM can also surface as a failed process; the probe must still land.
        }
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-rewrite --cursor 5 --format json -- probe"))
    }

    func testBackgroundCompletionLaneDoesNotKillKeystrokeCompletion() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let termURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_TERM_PATH": termURL.path,
                "FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS": "0.35",
                "FAKE_BOB_GOTO_NOTES_DELAY_SECONDS": "0.35",
            ]
        )

        let background = Task {
            try await client.captureComplete(
                "",
                cursor: 0,
                goto: .notes,
                lane: BobProcessClient.completionBackgroundLane
            )
        }
        let keystroke = Task {
            try await client.captureComplete("+", cursor: 1)
        }
        let backgroundReply = try await boundedValue(background, timeout: 15)
        let keystrokeReply = try await boundedValue(keystroke, timeout: 15)

        XCTAssertEqual(backgroundReply.context, "note_goto")
        XCTAssertEqual(keystrokeReply.context, "task_parent")
        XCTAssertFalse(FileManager.default.fileExists(atPath: termURL.path))
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 2)
    }

    func testCaptureParseDecodesPlusSubBulletAndCaretIdOnlyMarkers() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let subBullet = try await client.captureParse("Add context @file+parent-id")
        XCTAssertEqual(subBullet.mode, "sub_bullet")
        XCTAssertEqual(subBullet.blockID, "parent-id")
        XCTAssertEqual(subBullet.spans.map(\.kind), ["sub_bullet_route", "sub_bullet_block_id"])

        let authored = try await client.captureParse("Follow up @file^new-id")
        XCTAssertEqual(authored.mode, "task")
        XCTAssertEqual(authored.blockID, "new-id")
        XCTAssertEqual(authored.spans.map(\.kind), ["task_block_id_route", "task_block_id"])
    }

    func testCaptureParseRunsMultilineDraftAsOneArgvElementAndDecodesSubBullets() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = nestedMultilineDraft()

        let response = try await client.captureParse(draft)

        XCTAssertEqual(response.body, "Prepare launch")
        XCTAssertEqual(
            response.subBullets,
            ["confirm owner", "text owner", "attach checklist", "verify links"]
        )
        XCTAssertEqual(response.subBulletDepths, [1, 2, 1, 2])
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- \(draft)"))
    }

    func testCaptureParseRunsBatchDraftAsOneArgvElementAndDecodesItems() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "First item @Cash\n\nSecond item @notes#Ideas"

        let response = try await client.captureParse(draft)

        XCTAssertEqual(response.items.map(\.body), ["First item", "Second item"])
        XCTAssertEqual(response.items.compactMap(\.route), ["cash", "notes"])
        XCTAssertEqual(response.items[1].section, "Ideas")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- \(draft)"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture-parse").count - 1, 1)
    }

    func testCaptureParseDecodesTaskBlockIDMarker() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureParse("idea @ma^new-id")

        XCTAssertEqual(response.mode, "task")
        XCTAssertEqual(response.route, "ma")
        XCTAssertEqual(response.blockID, "new-id")
        XCTAssertEqual(response.spans.map(\.kind), ["task_block_id_route", "task_block_id"])
    }

    func testCaptureParseDecodesPomodoroStartSuffix() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureParse("Write outline @sase:outline=3")

        XCTAssertEqual(response.mode, "pomodoro_task")
        XCTAssertEqual(
            response.pomodoroStart,
            PomodoroStartSpec(raw: "3", durationUnits: 3, offsetUnits: 0)
        )
        XCTAssertEqual(
            response.spans.map(\.kind),
            ["pomodoro_route", "pomodoro_block_id", "pomodoro_start"]
        )
    }

    func testCaptureParseSurfacesInvalidStartSuffixAsDiagnostic() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureParse("Do work @sase:outline=abc")

        XCTAssertNil(response.pomodoroStart)
        XCTAssertEqual(response.diagnostics.first?.code, "invalid_pomodoro_start")
        XCTAssertEqual(response.diagnostics.first?.range, CaptureRange(start: 8, end: 25))
    }

    func testCaptureParseDecodesPomodoroAdjustSpec() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureParse("+5")

        XCTAssertEqual(response.mode, "pomodoro_adjust")
        XCTAssertEqual(
            response.pomodoroAdjust,
            PomodoroAdjustSpec(raw: "+5", plus: true, units: 5)
        )
        XCTAssertEqual(response.spans.map(\.kind), ["pomodoro_adjust"])
    }

    func testCaptureParseSurfacesInvalidAdjustMagnitudeAsDiagnostic() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureParse("+0")

        XCTAssertNil(response.pomodoroAdjust)
        XCTAssertEqual(response.diagnostics.first?.code, "invalid_pomodoro_adjustment")
        XCTAssertEqual(response.diagnostics.first?.range, CaptureRange(start: 0, end: 2))
    }

    func testCaptureCompleteOffersNoCandidatesForAdjustment() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        // An adjustment is an action, so Bob offers no route or task
        // completion candidates for it.
        let response = try await client.captureComplete("+5", cursor: 2)

        XCTAssertNil(response.context)
        XCTAssertTrue(response.candidates.isEmpty)
    }

    func testCaptureRewriteRunsCursorAwareEndpoint() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureRewrite("Buy milk @dev @@", cursor: 16)

        XCTAssertTrue(response.changed)
        XCTAssertEqual(response.text, "Buy milk @@dev")
        XCTAssertEqual(response.cursor, 14)
        XCTAssertEqual(response.rule, "absorb_local_marker")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-rewrite --cursor 16 --format json -- Buy milk @dev @@"))
    }

    func testCaptureRewriteDecodesSeparatorToggleFixture() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureRewrite("Do work @file:id^", cursor: 17)

        XCTAssertTrue(response.changed)
        XCTAssertEqual(response.rule, "switch_block_id_separator")
        XCTAssertEqual(response.text, "Do work @file^id")
        XCTAssertEqual(response.cursor, 16)
        XCTAssertEqual(response.summary, "Changed @file:id to @file^id")
        XCTAssertEqual(
            response.edits,
            [CaptureRewriteEdit(range: CaptureRange(start: 8, end: 17), replacement: "@file^id")]
        )
    }

    func testCaptureRewriteRejectsWrongSchemaVersion() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":true,"schema_version":2,"input":"@@","text":"@@","changed":false}"#,
            ]
        )

        do {
            _ = try await client.captureRewrite("@@", cursor: 2)
            XCTFail("Expected schema mismatch")
        } catch BobClientError.schemaMismatch(_, let expected, let actual) {
            XCTAssertEqual(expected, 1)
            XCTAssertEqual(actual, 2)
        }
    }

    func testCaptureCompleteRunsCursorAwareEndpoint() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureComplete("idea @", cursor: 6)

        XCTAssertEqual(response.context, "route")
        XCTAssertEqual(response.candidates.first?.replacement, "today")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 6 --format json -- idea @"))
    }

    func testCaptureCompleteOptionallyIncludesClosedTasks() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureComplete(
            "",
            cursor: 0,
            goto: .tasks,
            includeClosedTasks: true
        )

        XCTAssertEqual(response.candidates.count, 3)
        XCTAssertEqual(response.candidates.last?.closed, "2020-10-18")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --goto tasks --closed-tasks --cursor 0 "
                    + "--format json -- \n")
        )
    }

    func testGotoSendsItsScopeAndAnEmptyQuery() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let tasks = try await client.captureComplete("", cursor: 0, goto: .tasks)
        let notes = try await client.captureComplete("", cursor: 0, goto: .notes)

        XCTAssertTrue(CaptureGotoScope.tasks.matches(tasks))
        XCTAssertFalse(CaptureGotoScope.notes.matches(tasks))
        XCTAssertTrue(CaptureGotoScope.notes.matches(notes))
        XCTAssertFalse(CaptureGotoScope.tasks.matches(notes))
        XCTAssertFalse(client.gotoKnownUnsupported)
        let record = try String(contentsOf: recordURL)
        for scope in ["tasks", "notes"] {
            XCTAssertTrue(
                record.contains(
                    "argv=capture-complete --all-tasks --goto \(scope) --cursor 0 --format json -- \n"
                ),
                record
            )
        }
    }

    func testGotoUnsupportedOptionIsRememberedForThatBob() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_GOTO_UNSUPPORTED": "1",
            ]
        )

        for scope in CaptureGotoScope.allCases {
            do {
                _ = try await client.captureComplete("", cursor: 0, goto: scope)
                XCTFail("Expected unsupportedOption")
            } catch BobClientError.unsupportedOption(let option) {
                XCTAssertEqual(option, "--goto")
            } catch {
                XCTFail("Expected unsupportedOption, got \(error)")
            }
        }
        XCTAssertTrue(client.gotoKnownUnsupported)
        // The draft's own completion still works, and only one probe ran.
        _ = try await client.captureComplete("+", cursor: 1)
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "--goto").count - 1, 1)
    }

    /// An older Bob answers `/` text with a Go To context but no scope the app
    /// asked for, so it can never fill a Go To pool.
    func testDraftSlashCompletionNeverMatchesAGotoScope() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_GRAMMAR_59": "1"]
        )

        let tasks = try await client.captureComplete("/", cursor: 1)
        let notes = try await client.captureComplete("//", cursor: 2)

        XCTAssertEqual(tasks.context, "task_goto")
        XCTAssertFalse(CaptureGotoScope.tasks.matches(tasks))
        XCTAssertEqual(notes.context, "note_goto")
        XCTAssertFalse(CaptureGotoScope.notes.matches(notes))
    }

    func testCaptureCompleteOptionallyIncludesArchivedNotes() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureComplete(
            "",
            cursor: 0,
            goto: .notes,
            includeArchivedNotes: true
        )

        XCTAssertEqual(response.context, "note_goto")
        XCTAssertEqual(response.noteGoto?.archived, true)
        XCTAssertEqual(response.noteGoto?.listed, 6)
        XCTAssertTrue(response.candidates.contains { $0.notePath == "done/a_done.md" })
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --goto notes --archived-notes --cursor 0 "
                    + "--format json -- \n")
        )
    }

    func testCaptureCompleteArchivedNotesUnsupportedOptionMapsOldBob() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_ARCHIVED_NOTES_UNSUPPORTED": "1",
            ]
        )

        do {
            _ = try await client.captureComplete(
                "", cursor: 0, goto: .notes, includeArchivedNotes: true)
            XCTFail("Expected unsupportedOption")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--archived-notes")
        } catch {
            XCTFail("Expected unsupportedOption, got \(error)")
        }
    }

    func testOpenFirstFallsBackAndRemembersOlderBobCapability() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_OPEN_FIRST_UNSUPPORTED": "1",
                "FAKE_BOB_CAPTURE_COMPLETE_FIXTURE": "task-link-complete-full.json",
            ]
        )

        let fallback = try await client.captureComplete("+", cursor: 1, openFirst: true)
        let remembered = try await client.captureComplete("+", cursor: 1, openFirst: true)

        XCTAssertEqual(fallback, remembered)
        XCTAssertTrue(client.openFirstKnownUnsupported)
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 3)
        XCTAssertTrue(record.contains("--open-first"))
        XCTAssertEqual(record.components(separatedBy: "--open-first").count - 1, 1)
    }

    func testDraftCandidatesFallBackBesideOpenFirstAndAreRemembered() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_OPEN_FIRST_UNSUPPORTED": "1",
                "FAKE_BOB_DRAFT_CANDIDATES_UNSUPPORTED": "1",
                "FAKE_BOB_DRAFT_DEPENDENCY": "1",
            ]
        )
        let draft = "@bob\n- Design the parser ^design\n- Write docs\n- Implement &"

        let fallback = try await client.captureComplete(
            draft, cursor: 59, openFirst: true, draftCandidates: true)
        let remembered = try await client.captureComplete(
            draft, cursor: 59, openFirst: true, draftCandidates: true)

        XCTAssertEqual(fallback, remembered)
        XCTAssertEqual(fallback.candidates.map(\.inDraft), [nil, nil])
        XCTAssertTrue(client.openFirstKnownUnsupported)
        XCTAssertTrue(client.draftCandidatesKnownUnsupported)
        // Both flags, then one, then neither; the second call asks once.
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 4)
        XCTAssertEqual(record.components(separatedBy: "--open-first").count - 1, 1)
        XCTAssertEqual(record.components(separatedBy: "--draft-candidates").count - 1, 2)
    }

    func testDraftCandidatesReachBobOnlyWhereTheyApply() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_DRAFT_DEPENDENCY": "1",
            ]
        )
        let draft = "@bob\n- Design the parser ^design\n- Write docs\n- Implement &"

        let rows = try await client.captureComplete(draft, cursor: 59, draftCandidates: true)
        XCTAssertEqual(rows.candidates.compactMap(\.inDraft?.item), [2, 1])
        XCTAssertEqual(rows.candidates.compactMap(\.draftTaskRef), ["draft:2", "draft:1"])
        XCTAssertFalse(client.draftCandidatesKnownUnsupported)

        // The closed-task pool is vault history.
        _ = try await client.captureComplete(
            draft, cursor: 59, includeClosedTasks: true, draftCandidates: true)
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "--draft-candidates").count - 1, 1)
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --draft-candidates --cursor 59 --format json"))
    }

    func testCapturesIntoComparesTheVaultBobReported() {
        func client(_ vault: String?) -> BobProcessClient {
            BobProcessClient(
                executablePath: "/usr/bin/true",
                environment: vault.map { ["BOB_DIR": $0] } ?? [:])
        }
        XCTAssertTrue(client("/tmp/bob-a").capturesInto(vault: "/tmp/bob-a/"))
        XCTAssertFalse(client("/tmp/bob-a").capturesInto(vault: "/tmp/bob-b"))
        // An older Bob or the default vault names no folder to compare.
        XCTAssertTrue(client("/tmp/bob-a").capturesInto(vault: nil))
        XCTAssertTrue(client(nil).capturesInto(vault: "/tmp/bob-b"))
    }

    /// macOS `Process` decomposes `é`, so Bob's draft edits would miss this
    /// draft. Such a draft keeps the vault rows.
    func testDraftThatCannotReachBobByteForByteKeepsVaultRows() async throws {
        XCTAssertFalse(BobProcessClient.argumentKeepsItsBytes("Design the pars\u{E9}r"))
        XCTAssertTrue(BobProcessClient.argumentKeepsItsBytes("Design the parse\u{301}r"))
        XCTAssertTrue(BobProcessClient.argumentKeepsItsBytes("Design the parsør 🧪 — ok"))

        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_DRAFT_DEPENDENCY": "1",
            ]
        )
        for name in ["pars\u{E9}r", "parsør"] {
            let draft = "@bob\n- Design the \(name)\n- Write docs\n- Implement &"
            _ = try? await client.captureComplete(draft, cursor: 52, draftCandidates: true)
        }
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 2)
        XCTAssertEqual(record.components(separatedBy: "--draft-candidates").count - 1, 1)
        XCTAssertFalse(client.draftCandidatesKnownUnsupported)
    }

    /// The same guards on `((`: the byte check, the Closed scope, and one
    /// retry without a flag this Bob rejects.
    func testTaskWikilinkDraftCandidatesKeepEveryGuard() async throws {
        func client(_ extra: [String: String] = [:]) throws -> (BobProcessClient, URL) {
            let recordURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
            var environment = [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_DRAFT_LINK": "1",
            ]
            environment.merge(extra) { $1 }
            return (
                BobProcessClient(executablePath: try fakeBobPath(), environment: environment),
                recordURL
            )
        }
        func flags(_ recordURL: URL) throws -> [Bool] {
            try String(contentsOf: recordURL, encoding: .utf8).components(separatedBy: "argv=")
                .filter { $0.hasPrefix("capture-complete") }
                .map { $0.contains("--draft-candidates") }
        }
        let draft = """
            @sase_bob
            - Create the bøb-beads dir ^bob-beads-dir
            - Plan the move ((
            - Migrate bead creation
            """

        let (current, record) = try client()
        let rows = try await current.captureComplete(
            draft, cursor: 71, openFirst: true, draftCandidates: true)
        XCTAssertEqual(rows.candidates.compactMap(\.draftTaskRef), ["draft:1", "draft:3"])
        let closed = try await current.captureComplete(
            draft, cursor: 71, includeClosedTasks: true, draftCandidates: true)
        XCTAssertEqual(closed.candidates.compactMap(\.draftTaskRef), [])
        _ = try? await current.captureComplete(
            draft.replacingOccurrences(of: "ø", with: "\u{F3}"),
            cursor: 71, openFirst: true, draftCandidates: true)
        XCTAssertEqual(try flags(record), [true, false, false])

        let (older, olderRecord) = try client(["FAKE_BOB_DRAFT_CANDIDATES_UNSUPPORTED": "1"])
        for _ in 1...2 {
            let fallback = try await older.captureComplete(
                draft, cursor: 71, openFirst: true, draftCandidates: true)
            XCTAssertEqual(fallback.context, "wikilink_task")
            XCTAssertEqual(fallback.candidates.compactMap(\.draftTaskRef), [])
        }
        XCTAssertTrue(older.draftCandidatesKnownUnsupported)
        XCTAssertEqual(try flags(olderRecord), [true, false, false], "one retry, then remembered")
    }

    func testCaptureCompleteClosedTasksUnsupportedOptionMapsOldBob() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_CLOSED_TASKS_UNSUPPORTED": "1",
            ]
        )

        do {
            _ = try await client.captureComplete(
                "", cursor: 0, goto: .tasks, includeClosedTasks: true)
            XCTFail("Expected unsupportedOption")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--closed-tasks")
        } catch {
            XCTFail("Expected unsupportedOption, got \(error)")
        }
    }

    func testCaptureCompleteRunsBatchDraftAsOneArgvElement() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "First item @Cash\n\nSecond item @notes#Ideas"

        let response = try await client.captureComplete(draft, cursor: 36)

        XCTAssertEqual(response.context, "route")
        XCTAssertEqual(response.replacement, CaptureRange(start: 31, end: 36))
        XCTAssertEqual(response.candidates.first?.replacement, "notes")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 36 --format json -- \(draft)"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
    }

    func testCaptureCompleteAllTasksDecodesLaterBatchItemAsOneArgvElement() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = laterTaskBatchDraft()

        let response = try await client.captureComplete(draft, cursor: draft.utf8.count)

        XCTAssertEqual(response.context, "task")
        XCTAssertEqual(response.replacement, CaptureRange(start: 39, end: 43))
        XCTAssertEqual(response.candidates.map(\.text), ["Handoff ready", "Plan the handoff"])
        XCTAssertEqual(response.candidates.map(\.blockID), ["hand-ready", nil])
        guard response.candidates.count == 2 else {
            return
        }
        XCTAssertFalse(response.candidates[0].requiresBlockID)
        XCTAssertTrue(response.candidates[1].requiresBlockID)
        XCTAssertEqual(response.candidates[1].replacement, "")
        XCTAssertEqual(response.candidates[1].route, "file")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture-complete --all-tasks --cursor 43 --format json -- \(draft)")
        )
        XCTAssertEqual(record.components(separatedBy: "argv=capture-complete").count - 1, 1)
    }

    func testCaptureCompleteTaskBlockIDMarkerCompletesRouteAndAuthoredID() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let route = try await client.captureComplete("idea @ma^new-id", cursor: 8)
        XCTAssertEqual(route.context, "route")
        XCTAssertEqual(route.replacement, CaptureRange(start: 6, end: 8))
        XCTAssertEqual(route.candidates.first?.route, "mac_inbox")

        let authoredID = try await client.captureComplete("idea @ma^new-id", cursor: 12)
        XCTAssertEqual(authoredID.context, "task_block_id")
        XCTAssertTrue(authoredID.candidates.isEmpty)
        XCTAssertEqual(authoredID.replacement, CaptureRange(start: 9, end: 15))
        XCTAssertEqual(authoredID.blockID?.intent, .new)
    }

    func testCaptureCompleteOffersTasksOnPlusSideAndBlockIDOnAuthoredCaretId() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let plusSide = try await client.captureComplete("note @Cash+goog", cursor: 15)
        XCTAssertEqual(plusSide.context, "task")
        XCTAssertEqual(plusSide.candidates.first?.blockID, "goog-exit")
        XCTAssertFalse(plusSide.candidates.first?.requiresBlockID ?? true)
        XCTAssertEqual(plusSide.candidates[1].taskRef, "8:missingidea")
        XCTAssertTrue(plusSide.candidates[1].requiresBlockID)
        XCTAssertEqual(plusSide.candidates[1].replacement, "")

        let authoredId = try await client.captureComplete("Do work @Dev^new-id", cursor: 19)
        XCTAssertEqual(authoredId.context, "task_block_id")
        XCTAssertEqual(authoredId.candidates.count, 0)
        XCTAssertEqual(authoredId.replacement, CaptureRange(start: 13, end: 19))
        XCTAssertEqual(authoredId.blockID?.intent, .new)

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 15 --format json -- note @Cash+goog"))
        XCTAssertTrue(record.contains("argv=capture-complete --all-tasks --cursor 19 --format json -- Do work @Dev^new-id"))
    }

    func testAssignCaptureTaskIDRunsDedicatedCommandAndDecodesSuccess() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.assignCaptureTaskID(
            route: "file",
            taskRef: "8:missingidea",
            blockID: "new-id"
        )

        guard case .success(let success) = response else {
            return XCTFail("Expected assignment success")
        }
        XCTAssertEqual(success.schemaVersion, 1)
        XCTAssertEqual(success.route, "file")
        XCTAssertEqual(success.relativeTarget, "file.md")
        XCTAssertEqual(success.blockID, "new-id")
        XCTAssertEqual(success.task.blockID, "new-id")
        XCTAssertEqual(success.task.text, "Plan the handoff")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture-task-id --route file --task-ref 8:missingidea --block-id new-id --format json")
        )
    }

    func testAssignDependencyTaskIDUsesNotePathAndDecodesReplacement() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.assignDependencyTaskID(
            notePath: "bob.md",
            taskRef: "20:59a5d28a",
            blockID: "grocery-run"
        )

        guard case .success(let success) = response else {
            return XCTFail("Expected dependency assignment success")
        }
        XCTAssertEqual(success.notePath, "bob.md")
        XCTAssertEqual(success.dependencyReplacement, "&bob:grocery-run")
        XCTAssertEqual(success.task.blockID, "grocery-run")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains("argv=capture-task-id --note-path bob.md --task-ref 20:59a5d28a --block-id grocery-run --format json")
        )
    }

    func testCaptureCompleteDecodesDependencyContext() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let ownerless = try await client.captureComplete("&", cursor: 1)
        XCTAssertEqual(ownerless.context, "task_dependency")
        XCTAssertEqual(ownerless.query, "")
        XCTAssertNil(ownerless.owner)
        XCTAssertFalse(ownerless.candidates.isEmpty)
        let idLess = try XCTUnwrap(ownerless.candidates.first { $0.requiresBlockID })
        XCTAssertEqual(idLess.replacement, "")
        XCTAssertFalse(idLess.notePath?.isEmpty ?? true)
        XCTAssertFalse(idLess.blockIDSuggestions.isEmpty)

        let newTask = try await client.captureComplete("Buy Groceries! &", cursor: 16)
        XCTAssertEqual(newTask.context, "task_dependency")
        XCTAssertEqual(newTask.owner?.kind, "new_task")
    }

    func testAssignCaptureTaskIDDecodesJSONFailureOnNonZeroExit() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"block ID ^duplicate-id already exists in file.md"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )

        let response = try await client.assignCaptureTaskID(
            route: "file",
            taskRef: "8:missingidea",
            blockID: "duplicate-id"
        )

        guard case .failure(let failure) = response else {
            return XCTFail("Expected assignment failure")
        }
        XCTAssertEqual(failure.error, "block ID ^duplicate-id already exists in file.md")
    }

    func testPomodoroThemesUsesBobQueryAndDecodesRecentHueMetadata() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_STDOUT": #"{"schema_version":1,"themes":[{"key":"books","name":"BOOKS","hue":"aqua","hue_source":"area","hidden":false,"last_used":"2026-10-21","days_used":3}]}"#,
            ]
        )

        let response = try await client.pomodoroThemes(query: "BOOK", limit: 12)

        XCTAssertEqual(response.schemaVersion, 1)
        XCTAssertEqual(response.themes.map(\.name), ["BOOKS"])
        XCTAssertEqual(response.themes.first?.hue, .aqua)
        XCTAssertEqual(response.themes.first?.lastUsed, "2026-10-21")
        XCTAssertEqual(response.themes.first?.daysUsed, 3)
        XCTAssertNil(response.configuredThemes)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=themes list --format json --limit 12 --query BOOK"))
    }

    func testPomodoroThemesDecodesConfiguredThemesCatalog() async throws {
        let stdout = """
            {"schema_version":1,"themes":[\
            {"key":"build","name":"BUILD","hue":"yellow","hue_source":"config","hidden":false,"configured":true},\
            {"key":"snack","name":"SNACK","hue":null,"hue_source":"unconfigured","hidden":false,"configured":false}\
            ],"configured_themes":[\
            {"key":"build","name":"BUILD","color":"yellow"},\
            {"key":"plan","name":"PLAN","color":null}\
            ]}
            """
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": stdout,
            ]
        )

        let response = try await client.pomodoroThemes(query: "", limit: 12)

        XCTAssertEqual(response.themes.map(\.name), ["BUILD", "SNACK"])
        XCTAssertEqual(response.themes.map(\.configured), [true, false])
        XCTAssertEqual(response.configuredThemes?.map(\.key), ["build", "plan"])
        XCTAssertNil(response.configuredThemes?.last?.color)
    }

    func testSetPomodoroThemeHiddenWritesThroughBobWithClientIdentity() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        try await client.setPomodoroThemeHidden("BOOKS", hidden: true)
        try await client.setPomodoroThemeHidden("BOOKS", hidden: false)

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=themes hide BOOKS --via bob-mac-capture --format json"))
        XCTAssertTrue(record.contains("argv=themes unhide BOOKS --via bob-mac-capture --format json"))
    }

    func testAssignPomodoroNameRunsDedicatedCommandAndDecodesSuccess() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.assignPomodoroName(
            ref: "38:0b1c2d3e",
            name: "DEEP WORK"
        )

        guard case .success(let success) = response else {
            return XCTFail("Expected pomodoro name success")
        }
        XCTAssertEqual(success.schemaVersion, 1)
        XCTAssertEqual(success.name, "DEEP WORK")
        XCTAssertEqual(success.slug, "deep-work")
        XCTAssertEqual(success.relativeDayFile, "2026/20260828.md")
        XCTAssertEqual(success.pomodoro.name, "DEEP WORK")
        XCTAssertTrue(success.warnings.isEmpty)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-pomodoro-name --pomodoro-ref 38:0b1c2d3e --name DEEP WORK --format json"
            )
        )
    }

    func testAssignPomodoroNameDecodesThemeNotConfiguredWarnings() async throws {
        let stdout = """
            {"ok":true,"schema_version":1,"dry_run":false,\
            "day_file":"/tmp/bob/2026/20260828.md","relative_day_file":"2026/20260828.md",\
            "name":"SNACK","slug":"snack","line":38,"ref":"38:0b1c2d3e",\
            "pomodoro":{"ref":"38:0b1c2d3e","line":38,"state":"open","status_symbol":" ",\
            "name":"SNACK","slug":"snack","selectable":true,"time_range":null,\
            "placeholder":true,"is_current":false,"child_count":0},\
            "warnings":[{"code":"theme_not_configured","label":"SNACK",\
            "message":"SNACK isn't one of your configured themes"}]}
            """
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": stdout,
            ]
        )

        let response = try await client.assignPomodoroName(
            ref: "38:0b1c2d3e",
            name: "SNACK"
        )

        guard case .success(let success) = response else {
            return XCTFail("Expected pomodoro name success")
        }
        XCTAssertEqual(success.name, "SNACK")
        XCTAssertEqual(success.warnings.count, 1)
        XCTAssertTrue(success.warnings[0].isThemeNotConfigured)
        XCTAssertEqual(
            success.warnings[0].message,
            "SNACK isn't one of your configured themes"
        )
    }

    func testAssignPomodoroNameDecodesJSONFailureOnNonZeroExit() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"Pomodoro 38:0b1c2d3e already has a selectable name"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )

        let response = try await client.assignPomodoroName(
            ref: "38:0b1c2d3e",
            name: "DEEP WORK"
        )

        guard case .failure(let failure) = response else {
            return XCTFail("Expected pomodoro name failure")
        }
        XCTAssertEqual(failure.error, "Pomodoro 38:0b1c2d3e already has a selectable name")
    }

    func testCaptureCompletePomodoroNameContextDecodesNamedAndNameableRows() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "Fix startup @sase:some-id#"

        let response = try await client.captureComplete(draft, cursor: draft.utf8.count)

        XCTAssertEqual(response.context, "pomodoro_name")
        XCTAssertEqual(response.replacement, CaptureRange(start: 26, end: 26))
        XCTAssertEqual(response.candidates.count, 2)
        XCTAssertEqual(response.candidates[0].replacement, "memory")
        XCTAssertEqual(response.candidates[0].name, "MEMORY")
        XCTAssertFalse(response.candidates[0].requiresName)
        XCTAssertFalse(response.candidates[0].createsPomodoro)
        XCTAssertTrue(response.candidates[0].isCurrent)
        XCTAssertEqual(response.candidates[0].matchCount, 2)
        XCTAssertEqual(response.candidates[1].replacement, "")
        XCTAssertTrue(response.candidates[1].requiresName)
        XCTAssertFalse(response.candidates[1].createsPomodoro)
        XCTAssertTrue(response.candidates[1].placeholder)
        XCTAssertEqual(response.candidates[1].taskRef, "38:0b1c2d3e")
    }

    func testCaptureCompleteKeepsNameReplacementBeforeStartSuffix() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = "Do work @sase:outline#dee=-2"

        // A cursor on the `=` boundary completes the name; the range ends before
        // `=`, so accepting the candidate leaves `=-2` in place.
        let boundary = try await client.captureComplete(draft, cursor: 25)

        XCTAssertEqual(boundary.context, "pomodoro_name")
        XCTAssertEqual(boundary.replacement, CaptureRange(start: 22, end: 25))
        XCTAssertEqual(boundary.candidates.first?.replacement, "deep")

        // A cursor inside the suffix offers no completion at all.
        let inside = try await client.captureComplete(draft, cursor: 27)

        XCTAssertNil(inside.context)
        XCTAssertTrue(inside.candidates.isEmpty)
    }

    func testLivePreviewDefaultsToNoClipAndPrioritySeed() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureLivePreview("buy milk % $1", priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertTrue(success.dryRun)
        XCTAssertEqual(success.taskLine, "- [ ] #task captured [created::2026-08-14]")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- buy milk % $1"))
        XCTAssertTrue(record.contains("BOB_PRIORITY_ROLL_SEED=fixed"))
    }

    func testLivePreviewOmitsNoClipOnlyWithClipEvidence() async throws {
        func recordURL() -> URL {
            FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
        }
        func client(recording record: URL) throws -> BobProcessClient {
            BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": record.path,
                ]
            )
        }

        let guarded = recordURL()
        _ = try await client(recording: guarded)
            .captureLivePreview("jot idea", priorityRollSeed: "fixed")
        let guardedRecord = try String(contentsOf: guarded)
        XCTAssertTrue(
            guardedRecord.contains("argv=capture --dry-run --no-clip --format json -- jot idea"))

        let reading = recordURL()
        _ = try await client(recording: reading)
            .captureLivePreview("jot idea %c", priorityRollSeed: "fixed", readClipboard: true)
        let readingRecord = try String(contentsOf: reading)
        XCTAssertTrue(
            readingRecord.contains("argv=capture --dry-run --format json -- jot idea %c"))
        XCTAssertFalse(readingRecord.contains("--no-clip"))

        // The evidence-sensitive precondition accepts both shapes above
        // (it traps on a read without evidence, which no test invokes).
        BobProcessClient.preconditionLivePreviewArguments(
            ["capture", "--dry-run", "--no-clip", "--format", "json", "--", "jot idea"],
            clipAuthorized: false
        )
        BobProcessClient.preconditionLivePreviewArguments(
            ["capture", "--dry-run", "--format", "json", "--", "jot idea %c"],
            clipAuthorized: true
        )
    }

    func testPercentListenReferencePassesUnchangedToNoClipPreview() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "https://example.com/post %l"

        let response = try await client.captureLivePreview(draft, priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected Bob's listen-reference preview")
        }
        XCTAssertEqual(success.kind, "ref")
        XCTAssertTrue(success.ref?.listen ?? false)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture").count - 1, 1)
    }

    func testPercentListenReferenceWithFileUnderRouteSubmitsAsOneDraft() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "https://example.com/post %l @mac_inbox"

        let response = try await client.capture(draft, dryRun: false, readClipboard: true)

        guard case .success(let success) = response else {
            return XCTFail("Expected Bob's routed listen-reference result")
        }
        XCTAssertEqual(success.kind, "ref")
        XCTAssertTrue(success.ref?.listen ?? false)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --format json -- \(draft)"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture").count - 1, 1)
    }

    func testCaptureAddsExpectedPastWindowsOnlyWhenProvided() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"test refusal","code":"test"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )

        let guarded = try await client.capture(
            "x=2~1!",
            dryRun: false,
            readClipboard: false,
            expectPastWindows: "0830-0840,0840-0855"
        )
        guard case .failure = guarded else {
            return XCTFail("Expected the fake Bob refusal")
        }
        let unguarded = try await client.capture("x=2~1!", dryRun: false, readClipboard: false)
        guard case .failure = unguarded else {
            return XCTFail("Expected the fake Bob refusal")
        }

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --no-clip --expect-past-windows 0830-0840,0840-0855 -- x=2~1!"
            )
        )
        XCTAssertTrue(record.contains("argv=capture --format json --no-clip -- x=2~1!"))
        XCTAssertEqual(record.components(separatedBy: "--expect-past-windows").count - 1, 1)
    }

    func testCaptureAddsExpectedClipDigestOnlyWhenWellFormed() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"test refusal","code":"test"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )
        let digest = "9d89b7c4f41b58fa0a24e8d3a8a4b3fa5ef2fb872800752b9096d16c69a0c431"

        _ = try await client.capture("jot idea %c", expectClipSHA256: digest)
        _ = try await client.capture("jot idea %c")
        _ = try await client.capture("jot idea %c", expectClipSHA256: "--dry-run")

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --expect-clip-sha256 \(digest) -- jot idea %c"),
            record)
        XCTAssertTrue(record.contains("argv=capture --format json -- jot idea %c"), record)
        XCTAssertEqual(
            record.components(separatedBy: "--expect-clip-sha256").count - 1, 1,
            "a missing or malformed digest never reaches argv")
        XCTAssertFalse(record.contains("--dry-run"), record)
    }

    func testWildcardCloseDraftPassesUnchangedToPreviewAndSubmit() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let preview = try await client.captureLivePreview("x*", priorityRollSeed: "fixed")
        guard case .success(let previewSuccess) = preview else {
            return XCTFail("Expected a successful wildcard preview response")
        }
        XCTAssertTrue(previewSuccess.dryRun)
        XCTAssertEqual(previewSuccess.text, "x*")
        XCTAssertTrue(previewSuccess.pomodoroClose?.parkAll == true)

        let submitted = try await client.capture("x*", dryRun: false, readClipboard: false)
        guard case .success(let submittedSuccess) = submitted else {
            return XCTFail("Expected a successful wildcard submission response")
        }
        XCTAssertFalse(submittedSuccess.dryRun)
        XCTAssertEqual(submittedSuccess.text, "x*")
        XCTAssertTrue(submittedSuccess.pomodoroClose?.parkAll == true)

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- x*"))
        XCTAssertTrue(record.contains("argv=capture --format json --no-clip -- x*"))
        XCTAssertFalse(record.contains("--expect-past-windows"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture").count - 1, 2)
    }

    func testLivePreviewDecodesPomodoroStartFromDryRunJSON() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureLivePreview(
            "Write outline @sase:outline=3",
            priorityRollSeed: "fixed"
        )

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertTrue(success.dryRun)
        XCTAssertEqual(
            success.pomodoroStart?.start,
            "0930"
        )
        XCTAssertEqual(success.pomodoroStart?.end, "0945")
        XCTAssertEqual(success.pomodoroStart?.durationMinutes, 15)
        XCTAssertEqual(
            CapturePomodoroStartPresentation(capture: success)?.sessionText,
            "0930-0945 (15m)"
        )
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- Write outline @sase:outline=3"))
    }

    func testLivePreviewSurfacesStartConflictAsActionableFailure() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureLivePreview(
            "Busy work @sase:outline=3",
            priorityRollSeed: "fixed"
        )

        guard case .failure(let failure) = response else {
            return XCTFail("Expected a failed live preview response")
        }
        XCTAssertEqual(failure.error, "finish the current Pomodoro first")
    }

    func testLivePreviewDecodesPomodoroAdjustFromDryRunJSON() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureLivePreview("+5", priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertTrue(success.dryRun)
        XCTAssertEqual(success.kind, "pomodoro_adjust")
        XCTAssertEqual(success.pomodoroAdjust?.beforeStart, "0900")
        XCTAssertEqual(success.pomodoroAdjust?.afterEnd, "0955")
        XCTAssertEqual(success.pomodoroAdjust?.deltaMinutes, 25)
        XCTAssertEqual(
            CapturePomodoroAdjustPresentation(capture: success)?.sessionText,
            "0900-0930 (30m) → 0900-0955 (55m), +25m"
        )
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- +5"))
    }

    func testLivePreviewSurfacesInvalidAdjustMagnitudeAsActionableFailure() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureLivePreview("+0", priorityRollSeed: "fixed")

        guard case .failure(let failure) = response else {
            return XCTFail("Expected a failed live preview response")
        }
        XCTAssertTrue(failure.error.contains("Pomodoro adjustment magnitude must be positive"))
    }

    func testLivePreviewDecodesPomodoroShiftFromDryRunJSON() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureLivePreview("++3", priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertTrue(success.dryRun)
        XCTAssertEqual(success.kind, "pomodoro_shift")
        XCTAssertEqual(success.pomodoroShift?.beforeStart, "0900")
        XCTAssertEqual(success.pomodoroShift?.afterStart, "0915")
        XCTAssertEqual(success.pomodoroShift?.afterEnd, "0940")
        XCTAssertEqual(success.pomodoroShift?.deltaMinutes, 15)
        XCTAssertEqual(success.pomodoroShift?.direction, "later")
        XCTAssertEqual(
            CapturePomodoroShiftPresentation(capture: success)?.sessionText,
            "0900-0925 → 0915-0940 (25m), 15m later"
        )
        XCTAssertEqual(
            CapturePomodoroShiftPresentation(capture: success)?.symbolName,
            "chevron.forward.2"
        )
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- ++3"))
    }

    func testLivePreviewDecodesBareShiftDefaultingToOneUnit() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureLivePreview("--", priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertEqual(success.kind, "pomodoro_shift")
        XCTAssertEqual(success.pomodoroShift?.requestedUnits, 1)
        XCTAssertEqual(success.pomodoroShift?.deltaMinutes, -5)
        XCTAssertEqual(
            CapturePomodoroShiftPresentation(capture: success)?.symbolName,
            "chevron.backward.2"
        )
    }

    func testLivePreviewSurfacesInvalidShiftMagnitudeAsActionableFailure() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureLivePreview("++0", priorityRollSeed: "fixed")

        guard case .failure(let failure) = response else {
            return XCTFail("Expected a failed live preview response")
        }
        XCTAssertTrue(failure.error.contains("Pomodoro shift magnitude must be positive"))
    }

    func testLivePreviewDecodesMixedDraftShiftBatchFromOneProcess() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureLivePreview(
            "++3\n\nTest note",
            priorityRollSeed: "fixed"
        )

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertEqual(success.normalizedCaptures.map(\.kind), ["pomodoro_shift", "task"])
        XCTAssertEqual(success.normalizedCaptures[0].pomodoroShift?.deltaMinutes, 15)
        XCTAssertNil(success.normalizedCaptures[1].pomodoroShift)
    }

    func testCaptureParseDecodesPomodoroShiftSpec() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureParse("++3")
        XCTAssertEqual(response.mode, "pomodoro_shift")
        XCTAssertEqual(
            response.pomodoroShift,
            PomodoroShiftSpec(raw: "++3", later: true, units: 3)
        )
        XCTAssertEqual(response.spans.map(\.kind), ["pomodoro_shift"])
    }

    func testCaptureCompleteOffersNoCandidatesForShift() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureComplete("++3", cursor: 3)

        XCTAssertNil(response.context)
        XCTAssertTrue(response.candidates.isEmpty)
    }

    func testLivePreviewDecodesWholeItemStartFromDryRunJSON() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureLivePreview("=", priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertTrue(success.dryRun)
        XCTAssertEqual(success.kind, "pomodoro_start")
        XCTAssertEqual(success.placement, "started")
        XCTAssertEqual(success.pomodoroStart?.pomodoroName, "CAPTURE")
        XCTAssertEqual(success.pomodoroStart?.pomodoroLine, 4)
        XCTAssertEqual(success.pomodoroStart?.createdPomodoro, false)
        let tasks = try XCTUnwrap(success.pomodoroStart?.tasks)
        XCTAssertEqual(tasks.count, 4)
        XCTAssertEqual(tasks.first?.blockID, "capture-stop")
        XCTAssertEqual(tasks.first?.statusSymbol, "/")
        XCTAssertEqual(tasks.last?.resolved, false)
        XCTAssertEqual(
            tasks.last?.warning,
            "bob.md has no task with block ID ^gone"
        )
        let presentation = try XCTUnwrap(CapturePomodoroStartPresentation(capture: success))
        XCTAssertEqual(presentation.title, "Start CAPTURE")
        XCTAssertEqual(presentation.sessionText, "0945-1010 (25m)")
        XCTAssertEqual(presentation.taskRows.count, 4)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- ="))
    }

    func testLivePreviewDecodesTimedStartWithOffsetUnits() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureLivePreview("=-2", priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertEqual(success.kind, "pomodoro_start")
        XCTAssertEqual(success.pomodoroStart?.start, "0935")
        XCTAssertEqual(success.pomodoroStart?.end, "1000")
        XCTAssertEqual(success.pomodoroStart?.offsetUnits, 2)
    }

    func testLivePreviewDecodesCountedRestartOverride() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureLivePreview("=3", priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertEqual(success.kind, "pomodoro_start")
        XCTAssertEqual(success.pomodoroStart?.overrideOutcome?.action, "restart")
        XCTAssertEqual(success.pomodoroStart?.pomodoroName, "CAPTURE")
        XCTAssertEqual(success.pomodoroStart?.overrideOutcome?.closeFirst, "x =3")
        let presentation = try XCTUnwrap(CapturePomodoroStartPresentation(capture: success))
        XCTAssertEqual(presentation.variant, .restart)
        XCTAssertEqual(presentation.title, "Restart CAPTURE")
        XCTAssertTrue(presentation.isOverride)
    }

    func testLivePreviewDecodesStartSwitchBatchFromOneProcess() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureLivePreview(
            "x\n\n=",
            priorityRollSeed: "fixed"
        )

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertEqual(success.normalizedCaptures.map(\.kind), ["pomodoro_close", "pomodoro_start"])
        XCTAssertNotNil(success.normalizedCaptures[0].pomodoroClose)
        let started = success.normalizedCaptures[1]
        XCTAssertEqual(started.placement, "started")
        XCTAssertEqual(started.pomodoroStart?.tasks?.count, 1)
        XCTAssertEqual(started.pomodoroStart?.tasks?.first?.blockID, "capture-stop")
    }

    func testCaptureParseDecodesWholeItemStart() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let bare = try await client.captureParse("=")
        XCTAssertEqual(bare.mode, "pomodoro_start")
        XCTAssertEqual(
            bare.pomodoroStart,
            PomodoroStartSpec(raw: "", durationUnits: 5, offsetUnits: 0)
        )
        XCTAssertEqual(bare.spans.map(\.kind), ["pomodoro_start"])

        let counted = try await client.captureParse("=3")
        XCTAssertEqual(counted.mode, "pomodoro_start")
        XCTAssertEqual(
            counted.pomodoroStart,
            PomodoroStartSpec(raw: "3", durationUnits: 3, offsetUnits: 0)
        )

        let nearMiss = try await client.captureParse("=3 more")
        XCTAssertEqual(nearMiss.mode, "pomodoro_start")
        XCTAssertNil(nearMiss.pomodoroStart)
        XCTAssertEqual(nearMiss.diagnostics.first?.code, "invalid_pomodoro_start")
    }

    func testCaptureCompleteStartNameContextDecodesRowsAndNextUp() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureComplete("=#", cursor: 2)

        XCTAssertEqual(response.context, "pomodoro_start_name")
        XCTAssertEqual(response.replacement, CaptureRange(start: 2, end: 2))
        XCTAssertEqual(response.candidates.count, 4)
        let start = response.candidates[0]
        XCTAssertEqual(start.replacement, "bugs")
        XCTAssertEqual(start.name, "BUGS")
        XCTAssertFalse(start.requiresName)
        XCTAssertFalse(start.createsPomodoro)
        XCTAssertTrue(start.nextUp)
        XCTAssertEqual(start.childCount, 1)
        let again = response.candidates[2]
        XCTAssertEqual(again.replacement, "plan")
        XCTAssertTrue(again.createsPomodoro)
        XCTAssertEqual(again.state, "completed")
        XCTAssertEqual(again.timeRange, "0830-0855")
        XCTAssertFalse(again.nextUp)
        let nameIt = response.candidates[3]
        XCTAssertTrue(nameIt.requiresName)
        XCTAssertEqual(nameIt.replacement, "")
        XCTAssertFalse(nameIt.nextUp)
    }

    func testCaptureCompleteStartNameRunningVariantTrailsRunningRow() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_POMODORO_RUNNING": "1",
            ]
        )

        let response = try await client.captureComplete("=#", cursor: 2)

        XCTAssertEqual(response.context, "pomodoro_start_name")
        XCTAssertEqual(response.candidates.count, 4)
        XCTAssertEqual(response.overrideInfo?.running?.pomodoroName, "BUGS")
        XCTAssertEqual(response.candidates[0].replacement, "deep-work")
        XCTAssertTrue(response.candidates[0].nextUp)
        let running = response.candidates[3]
        XCTAssertEqual(running.replacement, "bugs")
        XCTAssertFalse(running.requiresName)
        XCTAssertFalse(running.createsPomodoro)
        XCTAssertEqual(running.timeRange, "0840-0905")
        XCTAssertFalse(running.nextUp)
    }

    func testCaptureCompleteStartNameChainDraftScopesToToken() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureComplete("x =de", cursor: 5)

        XCTAssertEqual(response.context, "pomodoro_start_name")
        XCTAssertEqual(response.replacement, CaptureRange(start: 3, end: 5))
        XCTAssertEqual(response.candidates.first?.replacement, "#deep-work")
        var draft = Array("x =de".utf8)
        draft.replaceSubrange(
            response.replacement.start..<response.replacement.end,
            with: try XCTUnwrap(response.candidates.first?.replacement).utf8
        )
        XCTAssertEqual(String(decoding: draft, as: UTF8.self), "x =#deep-work")
    }

    func testNamedStartWhileRunningSwapsInDestination() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_POMODORO_RUNNING": "1",
            ]
        )

        let response = try await client.captureLivePreview("=#deep-work", priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertEqual(success.pomodoroStart?.overrideOutcome?.action, "swap")
        XCTAssertEqual(success.pomodoroStart?.pomodoroName, "DEEP WORK")
        XCTAssertEqual(success.pomodoroStart?.overrideOutcome?.previous?.pomodoroName, "BUGS")
    }

    func testCaptureCompleteOffersNoCandidatesForStart() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        for (draft, cursor) in [("=", 1), ("=3", 2), ("=-2", 3)] {
            let response = try await client.captureComplete(draft, cursor: cursor)
            XCTAssertNil(response.context, draft)
            XCTAssertTrue(response.candidates.isEmpty, draft)
        }
    }

    func testLivePreviewDecodesMixedDraftAdjustBatchFromOneProcess() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureLivePreview(
            "+5\n\njot idea",
            priorityRollSeed: "fixed"
        )

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertEqual(success.normalizedCaptures.map(\.kind), ["pomodoro_adjust", "task"])
        XCTAssertEqual(success.normalizedCaptures[0].pomodoroAdjust?.deltaMinutes, 25)
        XCTAssertNil(success.normalizedCaptures[1].pomodoroAdjust)
    }

    func testLivePreviewDecodesBatchCapturesFromOneProcess() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "First item @Cash\n\nSecond item @notes#Ideas"

        let response = try await client.captureLivePreview(draft, priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertEqual(success.normalizedCaptures.map(\.text), ["First item", "Second item"])
        XCTAssertTrue(success.normalizedCaptures.allSatisfy { $0.dryRun })
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- \(draft)"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture").count - 1, 1)
    }

    func testCaptureSubmitDecodesSuccessResponse() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.capture("Call bank @Cash", dryRun: false, readClipboard: true)

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful capture response")
        }
        XCTAssertFalse(success.dryRun)
        XCTAssertEqual(success.routeLabel, "cash.md")
        XCTAssertEqual(success.target, "/tmp/bob/cash.md")
        XCTAssertEqual(success.placement, "inserted")
    }

    func testCaptureSubmitDecodesAuthoredIdOnlyAndSubBulletModes() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let authored = try await client.capture("Follow up @file^new-id", dryRun: false, readClipboard: true)
        guard case .success(let authoredSuccess) = authored else {
            return XCTFail("Expected authored ID capture success")
        }
        XCTAssertEqual(authoredSuccess.kind, "task")
        XCTAssertEqual(authoredSuccess.blockID, "new-id")
        XCTAssertEqual(authoredSuccess.taskLine, "- [ ] #task Follow up [created::2026-08-14] ^new-id")
        XCTAssertNil(authoredSuccess.dayFile)
        XCTAssertNil(authoredSuccess.blockLink)
        XCTAssertNil(authoredSuccess.pomodoroLinkPlacement)

        let nested = try await client.capture("Add context @file+parent-id", dryRun: false, readClipboard: true)
        guard case .success(let nestedSuccess) = nested else {
            return XCTFail("Expected sub-bullet capture success")
        }
        XCTAssertEqual(nestedSuccess.kind, "sub_bullet")
        XCTAssertEqual(nestedSuccess.blockID, "parent-id")
        XCTAssertEqual(nestedSuccess.parentText, "Parent")

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --format json -- Follow up @file^new-id"))
        XCTAssertTrue(record.contains("argv=capture --format json -- Add context @file+parent-id"))
    }

    func testCaptureSubmitDecodesBatchCapturesFromOneProcess() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "First item @Cash\n\nSecond item @notes#Ideas"

        let response = try await client.capture(draft, dryRun: false, readClipboard: true)

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful capture response")
        }
        XCTAssertEqual(success.normalizedCaptures.map(\.relativeTarget), ["cash.md", "notes.md"])
        XCTAssertEqual(success.normalizedCaptures[1].previewBlockLines, ["- Second item", "  - nested detail"])
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --format json -- \(draft)"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture").count - 1, 1)
    }

    func testCaptureSubmitDecodesSingleClipPayloadAsSuccess() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":true,"dry_run":false,"routed":false,"route":null,"route_label":"","relative_target":"mac_inbox.md","target":"/tmp/tmp.GQUVrOEvrX/vault/mac_inbox.md","text":"test","task_line":"- [ ] #task test [created::2026-07-15]","kind":"task","created":"2026-07-15","scheduled":null,"placement":"created","clip":{"status":"read","mode":"inline","lines":["\t- hello-clip"],"attachments":[],"entries":[]}}"#,
            ]
        )

        let response = try await client.capture("test %", dryRun: false, readClipboard: true)

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful capture response")
        }
        XCTAssertFalse(success.dryRun)
        XCTAssertEqual(success.clip?.mode, "inline")
        XCTAssertEqual(success.clip?.entries, [])
    }

    func testCaptureSubmitDecodesRenderedSubBulletsForMultilineDraft() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = nestedMultilineDraft()

        let response = try await client.capture(draft, dryRun: false, readClipboard: true)

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful capture response")
        }
        XCTAssertEqual(success.taskLine, "- [ ] #task Prepare launch [created::2026-08-14]")
        XCTAssertEqual(success.subBullets, renderedNestedSubBullets())
    }

    func testCaptureSubmitDecodesOrdinaryTaskWithBlockID() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.capture("idea @mac_inbox^new-id", dryRun: false, readClipboard: true)

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful capture response")
        }
        XCTAssertEqual(success.kind, "task")
        XCTAssertEqual(success.blockID, "new-id")
        XCTAssertNil(success.dayFile)
        XCTAssertNil(success.blockLink)
        XCTAssertNil(success.pomodoroLinkPlacement)
        XCTAssertEqual(success.taskLine, "- [ ] #task idea [created::2026-08-14] ^new-id")
    }

    func testLivePreviewDecodesRenderedSubBulletsForMultilineDraft() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let draft = nestedMultilineDraft()

        let response = try await client.captureLivePreview(draft, priorityRollSeed: "fixed")

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful live preview response")
        }
        XCTAssertTrue(success.dryRun)
        XCTAssertEqual(success.subBullets, renderedNestedSubBullets())
    }

    func testCapturePreviewRunsDryRunWithoutSuppressingClipboard() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.capture("Call bank @Cash", dryRun: true, readClipboard: true)

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful preview response")
        }
        XCTAssertTrue(success.dryRun)

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("--dry-run"))
        XCTAssertFalse(record.contains("--no-clip"))
    }

    func testCapturePreviewDecodesBatchCapturesFromOneProcess() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let draft = "First item @Cash\n\nSecond item @notes#Ideas"

        let response = try await client.capture(draft, dryRun: true, readClipboard: true)

        guard case .success(let success) = response else {
            return XCTFail("Expected a successful preview response")
        }
        XCTAssertTrue(success.normalizedCaptures.allSatisfy { $0.dryRun })
        XCTAssertEqual(success.normalizedCaptures.map(\.target), ["/tmp/bob/cash.md", "/tmp/bob/notes.md"])
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --format json --dry-run -- \(draft)"))
        XCTAssertFalse(record.contains("--no-clip"))
        XCTAssertEqual(record.components(separatedBy: "argv=capture").count - 1, 1)
    }

    func testCaptureFailureDecodesActionableErrorDespiteNonZeroExit() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":false,"error":"clipboard command xclip exited with 1"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )

        let response = try await client.capture("private captured text", dryRun: false, readClipboard: true)

        guard case .failure(let failure) = response else {
            return XCTFail("Expected a failed capture response")
        }
        XCTAssertEqual(failure.error, "clipboard command xclip exited with 1")
        XCTAssertFalse(failure.error.contains("private captured text"))
    }

    func testCaptureEmptyStdoutWithNonZeroExitThrowsProcessFailed() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": "",
                "FAKE_BOB_STDERR": "boom",
                "FAKE_BOB_EXIT": "2",
            ]
        )

        do {
            _ = try await client.capture("private captured text", dryRun: false, readClipboard: true)
            XCTFail("Expected processFailed")
        } catch BobClientError.processFailed(_, let exitStatus, let stderr) {
            XCTAssertEqual(exitStatus, 2)
            XCTAssertTrue(stderr.contains("boom"))
        }
    }

    func testCaptureMalformedJSONWithZeroExitProducesMalformedJSONError() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": "{",
            ]
        )

        do {
            _ = try await client.capture("private captured text", dryRun: false, readClipboard: true)
            XCTFail("Expected malformedJSON")
        } catch BobClientError.malformedJSON(_, let exitStatus, _, _) {
            XCTAssertEqual(exitStatus, 0)
        }
    }

    func testMalformedJSONProducesActionableErrorWithoutInputText() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": "{",
            ]
        )

        do {
            _ = try await client.captureParse("private captured text")
            XCTFail("Expected malformed JSON")
        } catch {
            let description = String(describing: error)
            XCTAssertTrue(description.contains("capture-parse"))
            XCTAssertFalse(description.contains("private captured text"))
        }
    }

    func testRefreshKeepsLastGoodTargetCacheOnFailure() async throws {
        let firstClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let failingClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_EXIT": "2",
                "FAKE_BOB_STDERR": "boom",
            ]
        )
        let cache = CaptureTargetsCache()

        let first = await cache.refresh(using: firstClient) { Date(timeIntervalSince1970: 1) }
        let second = await cache.refresh(using: failingClient) { Date(timeIntervalSince1970: 2) }

        XCTAssertEqual(first.targets?.targets.first?.route, "today")
        XCTAssertEqual(second.targets?.targets.first?.route, "today")
        XCTAssertEqual(first.targets?.targets.first?.label, "today.md")
        XCTAssertTrue(second.stale)
        XCTAssertTrue(second.errorDescription?.contains("boom") == true)
    }

    func testRefreshUsesInjectedClockAndPreservesItAcrossFailure() async throws {
        let successClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let failingClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_EXIT": "2",
                "FAKE_BOB_STDERR": "boom",
            ]
        )
        let cache = CaptureTargetsCache()
        let injectedNow = Date(timeIntervalSince1970: 1_700_000_000)

        let success = await cache.refresh(using: successClient) { injectedNow }
        XCTAssertEqual(success.refreshedAt, injectedNow)

        let failure = await cache.refresh(using: failingClient) { Date(timeIntervalSince1970: 0) }
        XCTAssertEqual(
            failure.refreshedAt,
            injectedNow,
            "a failed refresh must keep the last successful refresh's timestamp instead of querying the clock again"
        )
    }

    func testRefreshDefaultsToTheSystemClockWhenNoTimeIsInjected() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let cache = CaptureTargetsCache()
        let before = Date()

        let snapshot = await cache.refresh(using: client)

        let after = Date()
        let refreshedAt = try XCTUnwrap(snapshot.refreshedAt)
        XCTAssertGreaterThanOrEqual(refreshedAt, before)
        XCTAssertLessThanOrEqual(refreshedAt, after)
    }

    func testCancellationTerminatesProcess() async throws {
        let termURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_DELAY_SECONDS": "5",
                "FAKE_BOB_TERM_PATH": termURL.path,
            ]
        )

        let task = Task {
            try await client.captureTargets()
        }
        try await Task.sleep(nanoseconds: 200_000_000)
        task.cancel()

        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline && !FileManager.default.fileExists(atPath: termURL.path) {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: termURL.path))
        _ = try? await boundedValue(task)
    }

    func testTerminationIgnoresProcessThatHasNotLaunched() {
        let process = Process()

        BobProcessClient.terminateIfRunning(process)

        XCTAssertFalse(process.isRunning)
    }

    func testRunTerminatesAndThrowsTimedOutWhenProcessOutlivesTheTimeout() async throws {
        let termURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_DELAY_SECONDS": "5",
                "FAKE_BOB_TERM_PATH": termURL.path,
            ]
        )

        do {
            _ = try await client.run(arguments: ["capture-targets"], lane: "targets", timeout: 0.3)
            XCTFail("Expected a timedOut error")
        } catch BobClientError.timedOut(let command, let seconds) {
            XCTAssertEqual(command.last, "capture-targets")
            XCTAssertEqual(seconds, 0.3)
        }

        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline && !FileManager.default.fileExists(atPath: termURL.path) {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: termURL.path),
            "Expected the timed-out process to be terminated, not left running"
        )
    }

    // The timeout `DispatchWorkItem` and the process's own termination handler race to
    // resume the same continuation on every run here, since the fake process traps
    // SIGTERM and exits almost immediately after the timeout fires. A double-resume
    // would crash the test process with a continuation-misuse trap instead of throwing
    // `timedOut`, so looping guards against a flaky, non-deterministic race.
    func testRepeatedTimeoutRacesResumeTheContinuationExactlyOnce() async throws {
        for iteration in 0..<10 {
            let client = BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_DELAY_SECONDS": "5",
                ]
            )

            do {
                _ = try await client.run(
                    arguments: ["capture-targets"],
                    lane: "race-\(iteration)",
                    timeout: 0.05
                )
                XCTFail("Expected a timedOut error on iteration \(iteration)")
            } catch BobClientError.timedOut {
                // Expected.
            }
        }
    }

    func testRunCompletesNormallyWhenFasterThanTheTimeout() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let result = try await client.run(arguments: ["capture-targets"], lane: "targets", timeout: 5)

        XCTAssertEqual(result.exitStatus, 0)
        XCTAssertFalse(result.stdout.isEmpty)
    }

    func testRunDrainsLargeStdoutAndStderrWithoutDeadlock() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_BULK_STDOUT_BYTES": "1048576",
                "FAKE_BOB_BULK_STDERR_BYTES": "262144",
            ]
        )

        let result = try await client.run(arguments: ["capture-targets"], lane: "bulk", timeout: 5)

        XCTAssertEqual(result.exitStatus, 0)
        XCTAssertEqual(result.stdout.count, 1_048_576)
        XCTAssertEqual(result.stderr.count, 262_144)
    }

    func testCaptureCompleteDecodesVaultSizedTaskLinkResponse() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_TASK_LINK_ROWS": "600",
            ]
        )

        let response = try await client.captureComplete(":", cursor: 1)

        XCTAssertEqual(response.context, "task_link")
        XCTAssertEqual(response.candidates.count, 600)
        XCTAssertEqual(response.replacement, CaptureRange(start: 0, end: 1))
    }

    func testCaptureCompleteDecodesVaultAndScopedParentTaskPickers() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let vault = try await client.captureComplete("+", cursor: 1)
        XCTAssertEqual(vault.context, "task_parent")
        XCTAssertEqual(vault.query, "")
        XCTAssertEqual(vault.picker?.kind, "parent_task")
        XCTAssertEqual(vault.picker?.scope, "vault")
        XCTAssertEqual(vault.picker?.actionContinuationKeys.last, "+")
        XCTAssertEqual(vault.candidates.first?.replacement, "@sase+deep-fix")
        XCTAssertFalse(vault.candidates.contains { $0.pullsForward })

        let prose = try await client.captureComplete("Called the bank +", cursor: 16)
        XCTAssertEqual(prose.context, "task_parent")
        XCTAssertEqual(prose.picker?.actionContinuationKeys, [])
        XCTAssertEqual(prose.replacement, CaptureRange(start: 16, end: 17))

        let scoped = try await client.captureComplete("@cash+", cursor: 6)
        XCTAssertEqual(scoped.context, "task")
        XCTAssertEqual(scoped.picker?.scope, "note")
        XCTAssertEqual(scoped.picker?.noteTarget, "cash.md")
        XCTAssertEqual(scoped.candidates.first?.replacement, "goog-exit")

        let older = try await client.captureComplete("@file+", cursor: 6)
        XCTAssertEqual(older.context, "task")
        XCTAssertNil(older.picker)

        let routedPlus = try await client.captureComplete("Call bank @cash+", cursor: 16)
        XCTAssertEqual(routedPlus.context, "task")
        XCTAssertNil(routedPlus.picker)

        let commaClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_PARENT_TASK_COMMA": "1",
            ]
        )
        let routedComma = try await commaClient.captureComplete("Call bank @cash+", cursor: 16)
        XCTAssertEqual(routedComma.context, "task")
        XCTAssertEqual(routedComma.picker?.kind, "parent_task")
        XCTAssertEqual(routedComma.picker?.scope, "note")
        XCTAssertEqual(routedComma.picker?.scopeToken, "@cash+")
        XCTAssertEqual(routedComma.picker?.continuation, " +")
    }

    func testCaptureParseLonePlusStaysAdjustmentAndProseNeedsParent() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let lone = try await client.captureParse("+")
        XCTAssertEqual(lone.mode, "pomodoro_adjust")
        XCTAssertEqual(lone.needs, [])
        XCTAssertEqual(lone.pomodoroAdjust?.units, 1)

        let prose = try await client.captureParse("Called the bank +")
        XCTAssertEqual(prose.mode, "incomplete")
        XCTAssertEqual(prose.needs, ["task_parent"])

        let later = try await client.captureParse("First item\n\nCalled the bank +")
        XCTAssertEqual(later.needs, [])
        XCTAssertEqual(later.items.last?.needs, ["task_parent"])

        let plusTwo = try await client.captureParse("+2")
        XCTAssertEqual(plusTwo.mode, "pomodoro_adjust")
        XCTAssertEqual(plusTwo.needs, [])
        XCTAssertEqual(plusTwo.pomodoroAdjust?.units, 2)
    }

    func testCaptureParseAliasLaneDraftsAdvertiseCompletionNeeds() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let newID = try await client.captureParse("@file^")
        XCTAssertEqual(newID.needs, ["block_id"])
        XCTAssertEqual(newID.spans.map(\.kind), ["task_block_id_route", "interactive_placeholder"])

        let move = try await client.captureParse("@cash^goog-exit@\n- ^")
        XCTAssertEqual(move.needs, ["project_task_move"])

        let moveLink = try await client.captureParse("@cash:goog-exit@\n- :")
        XCTAssertEqual(moveLink.needs, ["project_task_move"])

        let nextParent = try await client.captureParse("@cash+goog-exit +")
        XCTAssertEqual(nextParent.needs, ["task_parent"])

        let partialRoute = try await client.captureParse("Call bank @ca")
        XCTAssertEqual(partialRoute.spans.map(\.kind), ["route"])
        XCTAssertEqual(partialRoute.route, "ca")

        let exactRoute = try await client.captureParse("Call bank @cash")
        XCTAssertEqual(exactRoute.spans.map(\.kind), ["route"])
        XCTAssertEqual(exactRoute.route, "cash")
    }

    // MARK: decodeReport

    func testDecodeReportReturnsValueOnExitZero() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"schema_version":1,"name":"scan"}"#,
            ]
        )

        let report: DecodeReportStub = try await client.decodeReport(
            arguments: ["ref", "scan", "-w", "-f", "json"],
            expectedSchema: 1
        )

        XCTAssertEqual(report.name, "scan")
    }

    func testDecodeReportReturnsReportOnNonZeroExit() async throws {
        // A non-zero exit whose stdout holds a valid envelope is a
        // report, not a transport failure.
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"schema_version":1,"name":"partial"}"#,
                "FAKE_BOB_EXIT": "1",
            ]
        )

        let report: DecodeReportStub = try await client.decodeReport(
            arguments: ["ref", "scan", "-w", "-f", "json"],
            expectedSchema: 1
        )

        XCTAssertEqual(report.name, "partial")
    }

    func testDecodeReportNonJSONWithNonZeroExitThrowsProcessFailed() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": "not json",
                "FAKE_BOB_STDERR": "scan exploded",
                "FAKE_BOB_EXIT": "1",
            ]
        )

        do {
            let _: DecodeReportStub = try await client.decodeReport(
                arguments: ["ref", "scan", "-w", "-f", "json"],
                expectedSchema: 1
            )
            XCTFail("Expected processFailed")
        } catch BobClientError.processFailed(_, let exitStatus, let stderr) {
            XCTAssertEqual(exitStatus, 1)
            XCTAssertTrue(stderr.contains("scan exploded"))
        }
    }

    func testDecodeReportEmptyStdoutWithExitTwoThrowsProcessFailed() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": "",
                "FAKE_BOB_STDERR": "usage error",
                "FAKE_BOB_EXIT": "2",
            ]
        )

        do {
            let _: DecodeReportStub = try await client.decodeReport(
                arguments: ["ref", "scan", "-w", "-f", "json"],
                expectedSchema: 1
            )
            XCTFail("Expected processFailed")
        } catch BobClientError.processFailed(_, let exitStatus, _) {
            XCTAssertEqual(exitStatus, 2)
        }
    }

    func testDecodeReportEmptyStdoutWithZeroExitThrowsEmptyStdout() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": " ",
            ]
        )

        do {
            let _: DecodeReportStub = try await client.decodeReport(
                arguments: ["ref", "scan", "-w", "-f", "json"],
                expectedSchema: 1
            )
            XCTFail("Expected emptyStdout")
        } catch BobClientError.emptyStdout(_, let exitStatus, _) {
            XCTAssertEqual(exitStatus, 0)
        }
    }

    func testDecodeReportGarbageWithZeroExitThrowsMalformedJSON() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": "{",
            ]
        )

        do {
            let _: DecodeReportStub = try await client.decodeReport(
                arguments: ["ref", "scan", "-w", "-f", "json"],
                expectedSchema: 1
            )
            XCTFail("Expected malformedJSON")
        } catch BobClientError.malformedJSON(_, let exitStatus, _, _) {
            XCTAssertEqual(exitStatus, 0)
        }
    }

    func testDecodeReportSchemaMismatchThrows() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"schema_version":2,"name":"future"}"#,
            ]
        )

        do {
            let _: DecodeReportStub = try await client.decodeReport(
                arguments: ["ref", "scan", "-w", "-f", "json"],
                expectedSchema: 1
            )
            XCTFail("Expected schemaMismatch")
        } catch BobClientError.schemaMismatch(_, let expected, let actual) {
            XCTAssertEqual(expected, 1)
            XCTAssertEqual(actual, 2)
        }
    }

    func testCaptureAgendaRecordsArgvAndDecodesSnapshot() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let fetch = try await client.captureAgenda()

        guard case .changed(let snapshot, let bytes) = fetch else {
            XCTFail("Expected changed fetch")
            return
        }
        XCTAssertFalse(bytes.isEmpty)
        XCTAssertEqual(snapshot.date, "2026-08-28")
        XCTAssertEqual(snapshot.pomodoros.map(\.role), [.current, .next, .later, .later])
        XCTAssertEqual(snapshot.currentTaskLinkCount, 3)
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-pomodoros --format json --tasks"))
    }

    func testCaptureAgendaIdenticalBytesReturnsUnchanged() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_AGENDA_FIXTURE": "agenda-heavy.json",
            ]
        )

        let first = try await client.captureAgenda()
        guard case .changed(let snapshot, let bytes) = first else {
            XCTFail("Expected changed fetch")
            return
        }
        XCTAssertEqual(snapshot.pomodoros.count, 25)

        let second = try await client.captureAgenda(previous: bytes)
        XCTAssertEqual(second, .unchanged)

        let third = try await client.captureAgenda(previous: Data("stale".utf8))
        guard case .changed(let again, _) = third else {
            XCTFail("Expected changed fetch for stale bytes")
            return
        }
        XCTAssertEqual(again, snapshot)
    }

    func testCaptureAgendaWithoutTasksFlagServesLegacyPayload() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_POMODOROS_FIXTURE": "pomodoros-current-3.json",
            ]
        )

        let response = try await client.capturePomodoros()
        XCTAssertEqual(response.currentTaskLinkCount, 3)
    }

    func testCapturePomodorosRecordsArgvWithoutAllByDefault() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_POMODOROS_FIXTURE": "pomodoros-current-3.json",
            ]
        )

        _ = try await client.capturePomodoros()

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.split(whereSeparator: \.isNewline).contains {
                $0 == "argv=capture-pomodoros --format json"
            }
        )
    }

    func testCapturePomodorosIncludeCompletedRecordsAllFlag() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_POMODOROS_FIXTURE": "pomodoros-current-3.json",
            ]
        )

        _ = try await client.capturePomodoros(includeCompleted: true)

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.split(whereSeparator: \.isNewline).contains {
                $0 == "argv=capture-pomodoros --format json --all"
            }
        )
    }

    func testCaptureAgendaUnsupportedOptionMapsOldBob() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_AGENDA_UNSUPPORTED": "1",
            ]
        )

        do {
            _ = try await client.captureAgenda()
            XCTFail("Expected unsupportedOption")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--tasks")
        } catch {
            XCTFail("Expected unsupportedOption, got \(error)")
        }
    }

    func testCaptureAgendaFailureThrowsProcessFailed() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_AGENDA_FAIL": "1",
            ]
        )

        do {
            _ = try await client.captureAgenda()
            XCTFail("Expected processFailed")
        } catch BobClientError.processFailed(_, let exitStatus, _) {
            XCTAssertEqual(exitStatus, 1)
        } catch {
            XCTFail("Expected processFailed, got \(error)")
        }
    }

    func testSnoozeWakeUsesExactArgvAndDecodesOnlySchedulerFields() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_SNOOZE_WAKE_JSON": #"{"schema_version":1,"status":"woke","date":"2026-08-28","now":"09:00","woken":[{"title":"ignored"}],"pending":2,"next_wake_at":"2026-08-28T15:30:00-04:00","notification":{"future":true},"future_field":true}"#,
            ]
        )

        let response = try await client.snoozeWake()

        XCTAssertEqual(response.status, .woke)
        XCTAssertEqual(response.nextWakeAt, "2026-08-28T15:30:00-04:00")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=snooze wake -q -f json"))
    }

    func testSnoozeWakeAcceptsDeferredAndSkippedSettlements() async throws {
        for status in ["deferred", "skipped"] {
            let client = BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_SNOOZE_WAKE_JSON": #"{"schema_version":1,"status":"\#(status)","next_wake_at":null}"#,
                ]
            )

            let response = try await client.snoozeWake()

            XCTAssertEqual(response.status, status == "deferred" ? .deferred : .skipped)
        }
    }

    func testSnoozeWakeOldBobRejectionIsPreciseAndCached() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_SNOOZE_WAKE_UNSUPPORTED": "1",
            ]
        )

        for _ in 0..<2 {
            do {
                _ = try await client.snoozeWake()
                XCTFail("Expected unsupported snooze wake")
            } catch BobClientError.unsupportedCommand(let command) {
                XCTAssertEqual(command, "snooze wake")
            }
        }

        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=snooze wake").count - 1, 1)
        XCTAssertFalse(
            BobProcessClient.isUnsupportedSnoozeWakeFailure(
                exitStatus: 1,
                stderr: "error: unrecognized subcommand 'wake'"
            )
        )
        XCTAssertFalse(
            BobProcessClient.isUnsupportedSnoozeWakeFailure(
                exitStatus: 2,
                stderr: "snooze wake failed because the vault is read-only"
            )
        )
    }

    func testSnoozeWakeUnsupportedVerdictPinnedToLaunchingExecutable() async throws {
        // A rejection from the old executable must not disable its
        // replacement: the verdict pins to the identity captured at
        // launch, so a mid-flight replacement still attempts its write.
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_SNOOZE_WAKE_UNSUPPORTED": "1",
            ]
        )
        var reads = 0
        client.identityTokenProvider = {
            reads += 1
            return reads == 1 ? "old-executable" : "new-executable"
        }
        do {
            _ = try await client.snoozeWake()
            XCTFail("Expected unsupported snooze wake")
        } catch BobClientError.unsupportedCommand(let command) {
            XCTAssertEqual(command, "snooze wake")
        }

        client.identityTokenProvider = { "new-executable" }
        do {
            _ = try await client.snoozeWake()
            XCTFail("Expected unsupported snooze wake")
        } catch BobClientError.unsupportedCommand {
            // Expected: the replacement launches and records its own
            // verdict instead of inheriting the old executable's.
        }
        let record = try String(contentsOf: recordURL)
        XCTAssertEqual(record.components(separatedBy: "argv=snooze wake").count - 1, 2)
    }

    func testSnoozeWakeRejectsSchemaMismatchAndMalformedOutput() async throws {
        let mismatch = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"schema_version":2,"status":"woke"}"#,
            ]
        )
        do {
            _ = try await mismatch.snoozeWake()
            XCTFail("Expected schema mismatch")
        } catch BobClientError.schemaMismatch(_, let expected, let actual) {
            XCTAssertEqual(expected, 1)
            XCTAssertEqual(actual, 2)
        }

        let malformed = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": "{",
            ]
        )
        do {
            _ = try await malformed.snoozeWake()
            XCTFail("Expected malformed JSON")
        } catch BobClientError.malformedJSON {
            // Expected.
        }
    }

    func testSnoozeWakeLaneDoesNotCancelAgendaOrCaptureReads() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_DELAY_SECONDS": "0.2",
                "FAKE_BOB_AGENDA_FIXTURE": "agenda-snoozed.json",
            ]
        )

        async let wake = client.snoozeWake()
        async let agenda = client.captureAgenda()
        async let parse = client.captureParse("Call bank")
        let (wakeResult, agendaResult, parseResult) = try await (wake, agenda, parse)

        XCTAssertEqual(wakeResult.status, .woke)
        guard case .changed = agendaResult else {
            XCTFail("Expected agenda read to complete beside wake")
            return
        }
        XCTAssertEqual(parseResult.body, "Call bank")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=snooze wake -q -f json"))
        XCTAssertTrue(record.contains("argv=capture-pomodoros --format json --tasks"))
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- Call bank"))
    }

    func testCaptureAgendaSchemaMismatchThrows() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_STDOUT": #"{"ok":true,"schema_version":2,"pomodoros":[]}"#,
            ]
        )

        do {
            _ = try await client.captureAgenda()
            XCTFail("Expected schemaMismatch")
        } catch BobClientError.schemaMismatch(_, let expected, let actual) {
            XCTAssertEqual(expected, 1)
            XCTAssertEqual(actual, 2)
        } catch {
            XCTFail("Expected schemaMismatch, got \(error)")
        }
    }

    func testDecodeReportTimeoutPropagates() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_DELAY_SECONDS": "5",
            ]
        )

        do {
            let _: DecodeReportStub = try await client.decodeReport(
                arguments: ["ref", "scan", "-w", "-f", "json"],
                expectedSchema: 1,
                timeout: 0.3
            )
            XCTFail("Expected timedOut")
        } catch BobClientError.timedOut(_, let seconds) {
            XCTAssertEqual(seconds, 0.3)
        }
    }

    func testCaptureCompleteLinksOnlySendsFlagsAndDecodesNoteField() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureComplete(
            "fix [[sas", cursor: 9, linksOnly: true)

        XCTAssertEqual(response.context, "wikilink_note")
        XCTAssertEqual(response.replacement, CaptureRange(start: 6, end: 9))
        XCTAssertEqual(response.candidates.count, 2)
        XCTAssertEqual(response.candidates[0].replacement, "sase]]")
        XCTAssertEqual(response.candidates[0].cursorAfter, 12)
        XCTAssertEqual(response.candidates[0].path, "sase.md")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --links-only --cursor 9 --format json -- fix [[sas")
        )
    }

    func testCaptureCompleteLinksOnlySendsSourceNote() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureComplete(
            "see [[sase#De", cursor: 13, linksOnly: true, sourceNote: "sase.md")

        XCTAssertEqual(response.context, "wikilink_heading")
        XCTAssertEqual(response.replacement, CaptureRange(start: 11, end: 13))
        XCTAssertEqual(response.candidates.first?.heading, "Design")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --links-only --source-note sase.md --cursor 13 --format json -- see [[sase#De")
        )
    }

    func testCaptureCompleteLinksOnlySameNoteNeedsSourceNote() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureComplete(
            "see [[#De", cursor: 9, linksOnly: true)

        XCTAssertNil(response.context)
        XCTAssertTrue(response.candidates.isEmpty)
    }

    func testCaptureCompleteLinksOnlyLeavesGrammarLiteral() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )

        let response = try await client.captureComplete(
            "fix bug @db", cursor: 11, linksOnly: true)

        XCTAssertNil(response.context)
        XCTAssertTrue(response.candidates.isEmpty)
        XCTAssertEqual(response.replacement, CaptureRange(start: 11, end: 11))
    }

    func testCaptureCompleteLinksOnlyUnsupportedOptionMapsOldBob() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_LINKS_ONLY_UNSUPPORTED": "1",
            ]
        )

        XCTAssertFalse(client.linksOnlyKnownUnsupported)
        do {
            _ = try await client.captureComplete(
                "fix [[sas", cursor: 9, linksOnly: true)
            XCTFail("Expected unsupportedOption")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--links-only")
        } catch {
            XCTFail("Expected unsupportedOption, got \(error)")
        }
        // The flag is remembered per executable identity: a second call
        // fails fast without spawning bob again.
        XCTAssertTrue(client.linksOnlyKnownUnsupported)
        do {
            _ = try await client.captureComplete(
                "fix [[sas", cursor: 9, linksOnly: true)
            XCTFail("Expected unsupportedOption")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--links-only")
        } catch {
            XCTFail("Expected unsupportedOption, got \(error)")
        }
    }

    func testCaptureCompleteTaskLinksSendsFlagAndDecodesTaskRows() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        let response = try await client.captureComplete(
            "Superseded by ((api do", cursor: 22, linksOnly: true, taskLinks: true,
            sourceNote: "projects/api.md")

        XCTAssertEqual(response.context, "wikilink_task")
        XCTAssertEqual(response.replacement, CaptureRange(start: 14, end: 22))
        XCTAssertEqual(response.candidates.count, 4)
        XCTAssertEqual(response.candidates[0].replacement, "[[api#^api-docs]]")
        XCTAssertEqual(response.candidates[0].cursorAfter, 31)
        XCTAssertEqual(response.candidates[0].linkTarget, "api")
        XCTAssertTrue(response.candidates[1].requiresBlockID)
        XCTAssertEqual(response.candidates[1].blockIDSuggestions.first, "api-doc-lint")
        XCTAssertEqual(
            response.candidates[2].disabledReason, "archived tasks can't get an id")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture-complete --all-tasks --links-only --task-links --source-note projects/api.md --cursor 22 --format json -- Superseded by ((api do"
            ),
            record
        )
    }

    func testPullInScopesOnlyTaskRequestsAndPreservesSourceAndCursor() async throws {
        let record = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_RECORD_PATH": record.path,
            ])
        for closed in [false, true] {
            let result = try await client.capturePullInLinks(
                "Superseded by ((api do", cursor: 22, sourceNote: "api.md",
                includesClosedTasks: closed)
            XCTAssertTrue(result.supportsTaskScope)
        }
        let note = try await client.capturePullInLinks(
            "fix [[sas", cursor: 9, sourceNote: nil, includesClosedTasks: false)
        XCTAssertFalse(note.supportsTaskScope)
        let calls = try String(contentsOf: record).split(separator: "\n").filter {
            $0.hasPrefix("argv=")
        }
        let prefix = "argv=capture-complete --all-tasks --links-only"
        let task = prefix + " --task-links --source-note api.md"
        let end = " --cursor 22 --format json -- Superseded by ((api do"
        XCTAssertEqual(
            calls.map(String.init),
            [
                task + " --open-first" + end,
                task + " --closed-tasks" + end,
                prefix + " --cursor 9 --format json -- fix [[sas",
            ])
    }

    func testPullInLegacyBobRetriesUnscopedOnceAndRemembersIt() async throws {
        for closed in [false, true] {
            let record = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: record) }
            let flag = closed ? "CLOSED_TASKS" : "OPEN_FIRST"
            let client = BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_RECORD_PATH": record.path,
                    "FAKE_BOB_\(flag)_UNSUPPORTED": "1",
                ])
            for requested in [closed, false] {
                let result = try await client.capturePullInLinks(
                    "Superseded by ((api do", cursor: 22, sourceNote: "api.md",
                    includesClosedTasks: requested)
                XCTAssertFalse(result.supportsTaskScope)
                XCTAssertEqual(result.response.context, "wikilink_task")
            }
            let calls = try String(contentsOf: record).split(separator: "\n").filter {
                $0.hasPrefix("argv=")
            }
            XCTAssertEqual(calls.count, 3)
            XCTAssertTrue(calls.first?.contains(closed ? "--closed-tasks" : "--open-first") == true)
            XCTAssertTrue(calls.dropFirst().allSatisfy {
                $0.contains("--links-only --task-links --source-note api.md --cursor 22")
            })
        }
    }

    func testCaptureCompleteTaskLinksNeedsLinksOnly() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        // `--task-links` only exists beside `--links-only`; a bare
        // completion call never sends it.
        _ = try? await client.captureComplete(
            "x ((api", cursor: 7, linksOnly: false, taskLinks: true)

        let record = try String(contentsOf: recordURL)
        XCTAssertFalse(record.contains("--task-links"), record)
    }

    func testCaptureCompleteTaskLinksUnsupportedOptionMapsOldBobAndKeepsLinks() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_TASK_LINKS_UNSUPPORTED": "1",
            ]
        )

        XCTAssertFalse(client.taskLinksKnownUnsupported)
        do {
            _ = try await client.captureComplete(
                "Superseded by ((api do", cursor: 22, linksOnly: true, taskLinks: true)
            XCTFail("Expected unsupportedOption")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--task-links")
        } catch {
            XCTFail("Expected unsupportedOption, got \(error)")
        }
        // Remembered per executable identity: fail fast, never spawn again,
        // and never poison `--links-only`, so `[[` keeps completing.
        XCTAssertTrue(client.taskLinksKnownUnsupported)
        XCTAssertFalse(client.linksOnlyKnownUnsupported)
        do {
            _ = try await client.captureComplete(
                "Superseded by ((api do", cursor: 22, linksOnly: true, taskLinks: true)
            XCTFail("Expected unsupportedOption")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--task-links")
        } catch {
            XCTFail("Expected unsupportedOption, got \(error)")
        }
        let notes = try await client.captureComplete(
            "fix [[sas", cursor: 9, linksOnly: true)
        XCTAssertEqual(notes.context, "wikilink_note")
    }

    func testCopyTextFlagRequiresPositiveCapabilityProof() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )

        do {
            _ = try await client.capture("task", copyTaskText: true)
            XCTFail("Expected the copy-text capability gate to refuse an unproven flag")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertTrue(option.contains("--copy-text"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordURL.path))
    }

    func testCopyTextFlagIsSentBeforeTheDraftOnlyAfterPreviewProof() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_CAPTURE_TEMPLATE_FIXTURE": "capture-copy-text-supported.json",
            ]
        )

        _ = try await client.captureLivePreview("Task", priorityRollSeed: "fixed")
        XCTAssertTrue(client.copyTextCapabilityKnown)
        let response = try await client.capture(
            "Task", requireInboxRouteChoice: false, copyTaskText: true)

        guard case .success(let success) = response else {
            return XCTFail("Expected Bob's copy-text success")
        }
        XCTAssertEqual(success.copyText?.texts.first?.text, "the ^first task in the ~/bob/day.md file")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture --dry-run --no-clip --format json -- Task"))
        XCTAssertTrue(record.contains("argv=capture --format json --copy-text -- Task"))
    }

    func testTookAnswerRequiresCurrentProofAndKeepsLegacyArgvStable() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_STDOUT": tookCapabilityResponse(),
            ]
        )

        do {
            _ = try await client.capture(
                "!dev:task",
                dryRun: false,
                readClipboard: false,
                tookAnswer: "1"
            )
            XCTFail("A Took answer needs a current Bob capability proof")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "-T/--took")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordURL.path))

        _ = try await client.captureLivePreview("!dev:task", priorityRollSeed: "seed")
        let proof = try XCTUnwrap(client.tookCapabilityProof)

        _ = try await client.capture(
            "!dev:task",
            dryRun: false,
            readClipboard: false,
            expectPastWindows: "1450-1455",
            tookAnswer: "1",
            tookCapabilityProof: proof
        )
        _ = try await client.capture(
            "x=fix !dev:task",
            dryRun: false,
            readClipboard: false,
            expectPastWindows: "0830-0855,1450-1455",
            tookAnswer: "1",
            tookCapabilityProof: proof
        )
        _ = try await client.capture(
            "!dev:task x=fix",
            dryRun: false,
            readClipboard: false,
            expectPastWindows: "1450-1455,0830-0855",
            tookAnswer: "1",
            tookCapabilityProof: proof
        )
        _ = try await client.capture(
            "!dev:task",
            dryRun: true,
            readClipboard: false,
            tookAnswer: "3!",
            tookCapabilityProof: proof
        )
        _ = try await client.capture(
            "!dev:task",
            dryRun: false,
            readClipboard: false,
            tookAnswer: "0",
            tookCapabilityProof: proof
        )
        _ = try await client.capture(
            "x=2~1!",
            dryRun: false,
            readClipboard: false,
            expectPastWindows: "0830-0840,0840-0855"
        )
        _ = try await client.captureLivePreview("buy milk", priorityRollSeed: "seed")

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(
            record.contains(
                "argv=capture --dry-run --no-clip --format json -- !dev:task"),
            record)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --no-clip -T 1 --expect-past-windows 1450-1455 -- !dev:task"
            ),
            record)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --no-clip -T 1 --expect-past-windows "
                    + "0830-0855,1450-1455 -- x=fix !dev:task"
            ),
            record)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --no-clip -T 1 --expect-past-windows "
                    + "1450-1455,0830-0855 -- !dev:task x=fix"
            ),
            record)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --dry-run --no-clip -T 3! -- !dev:task"),
            record)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --no-clip -T 0 -- !dev:task"),
            record)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --no-clip --expect-past-windows 0830-0840,0840-0855 -- x=2~1!"
            ),
            record)
        XCTAssertTrue(
            record.contains("argv=capture --dry-run --no-clip --format json -- buy milk"),
            record)
        XCTAssertFalse(record.contains("-T buy milk"), record)
    }

    func testTookProofExpiresWithReplacedBinaryAndNeverRetriesWithoutTook() async throws {
        let staleRecord = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": staleRecord.path,
                "FAKE_BOB_STDOUT": tookCapabilityResponse(),
            ]
        )
        var identity = "bob-first"
        client.identityTokenProvider = { identity }
        _ = try await client.captureLivePreview("!dev:task", priorityRollSeed: "seed")
        let proof = try XCTUnwrap(client.tookCapabilityProof)

        identity = "bob-replaced"
        do {
            _ = try await client.capture(
                "!dev:task",
                readClipboard: false,
                tookAnswer: "1",
                tookCapabilityProof: proof
            )
            XCTFail("A proof from a replaced Bob executable must expire")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "-T/--took")
        }
        XCTAssertEqual(
            try String(contentsOf: staleRecord).components(separatedBy: "argv=capture").count - 1,
            1)

        let retryRecord = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let retryClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": retryRecord.path,
                "FAKE_BOB_STDOUT": tookCapabilityResponse(),
                "FAKE_BOB_TOOK_FLAG_UNSUPPORTED": "1",
            ]
        )
        _ = try await retryClient.captureLivePreview("!dev:task", priorityRollSeed: "seed")
        let retryProof = try XCTUnwrap(retryClient.tookCapabilityProof)
        do {
            _ = try await retryClient.capture(
                "!dev:task",
                readClipboard: false,
                tookAnswer: "1",
                tookCapabilityProof: retryProof
            )
            XCTFail("Unexpected -T must not be retried without Took")
        } catch BobClientError.processFailed(_, let exitStatus, _) {
            XCTAssertEqual(exitStatus, 2)
        } catch BobClientError.emptyStdout(_, let exitStatus, _) {
            XCTAssertEqual(exitStatus, 2)
        }
        XCTAssertEqual(
            try String(contentsOf: retryRecord).components(separatedBy: "argv=capture").count - 1,
            2)
        XCTAssertEqual(
            try String(contentsOf: retryRecord).components(separatedBy: " -T 1 ").count - 1,
            1)
    }

    func testGuardedTookDoesNotRetryAfterUnknownOverrideFlag() async throws {
        let record = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp", "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": record.path,
                "FAKE_BOB_STDOUT": tookCapabilityResponse(),
                "FAKE_BOB_REFUSE_OVERRIDE_FLAG_UNSUPPORTED": "1",
            ]
        )
        _ = try await client.captureLivePreview("!dev:task", priorityRollSeed: "seed")
        let proof = try XCTUnwrap(client.tookCapabilityProof)
        do {
            _ = try await client.capture(
                "!dev:task", refuseOverride: true, tookAnswer: "0", tookCapabilityProof: proof)
            XCTFail("A refused guarded write must return to review")
        } catch BobClientError.processFailed(_, let status, _) {
            XCTAssertEqual(status, 2)
        }
        let log = try String(contentsOf: record, encoding: .utf8)
        XCTAssertEqual(log.components(separatedBy: "argv=capture ").count - 1, 2, log)
        XCTAssertEqual(log.components(separatedBy: " -T 0 ").count - 1, 1, log)
    }

    func testTookRechecksExecutableIdentityBeforeProcessLaunch() async throws {
        final class LockedIdentity: @unchecked Sendable {
            private let lock = NSLock()
            private var value: String

            init(_ initial: String) {
                value = initial
            }

            func get() -> String {
                lock.lock()
                defer { lock.unlock() }
                return value
            }

            func set(_ next: String) {
                lock.lock()
                defer { lock.unlock() }
                value = next
            }
        }

        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: recordURL) }

        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_STDOUT": tookCapabilityResponse(),
            ]
        )
        let identity = LockedIdentity("bob-first")
        client.identityTokenProvider = { identity.get() }

        _ = try await client.captureLivePreview("!dev:task", priorityRollSeed: "seed")
        let proof = try XCTUnwrap(client.tookCapabilityProof)

        client.laneTurnGrantedHookForTests = {
            identity.set("bob-replaced")
        }

        for (dryRun, answer, refuseOverride) in [
            (false, "0", false),
            (true, "3!", false),
            (false, "1", true),
        ] {
            identity.set("bob-first")
            do {
                _ = try await client.capture(
                    "!dev:task",
                    dryRun: dryRun,
                    readClipboard: false,
                    refuseOverride: refuseOverride,
                    tookAnswer: answer,
                    tookCapabilityProof: proof
                )
                XCTFail("Identity change after lane turn grant must refuse Took launch")
            } catch BobClientError.unsupportedOption(let option) {
                XCTAssertEqual(option, "-T/--took")
            }
        }

        let staleRecord = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertEqual(
            staleRecord.components(separatedBy: "argv=capture ").count - 1,
            1,
            staleRecord
        )

        client.laneTurnGrantedHookForTests = nil
        identity.set("bob-replaced")
        _ = try await client.captureLivePreview("!dev:task", priorityRollSeed: "seed")
        let freshProof = try XCTUnwrap(client.tookCapabilityProof)
        XCTAssertNotEqual(freshProof, proof)

        let writeResponse = try await client.capture(
            "!dev:task",
            dryRun: false,
            readClipboard: false,
            refuseOverride: true,
            tookAnswer: "1",
            tookCapabilityProof: freshProof
        )
        guard case .success = writeResponse else {
            return XCTFail("Expected fresh write on replaced executable to succeed")
        }
        let finalRecord = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertEqual(
            finalRecord.components(separatedBy: "argv=capture ").count - 1,
            3,
            finalRecord
        )
        XCTAssertEqual(
            finalRecord.components(separatedBy: " -T 1 ").count - 1,
            1,
            finalRecord
        )
    }

    private func tookCapabilityResponse() -> String {
        #"{"ok":true,"dry_run":true,"routed":false,"route_label":"","relative_target":"dev.md","target":"/tmp/dev.md","text":"!dev:task","task_line":"- [ ] Task","kind":"task_complete","created":"2026-12-16","placement":"updated","task_complete":{"action":"completed"},"past_record":{"supported":true,"eligible":true,"default":{"slot":0,"n":1,"answer":"1"},"slots":[{"key":"now","kind":"now","label":"ending now","edge":"1453","rounded":0,"options":[{"n":1,"minutes":5,"verdict":"ok","answer":"1","window":"1450-1455"}]}]}}"#
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return packageRoot
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func nestedMultilineDraft() -> String {
        [
            "Prepare launch",
            "- confirm owner",
            "  - text owner",
            "- attach checklist",
            "  - verify links",
        ].joined(separator: "\n")
    }

    private func renderedNestedSubBullets() -> [String] {
        [
            "  - confirm owner",
            "    - text owner",
            "  - attach checklist",
            "    - verify links",
        ]
    }

    private func laterTaskBatchDraft() -> String {
        "Plan café @Cash\n\nFile follow-up @file+hand"
    }
}
