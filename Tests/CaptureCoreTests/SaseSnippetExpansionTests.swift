import Foundation
import XCTest

@testable import CaptureCore

final class SaseSnippetExpansionTests: XCTestCase {
    private func entry(
        trigger: String,
        text: String,
        stops: [SnipstopPlannedStop] = [],
        exit: Int? = nil
    ) -> SnipstopExportEntry {
        SnipstopExportEntry(
            trigger: trigger,
            canonical: trigger,
            match: .word,
            text: text,
            stopsUTF16: stops,
            exitUTF16: exit ?? text.utf16.count,
            directTab: true)
    }

    private func tail(_ payloadText: String) throws -> (String, CaptureParseResponse) {
        let header = "@work %sase: "
        let draft = header + payloadText
        let span = CaptureSpan(
            start: header.utf8.count,
            end: draft.utf8.count,
            kind: "sase_block_payload",
            sasePayloadSource: .init(
                lineStart: 0, structuralPrefix: "", lineEnding: ""))
        return (
            draft,
            CaptureParseResponse(
                ok: true, schemaVersion: 1, grammar: 52, input: draft,
                body: "", mode: "task", spans: [span])
        )
    }

    private func fence(_ payloadText: String) throws -> (String, CaptureParseResponse) {
        let header = "Draft\n\t```sase\n"
        let lineStart = header.utf8.count
        let draft = header + "\t" + payloadText + "\n\t```"
        let spanStart = lineStart + 1
        let span = CaptureSpan(
            start: spanStart,
            end: spanStart + payloadText.utf8.count,
            kind: "sase_block_payload",
            sasePayloadSource: .init(
                lineStart: lineStart, structuralPrefix: "\t", lineEnding: "\n"))
        return (
            draft,
            CaptureParseResponse(
                ok: true, schemaVersion: 1, grammar: 52, input: draft,
                body: "Draft", mode: "task", spans: [span])
        )
    }

    func testTailExpandsSingleLineAndDeclinesMultilineEntry() throws {
        let (draft, parse) = try tail("demo")
        let caret = (draft as NSString).length
        let snapshot = SnipstopCatalogSnapshot(
            entries: [
                entry(trigger: "demo", text: "#plan"),
                entry(trigger: "multi", text: "#plan\n+demo"),
            ], tabMode: .all, revision: "demo", source: .snipstop)

        let single = CaptureSnippetResolver.resolve(
            in: draft, selectedRange: NSRange(location: caret, length: 0),
            snapshot: snapshot, parse: parse)
        XCTAssertEqual(single?.replacementText, "#plan")

        let (multilineDraft, multilineParse) = try tail("multi")
        XCTAssertNil(
            CaptureSnippetResolver.resolve(
                in: multilineDraft,
                selectedRange: NSRange(location: (multilineDraft as NSString).length, length: 0),
                snapshot: snapshot, parse: multilineParse))
    }

    func testFenceExpansionReindentsAndShiftsStopsAndExit() throws {
        let (draft, parse) = try fence("multi")
        let entry = entry(
            trigger: "multi", text: "one\ntwo",
            stops: [SnipstopPlannedStop(index: 1, location: 4, length: 3)], exit: 7)
        let snapshot = SnipstopCatalogSnapshot(
            entries: [entry], tabMode: .all, revision: "demo", source: .snipstop)
        let trigger = (draft as NSString).range(of: "multi")
        let edit = CaptureSnippetResolver.resolve(
            in: draft,
            selectedRange: NSRange(location: NSMaxRange(trigger), length: 0),
            snapshot: snapshot, parse: parse)

        XCTAssertEqual(edit?.replacementText, "one\n\ttwo")
        XCTAssertEqual(edit?.stopsUTF16, [SnipstopPlannedStop(index: 1, location: 5, length: 3)])
        XCTAssertEqual(edit?.exitUTF16, 8)
        XCTAssertEqual(
            edit?.resultingSelection,
            NSRange(location: trigger.location + 5, length: 3))
    }

    func testProjectPlaceholderIsBoundOrQuarantinedAndOffsetsShift() throws {
        let (draft, parse) = try tail("demo")
        let trigger = (draft as NSString).range(of: "demo")
        let projectEntry = entry(
            trigger: "demo", text: "#{project} #plan",
            stops: [SnipstopPlannedStop(index: 1, location: 11, length: 5)], exit: 16)
        let snapshot = SnipstopCatalogSnapshot(
            entries: [projectEntry], tabMode: .all, revision: "demo", source: .snipstop)

        XCTAssertNil(
            CaptureSnippetResolver.resolve(
                in: draft, selectedRange: NSRange(location: NSMaxRange(trigger), length: 0),
                snapshot: snapshot, parse: parse))
        let edit = CaptureSnippetResolver.resolve(
            in: draft, selectedRange: NSRange(location: NSMaxRange(trigger), length: 0),
            snapshot: snapshot, parse: parse, projectLabel: "démø")
        XCTAssertEqual(edit?.replacementText, "démø #plan")
        XCTAssertEqual(edit?.stopsUTF16, [SnipstopPlannedStop(index: 1, location: 5, length: 5)])
        XCTAssertEqual(edit?.exitUTF16, 10)
    }
}
