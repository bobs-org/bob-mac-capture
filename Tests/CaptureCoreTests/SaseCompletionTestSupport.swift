import Foundation
import XCTest

@testable import CaptureCore

/// A `%sase:` tail and its draft. Everything here is synthetic.
func saseTail(_ text: String, prefix: String = "") throws -> (SasePayload, String) {
    let parse = saseTailParse(text, prefix: prefix)
    return (try XCTUnwrap(SasePayload.all(in: parse).first), parse.input)
}

func saseTailParse(_ text: String, prefix: String = "") -> CaptureParseResponse {
    let header = "Draft %sase: "
    let draft = header + text
    let span = CaptureSpan(
        start: header.utf8.count, end: draft.utf8.count, kind: "sase_block_payload",
        sasePayloadSource: .init(lineStart: 0, structuralPrefix: prefix, lineEnding: ""))
    return saseParse(draft, spans: [span])
}

/// A recipe fence whose every body line starts with the structural prefix.
func saseFence(_ text: String, prefix: String = "\t") throws -> (SasePayload, String) {
    let parse = saseFenceParse(text, prefix: prefix)
    return (try XCTUnwrap(SasePayload.all(in: parse).first), parse.input)
}

func saseFenceParse(_ text: String, prefix: String = "\t") -> CaptureParseResponse {
    var draft = "```sase\n"
    var spans: [CaptureSpan] = []
    for line in text.components(separatedBy: "\n") {
        let lineStart = draft.utf8.count
        draft += prefix
        let start = draft.utf8.count
        draft += line
        spans.append(
            CaptureSpan(
                start: start, end: draft.utf8.count, kind: "sase_block_payload",
                sasePayloadSource: .init(
                    lineStart: lineStart, structuralPrefix: prefix, lineEnding: "\n")))
        draft += "\n"
    }
    draft += "```"
    return saseParse(draft, spans: spans)
}

func saseParse(_ draft: String, spans: [CaptureSpan] = []) -> CaptureParseResponse {
    CaptureParseResponse(
        ok: true, schemaVersion: 1, grammar: 52, input: draft, body: "Draft",
        mode: "task", route: "demo", spans: spans)
}

func saseItem(_ object: [String: Any]) throws -> SaseLspCompletionItem {
    try XCTUnwrap(SaseLspCompletionItem(object))
}

func saseRange(_ line: Int, _ start: Int, _ end: Int) -> [String: Any] {
    ["start": ["line": line, "character": start], "end": ["line": line, "character": end]]
}

func saseEdit(_ line: Int, _ start: Int, _ end: Int, _ text: String) -> [String: Any] {
    ["range": saseRange(line, start, end), "newText": text]
}

/// A payload and caret as one editor input. `|` marks the caret.
struct SaseMarkedInput {
    let payload: SasePayload
    let draft: String
    let position: SasePayload.Position

    init(_ marked: String, fence: Bool = false) throws {
        let parts = marked.components(separatedBy: "|")
        XCTAssertEqual(parts.count, 2, marked)
        (payload, draft) = try fence ? saseFence(parts.joined()) : saseTail(parts.joined())
        let lines = parts[0].components(separatedBy: "\n")
        position = .init(line: lines.count - 1, character: lines[lines.count - 1].utf16.count)
    }

    var caretUTF16: Int { payload.draftUTF16(at: position) ?? -1 }

    func snapshot(
        session: UInt64 = 1, revision: UInt64 = 1, server: UInt64 = 1, version: Int = 1,
        project: String? = nil
    ) -> SaseCompletionSnapshot {
        SaseCompletionSnapshot(
            input: .init(
                session: session, revision: revision, item: payload.itemIndex, position: position),
            server: server,
            document: .init(
                item: payload.itemIndex, uri: SaseLspDocument.uri(item: 1, project: project),
                project: project, text: payload.text, version: version))
    }

    func reply(_ items: [SaseLspCompletionItem]) -> SaseCompletionReply {
        SaseCompletionReply(snapshot: snapshot(), payload: payload, items: items)
    }

    func rows(from reply: SaseCompletionReply) -> [SaseCompletionRow] {
        reply.rows(in: payload, at: position)
    }

    func edit(_ item: SaseLspCompletionItem) -> SaseCompletionEdit? {
        SaseCompletion.edit(item: item, payload: payload, caretUTF16: caretUTF16, draft: draft)
    }
}
