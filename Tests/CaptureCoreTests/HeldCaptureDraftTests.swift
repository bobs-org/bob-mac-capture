import Foundation
import XCTest

@testable import CaptureCore

final class HeldCaptureDraftTests: XCTestCase {
    private let header = "@café\r\n"
    private let bullet = "- tea 🫖"
    private let next = "- next 🧭"

    private func split(_ lead: String, _ body: String, rest: String? = nil) -> CaptureSplit {
        let waiting = rest ?? lead + next
        let start = lead.utf8.count
        return CaptureSplit(
            grammar: 66, count: 2,
            item: .init(
                index: 1, range: CaptureRange(start: start, end: start + body.utf8.count),
                context: start, text: lead + body, cursor: start
            ),
            rest: .init(text: waiting, cursor: waiting.utf8.count, count: 1)
        )
    }

    private func held(_ lead: String, _ body: String) throws -> HeldCaptureDraft {
        try XCTUnwrap(
            HeldCaptureDraft(
                original: lead + body + "\r\n" + next,
                selection: NSRange(location: lead.utf16.count, length: 0),
                templateOrigin: "shelf-id", split: split(lead, body)
            )
        )
    }

    func testUnchangedAndEmptyNeedNoProof() async throws {
        let draft = try held(header, bullet)
        for edit in [draft.split.item.text, ""] {
            let result = await draft.rejoin(edit) { _, _ in
                XCTFail("No subprocess expected")
                throw CancellationError()
            }
            guard case .joined(let text, let selection, let origin) = result else {
                return XCTFail("Expected direct recovery")
            }
            let expected = edit.isEmpty ? header + next : draft.original
            XCTAssertTrue(text.utf8.elementsEqual(expected.utf8))
            XCTAssertEqual(
                selection.location, edit.isEmpty ? expected.utf16.count : header.utf16.count)
            XCTAssertEqual(origin, "shelf-id")
        }
        XCTAssertEqual(draft.rejoinWithoutProof(" \n"), draft.rejoinWithoutProof(""))
        XCTAssertNil(draft.rejoinWithoutProof(draft.split.item.text + "!"))
    }

    func testEditedBulletReplacesOnlyTheOriginalBodyAndRequiresBothDrafts() async throws {
        let draft = try held(header, bullet)
        let body = "- coffee ☕️\r\n  - cafe\u{301}"
        let edited = header + body
        let expected = edited + "\r\n" + next
        let result = await draft.rejoin(edited) { candidate, cursor in
            XCTAssertTrue(candidate.utf8.elementsEqual(expected.utf8))
            XCTAssertEqual(cursor, self.header.utf8.count)
            return .success(self.split(self.header, body))
        }
        guard case .joined(let text, let selection, let origin) = result else {
            return XCTFail("Expected a proven rejoin")
        }
        XCTAssertTrue(text.utf8.elementsEqual(expected.utf8))
        XCTAssertEqual(selection.location, edited.utf16.count)
        XCTAssertEqual(origin, draft.templateOrigin)

        // A canonically equivalent edit still changes the source bytes.
        let changed = await draft.rejoin(edited) { _, _ in
            .success(self.split(self.header, body, rest: "@cafe\u{301}\r\n" + self.next))
        }
        assertIsolated(changed, edited: edited, draft: draft)
        let wrongItem = await draft.rejoin(edited) { _, _ in .success(draft.split) }
        assertIsolated(wrongItem, edited: edited, draft: draft)
    }

    func testSecondBulletUsesSourceRangeEvenWhenBothBulletsMatch() async throws {
        let before = header + bullet + "\r\n"
        let start = before.utf8.count
        func second(_ body: String) -> CaptureSplit {
            CaptureSplit(
                grammar: 66, count: 2,
                item: .init(
                    index: 2, range: CaptureRange(start: start, end: start + body.utf8.count),
                    context: header.utf8.count, text: header + body, cursor: header.utf8.count
                ),
                rest: .init(
                    text: header + bullet, cursor: (header + bullet).utf8.count, count: 1)
            )
        }
        let held = try XCTUnwrap(
            HeldCaptureDraft(
                original: before + bullet,
                selection: NSRange(location: before.utf16.count, length: 0),
                templateOrigin: nil, split: second(bullet)
            )
        )
        let result = await held.rejoin(header + next) { candidate, cursor in
            XCTAssertTrue(candidate.utf8.elementsEqual((before + self.next).utf8))
            XCTAssertEqual(cursor, start)
            return .success(second(self.next))
        }
        guard case .joined(let text, _, _) = result else { return XCTFail("Expected rejoin") }
        XCTAssertTrue(text.utf8.elementsEqual((before + next).utf8))
    }

    func testChangedSharedPrefixesNeverReachBob() async throws {
        for (original, replacement) in [
            ("@@work\n", "@@home\n"), ("@work#Ideas\n", "@work#Tasks\n"),
            ("Order {0} %t\n\n", "Mail {0} %t\n\n"), (header, "@cafe\u{301}\r\n"),
            (header, "@"),
        ] {
            let draft = try held(original, bullet)
            let edited = replacement + bullet
            let result = await draft.rejoin(edited) { _, _ in
                XCTFail("A changed prefix must never be spliced")
                throw CancellationError()
            }
            assertIsolated(result, edited: edited, draft: draft)
        }
    }

    func testRefusedAndFailedProofKeepBothParts() async throws {
        let draft = try held(header, bullet)
        let edited = header + "- edited\n\nanother"
        let refused = await draft.rejoin(edited) { _, _ in
            .refusal(
                .init(
                    grammar: 66, count: 3, item: nil,
                    code: "split_linked", message: "Capture both together."
                )
            )
        }
        assertIsolated(refused, edited: edited, draft: draft)
        let failed = await draft.rejoin(edited) { _, _ in throw CancellationError() }
        assertIsolated(failed, edited: edited, draft: draft)
    }

    func testStashedPairRoundTripsAlongsideAnOldEntry() throws {
        let draft = try held(header, bullet)
        let edited = "@changed\n- cafe\u{301} 🫖"
        let entry = PersistedCanceledDraft(
            id: UUID(), text: edited, createdAt: Date(), heldDraft: draft
        )
        let data = try JSONEncoder().encode(entry)
        let restored = try JSONDecoder().decode(PersistedCanceledDraft.self, from: data)
        XCTAssertTrue(restored.text.utf8.elementsEqual(edited.utf8))
        let pair = try XCTUnwrap(restored.heldDraft)
        XCTAssertTrue(pair.original.utf8.elementsEqual(draft.original.utf8))
        XCTAssertTrue(pair.rest.text.utf8.elementsEqual(draft.rest.text.utf8))
        XCTAssertEqual(pair.revert, draft.revert)

        let legacy = #"""
            {"schemaVersion":1,"drafts":[
              {"id":"213E3F9F-EB69-48CC-B853-A6DB7FD6ABCF","text":"old","createdAt":0}
            ]}
            """#
        let file = try JSONDecoder().decode(CanceledDraftStashFile.self, from: Data(legacy.utf8))
        XCTAssertEqual(file.drafts.first?.text, "old")
        let legacyCaret = NSRange(location: 3, length: 0)
        XCTAssertEqual(
            file.drafts.first?.recovery,
            .joined(text: "old", selection: legacyCaret, templateOrigin: nil)
        )
    }

    private func assertIsolated(
        _ result: HeldCaptureDraft.Recovery, edited: String, draft: HeldCaptureDraft
    ) {
        guard case .isolated(let text, let held, let message) = result else {
            return XCTFail("Unproved edits must stay isolated")
        }
        XCTAssertTrue(text.utf8.elementsEqual(edited.utf8))
        XCTAssertEqual(held, draft)
        XCTAssertTrue(message.contains("revert"))
        guard case .joined(let original, let selection, let origin) = held.revert else {
            return XCTFail("Explicit revert must recover the original")
        }
        XCTAssertTrue(original.utf8.elementsEqual(draft.original.utf8))
        XCTAssertEqual(selection, draft.selection)
        XCTAssertEqual(origin, draft.templateOrigin)
    }
}
