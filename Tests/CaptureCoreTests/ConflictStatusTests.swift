import XCTest

@testable import CaptureCore

final class ConflictStatusTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    /// 09:32 UTC.
    private let checked = Date(timeIntervalSince1970: 1_798_018_320)

    private func fixture(_ name: String) throws -> ConflictReport {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/conflicts/\(name).json")
        return try JSONDecoder().decode(ConflictReport.self, from: Data(contentsOf: url))
    }

    private func report(_ json: String) throws -> ConflictReport {
        try JSONDecoder().decode(ConflictReport.self, from: Data(json.utf8))
    }

    private func alarm(_ report: ConflictReport) -> ConflictAlarm? {
        var status = ConflictStatus()
        status.succeed(report, at: checked)
        return status.alarm(timeZone: utc)
    }

    private func items(_ count: Int) -> [ConflictItem] {
        (1...count).map {
            ConflictItem(id: "c-\($0)", change: "missing", path: "garden.md", title: "Task \($0)")
        }
    }

    // MARK: - Decoding

    func testSharedFixturesDecode() throws {
        let task = try fixture("task")
        XCTAssertEqual(task.openCount, 1)
        XCTAssertFalse(task.halted)
        XCTAssertEqual(
            task.items,
            [
                ConflictItem(
                    id: "c-000000000001", change: "missing", path: "shed.md",
                    title: "Oil the hinges")
            ])
        for name in ["edit", "deletion", "file", "queue"] {
            XCTAssertEqual(try fixture(name).openCount, 1, name)
            XCTAssertEqual(try fixture(name).items.count, 1, name)
        }
        XCTAssertThrowsError(try fixture("error"))
    }

    func testUnknownAndDamagedPartsAreSkippedNotFatal() throws {
        let decoded = try report(
            """
            {"ok": true, "schema_version": 1, "new_field": {"a": 1}, "counts": "many",
             "sync": {"state": "paused", "reason": 7, "runbook": "https://example.org/x"},
             "items": [{"title": "no id"}, 5,
               {"id": "c-1", "change": "teleported", "kind": "new", "path": null, "title": ""},
               {"id": "c-2", "path": "a/b.md", "title": "Kept"}]}
            """)
        XCTAssertEqual(decoded.items.map(\.id), ["c-1", "c-2"])
        XCTAssertEqual(decoded.items.map(\.title), ["c-1", "Kept"])
        XCTAssertEqual(decoded.openCount, 2, "without counts, the rows are counted")
        XCTAssertFalse(decoded.halted)
        XCTAssertNil(decoded.haltReason)
    }

    func testOnlyAnHTTPSRunbookIsKept() throws {
        for (link, kept) in [
            ("https://bobs-org.github.io/vault-git-sync/#halted-sync", true),
            ("http://example.org", false), ("file:///etc/passwd", false),
            ("obsidian://bob-conflicts", false), ("https:", false), ("", false),
        ] {
            let decoded = try report(
                """
                {"ok": true, "schema_version": 1, "sync": {"state": "halted", "runbook": "\(link)"}}
                """)
            XCTAssertEqual(decoded.runbook != nil, kept, link)
        }
    }

    func testSyncTimesDoNotMakeReportsDiffer() throws {
        let text = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/conflicts/task.json"), encoding: .utf8)
        let later = text.replacingOccurrences(of: "T09:33:10", with: "T09:34:10")
        XCTAssertNotEqual(text, later)
        XCTAssertEqual(try report(text), try report(later))
    }

    // MARK: - Wording

    func testNothingShowsWhileHealthyAndClear() throws {
        XCTAssertNil(alarm(try fixture("zero")))
        XCTAssertNil(ConflictStatus().alarm())
    }

    func testOneLostTaskIsNamed() throws {
        let lost = try XCTUnwrap(alarm(try fixture("task")))
        XCTAssertEqual(lost.kind, .open)
        XCTAssertEqual(lost.badgeText, "1")
        XCTAssertEqual(lost.headline, "Lost in sync: Oil the hinges · shed")
        XCTAssertEqual(lost.detail, lost.headline, "nothing to add for one task")
        XCTAssertEqual(lost.summary, "1 change set aside by sync")
        XCTAssertNil(lost.runbook)
        XCTAssertFalse(lost.isStale)
    }

    func testOtherChangesAreNotCalledLost() throws {
        XCTAssertEqual(
            alarm(try fixture("queue"))?.headline, "Set aside by sync: Order seed trays · garden")
        XCTAssertEqual(
            alarm(try fixture("file"))?.headline, "Set aside by sync: beds.canvas",
            "a file is not named twice")
        let nested = ConflictItem(id: "c-1", path: "areas/home/garden.md", title: "Paint")
        XCTAssertEqual(
            alarm(ConflictReport(openCount: 1, items: [nested]))?.headline,
            "Set aside by sync: Paint · garden")
    }

    func testSeveralChangesAreCountedAndListedInHelp() throws {
        let three = try XCTUnwrap(alarm(ConflictReport(openCount: 3, items: items(3))))
        XCTAssertEqual(three.badgeText, "3")
        XCTAssertEqual(three.headline, "3 changes set aside by sync")
        XCTAssertEqual(
            three.detail.components(separatedBy: "\n"),
            [
                "3 changes set aside by sync", "Lost in sync: Task 1 · garden",
                "Lost in sync: Task 2 · garden", "Lost in sync: Task 3 · garden",
            ])

        let many = try XCTUnwrap(alarm(ConflictReport(openCount: 12, items: items(12))))
        XCTAssertEqual(many.badgeText, "9+")
        XCTAssertEqual(many.summary, "12 changes set aside by sync")
        let lines = many.detail.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 6)
        XCTAssertEqual(lines.last, "and 8 more")
        XCTAssertEqual(alarm(ConflictReport(openCount: 9, items: items(9)))?.badgeText, "9")
    }

    func testStoppedSyncShowsEvenWithNothingOpen() throws {
        let halted = try XCTUnwrap(alarm(try fixture("halted")))
        XCTAssertEqual(halted.kind, .stopped)
        XCTAssertEqual(halted.badgeText, "!")
        XCTAssertEqual(halted.openCount, 0)
        XCTAssertEqual(
            halted.headline, "Sync stopped · finish the merge")
        XCTAssertTrue(halted.detail.contains("was interrupted twice"))
        XCTAssertEqual(
            halted.runbook?.absoluteString,
            "https://bobs-org.github.io/vault-git-sync/#halted-sync")

        let both = try XCTUnwrap(
            alarm(ConflictReport(openCount: 2, halted: true, items: items(2))))
        XCTAssertEqual(both.badgeText, "!")
        XCTAssertEqual(both.headline, "Sync stopped · 2 changes set aside")
        XCTAssertEqual(both.summary, "sync stopped, 2 changes set aside by sync")
        XCTAssertTrue(both.detail.contains("Vault sync needs your help."))
    }

    // MARK: - Failures

    func testAnOpenConflictStaysLitWhileChecksFail() throws {
        var status = ConflictStatus()
        status.succeed(try fixture("task"), at: checked)
        let fresh = status.alarm(timeZone: utc)

        let busy = ConflictFailure(kind: .passing, message: "Bob took too long to answer.")
        status.fail(busy)
        XCTAssertEqual(status.alarm(timeZone: utc), fresh, "one timeout changes nothing")

        status.fail(busy)
        let stale = try XCTUnwrap(status.alarm(timeZone: utc))
        XCTAssertTrue(stale.isStale)
        XCTAssertEqual(stale.badgeText, "1")
        XCTAssertEqual(
            stale.headline, "Lost in sync: Oil the hinges · shed · last checked 09:32")
        XCTAssertTrue(stale.detail.hasSuffix("Bob took too long to answer."))

        status.fail(busy)
        XCTAssertEqual(status.alarm(timeZone: utc), stale, "repeated failures republish nothing")

        status.succeed(try fixture("zero"), at: checked)
        XCTAssertNil(status.alarm())
        XCTAssertNil(status.failure)
    }

    func testBobSayingItCannotTellIsNewsAtOnce() throws {
        var status = ConflictStatus()
        status.fail(
            ConflictFailure(
                BobClientError.conflictsFailed(
                    code: "journal_unreadable", message: "cannot read the conflict journal")))
        let unknown = try XCTUnwrap(status.alarm())
        XCTAssertEqual(unknown.kind, .unknown)
        XCTAssertEqual(unknown.badgeText, "?")
        XCTAssertEqual(unknown.headline, "Sync conflicts not checked")
        XCTAssertEqual(
            unknown.detail, "Sync conflicts not checked\nCannot read the conflict journal.")
        XCTAssertTrue(
            status.diagnosticLine().hasPrefix("Sync conflicts not checked: Cannot read"))
    }

    func testAnOlderBobStaysQuietAndDropsTheOldList() throws {
        var status = ConflictStatus()
        status.succeed(try fixture("task"), at: checked)
        for _ in 0..<3 {
            status.fail(ConflictFailure(BobClientError.unsupportedCommand("conflicts")))
        }
        XCTAssertNil(status.alarm())
        XCTAssertNil(status.retryDelay)
        XCTAssertTrue(status.isUnsupported)
        XCTAssertEqual(status.diagnosticLine(), "Upgrade bob to see sync conflicts")
    }

    func testRetriesAreQuickOnlyAtFirst() {
        var status = ConflictStatus()
        XCTAssertNil(status.retryDelay)
        let failure = ConflictFailure(kind: .passing, message: "Bob did not answer.")
        status.fail(failure)
        XCTAssertEqual(status.retryDelay, 5)
        status.fail(failure)
        XCTAssertEqual(status.retryDelay, 5)
        status.fail(failure)
        XCTAssertNil(status.retryDelay, "after that the poll is enough")
        status.succeed(ConflictReport(), at: checked)
        status.fail(failure)
        XCTAssertEqual(status.retryDelay, 5, "a good answer starts the count again")
    }

    func testFailureMessagesAreShortSentences() {
        func message(_ error: Error) -> String { ConflictFailure(error).message }
        XCTAssertEqual(
            message(
                BobClientError.processFailed(
                    command: ["/x/bob", "conflicts"], exitStatus: 1,
                    stderr: "error: no vault here\nsecond line")), "No vault here.")
        XCTAssertEqual(
            message(BobClientError.processFailed(command: [], exitStatus: 9, stderr: "")),
            "Bob did not answer.")
        let newer = ConflictFailure(
            BobClientError.schemaMismatch(command: [], expected: 1, actual: 2))
        XCTAssertEqual(newer.kind, .definite)
        XCTAssertEqual(newer.message, "This bob is newer than the app. Update Bob Mac Capture.")
        XCTAssertEqual(ConflictFailure(CancellationError()).kind, .passing)
    }

    func testDiagnosticLineSaysWhatTheLastCheckFound() throws {
        var status = ConflictStatus()
        XCTAssertEqual(status.diagnosticLine(), "Sync conflicts haven't been checked yet")
        for (name, result) in [
            ("zero", "none open"), ("task", "1 open"), ("halted", "sync stopped"),
        ] {
            status.succeed(try fixture(name), at: checked)
            XCTAssertEqual(
                status.diagnosticLine(timeZone: utc), "Sync conflicts checked 09:32 · \(result)")
        }
    }

    // MARK: - Refresh filter

    func testJournalAndListedNotesAskForANewList() {
        func relevant(_ paths: [String], _ flags: VaultChangeFlags = []) -> Bool {
            ConflictRefreshFilter.isRelevant(
                VaultChangeBatch(paths: paths, flags: flags), vaultRoot: "/vault",
                affectedPaths: ["garden.md"])
        }
        XCTAssertTrue(relevant(["/vault/_conflicts/journal/mac.jsonl"]))
        XCTAssertTrue(relevant(["/vault/_conflicts/journal"]))
        XCTAssertTrue(relevant(["/vault/other.md", "/vault/garden.md"]))
        XCTAssertTrue(relevant([], .mustScanSubDirs))
        XCTAssertTrue(relevant([], .kernelDropped))
        XCTAssertFalse(relevant(["/vault/other.md", "/vault/.git/index"]))
        XCTAssertFalse(relevant(["/vault/_conflicts/sync_conflicts.md"]))
        XCTAssertFalse(relevant(["/elsewhere/garden.md"]))
        XCTAssertFalse(relevant(["/vault/sub/garden.md"], .itemRenamed))
    }

    // MARK: - Contrast

    func testWhiteTextReadsOnTheAlarmFill() {
        XCTAssertGreaterThanOrEqual(contrast(ConflictTone.fillHex, "#ffffff"), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(ConflictTone.lightInkHex, "#f6e4e6"), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(ConflictTone.darkInkHex, "#3a2023"), 4.5)
        for menuBar in ["#ffffff", "#000000"] {
            XCTAssertGreaterThanOrEqual(contrast(ConflictTone.fillHex, menuBar), 3, menuBar)
        }
    }

    private func contrast(_ one: String, _ other: String) -> Double {
        func luminance(_ hex: String) -> Double {
            let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
            let channels = [16, 8, 0].map { shift -> Double in
                let channel = Double((value >> UInt32(shift)) & 0xff) / 255
                return channel <= 0.03928
                    ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
        }
        let pair = [luminance(one), luminance(other)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }
}
