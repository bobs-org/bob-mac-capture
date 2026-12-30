import Foundation

/// One native, single-undo draft rewrite for a sase preload or promotion.
/// Ranges are UTF-16; the caller applies them through `NSTextView` so undo,
/// IME, and accessibility stay AppKit-owned.
public struct SaseDraftEdit: Equatable, Sendable {
    public let replacementRange: NSRange
    public let replacementText: String
    public let resultingSelection: NSRange

    public init(
        replacementRange: NSRange,
        replacementText: String,
        resultingSelection: NSRange
    ) {
        self.replacementRange = replacementRange
        self.replacementText = replacementText
        self.resultingSelection = resultingSelection
    }
}

/// Read-only view of a resolved `@route+id` target's existing Zone 3 sase
/// block, straight from Bob's settled dry run. Never derived from paths:
/// the locator is `route:blockID` and the revision binds the preview the
/// preload would copy.
public struct SaseExistingBlockPresentation: Equatable, Sendable {
    /// The shortcut that preloads the block, named in the quiet hint.
    public static let shortcutHint = "⇧⌘E Edit sase block"

    public let locator: String
    public let state: CaptureSaseBlockRecord.State
    /// The recipe's lines; empty for a block that only names a machine.
    public let lines: [String]
    /// The machine the stored opener names; nil runs on the default one.
    public let machine: String?
    public let line: Int?
    public let diagnostics: [CaptureSaseBlockRecord.Diagnostic]

    public var isPresent: Bool { state == .present }
    public var hintText: String { Self.shortcutHint }

    public var captionText: String {
        if let line, line > 0 {
            return "Existing sase block · \(locator) · line \(line)"
        }
        return "Existing sase block · \(locator)"
    }

    /// The caption VoiceOver reads, with the stored machine in words.
    public var spokenCaption: String {
        guard let machine else { return captionText }
        return "\(captionText) · runs on \(machine)"
    }

    public init?(_ capture: CaptureCommandSuccess) {
        guard let route = capture.inferredRoute, !route.isEmpty,
            let blockID = capture.blockID, !blockID.isEmpty,
            let record = capture.existingSaseBlock
        else { return nil }
        locator = "\(route):\(blockID)"
        state = record.state
        let text = record.text ?? ""
        lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        machine = record.machine.flatMap { $0.isEmpty ? nil : $0 }
        line = record.line
        diagnostics = record.diagnostics
    }
}

/// Pure preload, promotion, and existing-block helpers over Bob's own
/// contract. Swift never parses capture grammar or sase syntax: payloads
/// come from `SasePayload`, the block from `existing_sase_block`, and the
/// target from `blockID`/`inferred_route`.
public enum SasePreload: Sendable {
    /// The settled item-level preview carrying an existing-block record,
    /// or nil for previews without one. Callers match the parse target
    /// against the returned capture, so a preview for a different target
    /// can never drive a preload.
    public static func existingBlockCapture(
        in preview: CaptureCommandSuccess?
    ) -> CaptureCommandSuccess? {
        guard let preview else { return nil }
        return preview.normalizedCaptures.first {
            $0.existingSaseBlock != nil && $0.blockID != nil
        }
    }

    /// The settled item capture for this draft's target, or nil when the
    /// gate is closed, the parse moved on, or the held card answers a
    /// different target. Incomplete drafts keep their last settled preview
    /// through the held card, so an empty tail preloads without a fresh
    /// dry run.
    public static func settledCapture(
        draft: String,
        parse: CaptureParseResponse,
        preview: CaptureCommandSuccess?
    ) -> CaptureCommandSuccess? {
        guard CaptureGrammarGate.supportsSaseBlocks(parse.grammar),
            parse.input == draft,
            let item = existingBlockCapture(in: preview),
            parseSpecifiesTarget(item, in: parse)
        else { return nil }
        return item
    }

    /// True when Shift-Command-E may preload: the settled capture for this
    /// draft's target reports a present block.
    public static func isPreloadAvailable(
        draft: String,
        parse: CaptureParseResponse,
        preview: CaptureCommandSuccess?
    ) -> Bool {
        guard let item = settledCapture(draft: draft, parse: parse, preview: preview),
            item.existingSaseBlock?.state == .present,
            item.existingSaseBlock?.text != nil
        else { return false }
        return true
    }

    /// The quiet hint under a present block. Nil unless the shortcut acts.
    public static func preloadHint(
        draft: String,
        parse: CaptureParseResponse,
        preview: CaptureCommandSuccess?
    ) -> String? {
        guard preloadEdit(draft: draft, parse: parse, preview: preview) != nil else {
            return nil
        }
        return SaseExistingBlockPresentation.shortcutHint
    }

    /// Shift-Command-E, or Tab on an empty `%sase:` tail: copy the settled
    /// present block into the draft as one undoable edit. A bare target
    /// with no payload inserts the recipe on the header line. A single-line
    /// recipe becomes `%sase: <text>`; a multi-line recipe becomes a
    /// standalone child fence below the item header, keeping `%o:agent` on
    /// the header. The caret lands at the end of the payload. A machine
    /// named in the draft stays, else the block's own machine comes along,
    /// so editing a recipe never moves its task. Nil when the shortcut must
    /// stay inert, including when the draft already reads that way.
    public static func preloadEdit(
        draft: String,
        parse: CaptureParseResponse,
        preview: CaptureCommandSuccess?
    ) -> SaseDraftEdit? {
        guard isPreloadAvailable(draft: draft, parse: parse, preview: preview),
            let item = existingBlockCapture(in: preview),
            let text = item.existingSaseBlock?.text
        else { return nil }
        let useRecipeLine = CaptureGrammarGate.supportsSaseRecipeLines(parse.grammar)
        if let payload = payloadForTarget(item, in: parse, draft: draft) {
            guard payload.isTail else { return nil }
            return tailReplacement(
                draft: draft, payload: payload,
                machine: payload.machine?.name ?? item.existingSaseBlock?.machine,
                head: text, tail: nil, useRecipeLine: useRecipeLine)
        }
        return headerInsertion(
            draft: draft, parse: parse, item: item, text: text,
            useRecipeLine: useRecipeLine)
    }

    /// Shift-Return inside a non-empty `%sase:` tail: rewrite the tail into
    /// a child fence and split the payload at the caret. The header keeps
    /// everything before the marker and the caret lands at the split.
    ///
    /// A bare `%sase:` keeps the target's stored machine, but a bare fence
    /// replaces the whole block, machine included. The fence therefore names
    /// the machine: the draft's own, else the one `preview` reports stored.
    public static func promotionEdit(
        draft: String,
        caretUTF16: Int,
        parse: CaptureParseResponse,
        preview: CaptureCommandSuccess? = nil
    ) -> SaseDraftEdit? {
        guard CaptureGrammarGate.supportsSaseBlocks(parse.grammar),
            parse.input == draft,
            let payload = SasePayload.at(caretUTF16: caretUTF16, in: parse),
            payload.isTail, !payload.isEmptyTail,
            let lineRange = tailLineRange(draft: draft, payload: payload)
        else { return nil }
        let split = caretUTF16 - lineRange.location
        guard split >= 0, split <= (payload.text as NSString).length else { return nil }
        let left = (payload.text as NSString).substring(to: split)
        let right = (payload.text as NSString).substring(from: split)
        let stored = settledCapture(draft: draft, parse: parse, preview: preview)
            .flatMap { item in
                payloadForTarget(item, in: parse, draft: draft) == payload
                    ? item.existingSaseBlock?.machine : nil
            }
        return tailReplacement(
            draft: draft, payload: payload, machine: payload.machine?.name ?? stored,
            head: left, tail: right,
            useRecipeLine: CaptureGrammarGate.supportsSaseRecipeLines(parse.grammar))
    }

    /// Shift-Return inside a fence payload: one plain newline, never a
    /// bullet continuation.
    public static func fenceNewlineEdit(
        draft: String,
        caretUTF16: Int,
        parse: CaptureParseResponse
    ) -> SaseDraftEdit? {
        guard CaptureGrammarGate.supportsSaseBlocks(parse.grammar),
            parse.input == draft,
            let payload = SasePayload.at(caretUTF16: caretUTF16, in: parse),
            !payload.isTail
        else { return nil }
        return SaseDraftEdit(
            replacementRange: NSRange(location: caretUTF16, length: 0),
            replacementText: "\n",
            resultingSelection: NSRange(location: caretUTF16 + 1, length: 0)
        )
    }

    // MARK: - Targets

    private static func parseSpecifiesTarget(
        _ item: CaptureCommandSuccess,
        in parse: CaptureParseResponse
    ) -> Bool {
        guard let blockID = item.blockID else { return false }
        if parse.items.isEmpty {
            return parse.blockID == blockID
        }
        return parse.items.contains { $0.blockID == blockID }
    }

    private static func payloadForTarget(
        _ item: CaptureCommandSuccess,
        in parse: CaptureParseResponse,
        draft _: String
    ) -> SasePayload? {
        let payloads = SasePayload.all(in: parse)
        if !parse.items.isEmpty {
            guard let blockID = item.blockID,
                let ordinal = parse.items.first(where: { $0.blockID == blockID })?.index
            else { return nil }
            return payloads.first { $0.itemIndex == ordinal }
        }
        guard payloads.count <= 1 else { return nil }
        return payloads.first
    }

    /// Insert a recipe on the target header when that item has no payload.
    /// From grammar 66, a single-line recipe goes on its own indented line
    /// beneath the header; below 66, it appends inline on the header line.
    private static func headerInsertion(
        draft: String,
        parse: CaptureParseResponse,
        item: CaptureCommandSuccess,
        text: String,
        useRecipeLine: Bool
    ) -> SaseDraftEdit? {
        guard
            let lineBounds = headerLineBounds(
                draft: draft, parse: parse, item: item)
        else { return nil }
        let contentsEnd = lineBounds.contentsEnd
        let nsDraft = draft as NSString
        let insertion: String
        let caretOffset: Int
        let machine = item.existingSaseBlock?.machine
        if text.contains("\n") {
            let head = "\n" + fenceMarker(machine: machine) + text
            insertion = head + "\n```"
            caretOffset = head.utf16.count
        } else if useRecipeLine {
            let eol = preferredEOL(in: draft)
            let indent = recipeIndent(in: nsDraft, lineStart: lineBounds.lineStart)
            insertion = eol + indent + tailMarker(machine: machine) + text
            caretOffset = insertion.utf16.count
        } else {
            let space: String
            if contentsEnd > 0 {
                let previous = nsDraft.character(at: contentsEnd - 1)
                space = (previous == 0x20 || previous == 0x09) ? "" : " "
            } else {
                space = ""
            }
            insertion = space + tailMarker(machine: machine) + text
            caretOffset = insertion.utf16.count
        }
        return SaseDraftEdit(
            replacementRange: NSRange(location: contentsEnd, length: 0),
            replacementText: insertion,
            resultingSelection: NSRange(location: contentsEnd + caretOffset, length: 0)
        )
    }

    /// UTF-16 line start and contents end of the target header line, from Bob's offsets.
    private static func headerLineBounds(
        draft: String,
        parse: CaptureParseResponse,
        item: CaptureCommandSuccess
    ) -> (lineStart: Int, contentsEnd: Int)? {
        let byteStart: Int
        if parse.items.isEmpty {
            guard let first = parse.spans.first else { return nil }
            byteStart = first.start
        } else {
            guard let blockID = item.blockID,
                let parseItem = parse.items.first(where: { $0.blockID == blockID })
            else { return nil }
            byteStart = parseItem.range.start
        }
        guard
            let utf16 = utf16Range(
                in: draft, byteRange: CaptureRange(start: byteStart, end: byteStart))
        else { return nil }
        let nsDraft = draft as NSString
        var lineStart = 0
        var contentsEnd = 0
        nsDraft.getLineStart(
            &lineStart, end: nil, contentsEnd: &contentsEnd,
            for: NSRange(location: utf16.location, length: 0)
        )
        return (lineStart: lineStart, contentsEnd: contentsEnd)
    }

    /// Matches Bob's `preferred_eol`: CRLF if present, else bare CR if present,
    /// else LF. Compared in UTF-8 bytes because Swift treats `\r\n` as one character.
    private static func preferredEOL(in draft: String) -> String {
        let bytes = Array(draft.utf8)
        let cr = UInt8(ascii: "\r")
        let lf = UInt8(ascii: "\n")
        var sawCR = false
        for index in bytes.indices {
            if bytes[index] == cr {
                if index + 1 < bytes.count, bytes[index + 1] == lf {
                    return "\r\n"
                }
                sawCR = true
            }
        }
        return sawCR ? "\r" : "\n"
    }

    /// Two ASCII spaces deeper than the header line's leading spaces/tabs.
    private static func recipeIndent(in draft: NSString, lineStart: Int) -> String {
        var index = lineStart
        while index < draft.length {
            let code = draft.character(at: index)
            guard code == 0x20 || code == 0x09 else { break }
            index += 1
        }
        return draft.substring(with: NSRange(location: lineStart, length: index - lineStart))
            + "  "
    }

    // MARK: - Tail rewrites

    /// `%sase: `, or `%sase:apollo ` when the recipe names a machine.
    private static func tailMarker(machine: String?) -> String {
        "%sase:" + (machine ?? "") + " "
    }

    /// The fence opener line, naming the machine as `sase @apollo`.
    private static func fenceMarker(machine: String?) -> String {
        guard let machine, !machine.isEmpty else { return "```sase\n" }
        return "```sase @" + machine + "\n"
    }

    /// The tail payload's draft range. A tail always holds exactly one line.
    private static func tailLineRange(
        draft: String,
        payload: SasePayload
    ) -> NSRange? {
        guard payload.isTail, payload.lines.count == 1 else { return nil }
        return payload.lines[0].draftRange
    }

    /// Rewrite a `%sase:` tail into a single-line tail or a child fence.
    /// `head` is the payload text before the caret (the whole recipe for a
    /// preload); `tail` is nil for a preload or the text after the caret
    /// for a promotion split.
    private static func tailReplacement(
        draft: String,
        payload: SasePayload,
        machine: String?,
        head: String,
        tail: String?,
        useRecipeLine: Bool
    ) -> SaseDraftEdit? {
        guard let marker = payload.tailMarkerRange,
            let lineRange = tailLineRange(draft: draft, payload: payload)
        else { return nil }
        let nsDraft = draft as NSString
        // A promotion split always becomes a fence, even when both halves
        // are single-line; only a preload can remain a tail/recipe line.
        let multiline = tail != nil || head.contains("\n")
        var start = marker.location
        var headerNewline = ""
        if multiline {
            while start > 0 {
                let previous = nsDraft.character(at: start - 1)
                guard previous == 0x20 || previous == 0x09 else { break }
                start -= 1
            }
            headerNewline = needsHeaderNewline(draft: nsDraft, before: start)
        } else if useRecipeLine,
            let headerLineStart = sharedLineStart(draft: nsDraft, before: start)
        {
            while start > headerLineStart {
                let previous = nsDraft.character(at: start - 1)
                guard previous == 0x20 || previous == 0x09 else { break }
                start -= 1
            }
            headerNewline =
                preferredEOL(in: draft) + recipeIndent(in: nsDraft, lineStart: headerLineStart)
        }
        let end = NSMaxRange(lineRange)
        guard start <= end else { return nil }
        let headMarker =
            multiline ? fenceMarker(machine: machine) : tailMarker(machine: machine)
        let closing: String
        if multiline {
            closing = (tail ?? "").isEmpty ? "\n```" : "\n" + (tail ?? "") + "\n```"
        } else {
            closing = ""
        }
        let replacement = headerNewline + headMarker + head + closing
        let range = NSRange(location: start, length: end - start)
        guard nsDraft.substring(with: range) != replacement else { return nil }
        let caret = start + (headerNewline + headMarker + head).utf16.count
        return SaseDraftEdit(
            replacementRange: range,
            replacementText: replacement,
            resultingSelection: NSRange(location: caret, length: 0)
        )
    }

    /// Returns the line's UTF-16 start when non-whitespace text precedes
    /// `offset` on the same line (an inline tail sharing line 1), or nil when
    /// the marker already sits alone on its own recipe line.
    private static func sharedLineStart(
        draft: NSString,
        before offset: Int
    ) -> Int? {
        var lineStart = 0
        draft.getLineStart(
            &lineStart, end: nil, contentsEnd: nil,
            for: NSRange(location: offset, length: 0)
        )
        let prefix = draft.substring(
            with: NSRange(location: lineStart, length: offset - lineStart))
        return prefix.trimmingCharacters(in: .whitespaces).isEmpty ? nil : lineStart
    }

    /// A fence needs its own line unless the tail already stands alone.
    private static func needsHeaderNewline(
        draft: NSString,
        before start: Int
    ) -> String {
        var lineStart = 0
        var contentsEnd = 0
        draft.getLineStart(
            &lineStart, end: nil, contentsEnd: &contentsEnd,
            for: NSRange(location: start, length: 0)
        )
        let prefix = draft.substring(
            with: NSRange(location: lineStart, length: start - lineStart))
        return prefix.trimmingCharacters(in: .whitespaces).isEmpty ? "" : "\n"
    }
}
