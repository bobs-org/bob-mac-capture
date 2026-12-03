import Foundation
import XCTest

@testable import CaptureCore

@MainActor
final class GapNoteSessionTests: XCTestCase {
    func testCaptureSuccessDecodesAdditiveOffer() async throws {
        let json = Data(
            #"""
            {
              "ok": true,
              "dry_run": false,
              "routed": false,
              "route_label": "inbox.md",
              "relative_target": "inbox.md",
              "target": "/tmp/inbox.md",
              "text": "= Build",
              "task_line": "- [ ] Build",
              "kind": "pomodoro_start",
              "created": "2026-12-02",
              "placement": "append",
              "gap_note": {
                "threshold_minutes": 15,
                "offer": {
                  "key": "2026-12-02@1115",
                  "date": "2026-12-02",
                  "pin": "1115",
                  "start": "11:15",
                  "end": "13:15",
                  "open": false,
                  "minutes": 120,
                  "fill": "x=~1115",
                  "before": {
                    "name": "MEET",
                    "start": "10:45",
                    "end": "11:15",
                    "clock": "worked"
                  },
                  "after": {
                    "name": "BUILD",
                    "start": "13:15",
                    "end": "13:15",
                    "clock": "worked",
                    "running": true
                  },
                  "display": {
                    "kicker": "GAP · 11:15–13:15 · 2h 00m",
                    "prompt": "What filled it?",
                    "hint": "note it"
                  }
                },
                "written": null
              }
            }
            """#.utf8
        )

        let success = try JSONDecoder().decode(CaptureCommandSuccess.self, from: json)

        XCTAssertEqual(success.gapNote?.thresholdMinutes, 15)
        XCTAssertEqual(success.gapNote?.offer?.date, "2026-12-02")
        XCTAssertEqual(success.gapNote?.offer?.pin, "1115")
        XCTAssertEqual(success.gapNote?.offer?.before?.name, "MEET")
        XCTAssertEqual(success.gapNote?.offer?.before?.running, false)
        XCTAssertEqual(success.gapNote?.offer?.after?.running, true)
        XCTAssertNil(success.gapNoteFallbackLine)
    }

    func testTailRecordOfferDecodesWhenNeitherBeadCarriesRunning() async throws {
        let gapNote = #"""
            {
              "threshold_minutes": 15,
              "offer": {
                "key": "2026-12-01@0900",
                "date": "2026-12-01",
                "pin": "0900",
                "start": "09:00",
                "end": "12:05",
                "open": false,
                "minutes": 185,
                "fill": "x=build",
                "before": {
                  "name": "MEET",
                  "start": "08:00",
                  "end": "09:00",
                  "clock": "worked"
                },
                "after": {
                  "name": "BUILD",
                  "start": "12:05",
                  "end": "12:30",
                  "clock": "worked"
                },
                "display": {
                  "kicker": "GAP · 09:00–12:05 · 3h 05m",
                  "prompt": "What filled it?",
                  "hint": "note the gap"
                }
              },
              "written": null
            }
            """#
        let success = try JSONDecoder().decode(
            CaptureCommandSuccess.self,
            from: captureSuccessData(gapNote: gapNote)
        )

        XCTAssertEqual(success.gapNote?.offer?.before?.running, false)
        XCTAssertEqual(success.gapNote?.offer?.after?.running, false)
    }

    func testUnreadableGapNoteKeepsCaptureSuccessAndUsesBobHint() async throws {
        let hint = "◦ gap 09:00–12:05 · 3h 05m · note it: bob gaps note -- <what filled it>"
        let gapNote = #"""
            {
              "threshold_minutes": 15,
              "offer": {
                "key": "2026-12-01@0900",
                "date": "2026-12-01",
                "pin": "0900",
                "start": "09:00",
                "end": "12:05",
                "open": false,
                "minutes": "185",
                "display": {
                  "kicker": "GAP · 09:00–12:05 · 3h 05m",
                  "prompt": "What filled it?",
                  "hint": "◦ gap 09:00–12:05 · 3h 05m · note it: bob gaps note -- <what filled it>"
                }
              },
              "written": null
            }
            """#
        let success = try JSONDecoder().decode(
            CaptureCommandSuccess.self,
            from: captureSuccessData(gapNote: gapNote)
        )

        XCTAssertTrue(success.ok)
        XCTAssertNil(success.gapNote)
        XCTAssertEqual(success.gapNoteFallbackLine, hint)
    }

    func testUnreadableGapNoteWithoutHintUsesFixedLine() async throws {
        let gapNote = #"""
            {"offer":{"display":{"hint":42}}}
            """#
        let success = try JSONDecoder().decode(
            CaptureCommandSuccess.self,
            from: captureSuccessData(gapNote: gapNote)
        )

        XCTAssertTrue(success.ok)
        XCTAssertNil(success.gapNote)
        XCTAssertEqual(
            success.gapNoteFallbackLine,
            "◦ Bob offered a Gap Note this Bob Mac Capture build can't read"
        )
    }

    func testSaveLoadsGapRecallAndWritesByOfferedDayAndPin() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_LOGS_FIXTURE": "log-recall-gap.json",
                "FAKE_BOB_GAPS_NOTE_FIXTURE": "gap-note/saved.json",
            ]
        )
        let session = GapNoteSession(offer: offer(), process: client)
        session.open()
        await waitUntil { session.recall.catalog.count == 2 }

        XCTAssertEqual(session.recall.catalog[0].text, "lunch + school pickup")
        session.setDraft("lunch + school pickup")
        session.save()
        await waitUntil { session.phase == .saved }

        XCTAssertEqual(session.receipt?.start, "11:15")
        XCTAssertEqual(session.receipt?.end, "13:15")
        let log = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(log.contains("argv=logs list -f json -l gap"))
        XCTAssertTrue(
            log.contains(
                "argv=gaps note -D 2026-12-02 -a 1115 -f json -- lunch + school pickup"
            ))
    }

    func testRefusalKeepsDraftAndCanBeEdited() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_GAPS_NOTE_STDERR": "the selected gap is now covered",
                "FAKE_BOB_GAPS_NOTE_EXIT": "2",
            ]
        )
        let session = GapNoteSession(offer: offer(), process: client)
        session.open()
        session.setDraft("lunch")
        session.save()
        await waitUntil { session.phase == .refused }

        XCTAssertEqual(session.draft, "lunch")
        XCTAssertTrue(session.errorMessage?.contains("the selected gap is now covered") == true)
        session.setDraft("lunch and pickup")
        XCTAssertEqual(session.phase, .editing)
        XCTAssertNil(session.errorMessage)
    }

    private func offer() -> CaptureGapNoteOffer {
        CaptureGapNoteOffer(
            key: "2026-12-02@1115",
            date: "2026-12-02",
            pin: "1115",
            start: "11:15",
            end: "13:15",
            open: false,
            minutes: 120,
            fill: "x=~1115",
            before: CaptureGapNoteBead(
                name: "MEET", start: "10:45", end: "11:15", clock: "worked"),
            after: CaptureGapNoteBead(
                name: "BUILD", start: "13:15", end: "13:15", clock: "worked", running: true),
            display: CaptureGapNoteDisplay(
                kicker: "GAP · 11:15–13:15 · 2h 00m",
                prompt: "What filled it?",
                hint: "note it"
            )
        )
    }

    private func captureSuccessData(gapNote: String) -> Data {
        let json = #"""
            {
              "ok": true,
              "dry_run": false,
              "routed": false,
              "route_label": "inbox.md",
              "relative_target": "inbox.md",
              "target": "/tmp/inbox.md",
              "text": "= Build",
              "task_line": "- [ ] Build",
              "kind": "pomodoro_start",
              "created": "2026-12-02",
              "placement": "append",
              "gap_note": \#(gapNote)
            }
            """#
        return Data(json.utf8)
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source.deletingLastPathComponent().deletingLastPathComponent()
        let fakeBob = packageRoot.appendingPathComponent("Fixtures/fake-bob")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: fakeBob.path))
        return fakeBob.path
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        condition: @MainActor () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
