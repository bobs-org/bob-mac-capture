import Foundation

/// One accepted sase completion: a UTF-16 draft splice plus snippet stops
/// relative to the inserted text. The caller drives the snippet session.
public struct SaseCompletionEdit: Sendable {
    public let replacementRange: NSRange
    public let replacementText: String
    public let resultingSelection: NSRange
    public let stopsUTF16: [SnipstopPlannedStop]
    public let exitUTF16: Int
    public let command: SaseLspCommand?
    public let resultingDraft: String
}

/// Rows for the existing Capture completion menu. `sessionOpen` stays true
/// while the sase session owns Tab, arrows, and Esc, including an empty list.
public struct SaseCompletionMenuPresentation: Equatable, Sendable {
    public let rows: [CompletionRowContent]
    public let selectedIndex: Int
    public let documentation: String?
    public let sessionOpen: Bool

    public var isOpen: Bool { sessionOpen }
}

/// Order sase completion rows and map their edits in the payload's UTF-16 space.
/// `shouldRequest`, `ranked`, `matches` and the item-based `presentation` serve the
/// panel until it adopts `SaseCompletionRules` and `SaseCompletionReply`.
public enum SaseCompletion {
    public static func query(in payload: SasePayload, at position: SasePayload.Position) -> String {
        guard payload.lines.indices.contains(position.line) else { return "" }
        let line = payload.lines[position.line].text
        guard
            let utf16End = line.utf16.index(
                line.utf16.startIndex, offsetBy: position.character, limitedBy: line.utf16.endIndex),
            let end = String.Index(utf16End, within: line)
        else { return "" }
        var start = end
        while start > line.startIndex {
            let previous = line.index(before: start)
            if line[previous].isWhitespace { break }
            start = previous
        }
        return String(line[start..<end])
    }

    public static func characterBefore(
        in payload: SasePayload, at position: SasePayload.Position
    ) -> String? {
        guard payload.lines.indices.contains(position.line), position.character > 0 else {
            return nil
        }
        let line = payload.lines[position.line].text
        guard
            let utf16End = line.utf16.index(
                line.utf16.startIndex, offsetBy: position.character, limitedBy: line.utf16.endIndex),
            let end = String.Index(utf16End, within: line), end > line.startIndex
        else { return nil }
        let previous = line.index(before: end)
        return String(line[previous])
    }

    /// Latest-wins analysis can apply `#p` without a prior `#` keystroke.
    public static func shouldRequest(
        query: String,
        characterBefore: String?,
        triggerCharacters: [String],
        sessionOpen: Bool,
        explicit: Bool
    ) -> Bool {
        if explicit || sessionOpen { return true }
        if let typed = characterBefore, triggerCharacters.contains(typed) {
            return true
        }
        return triggerCharacters.contains { trigger in
            !trigger.isEmpty && query.contains(trigger)
        }
    }

    public static func ranked(
        _ items: [SaseLspCompletionItem], query: String, isTail: Bool
    ) -> [SaseLspCompletionItem] {
        items.filter { item in
            if isTail, isMultiline(item) { return false }
            return matches(item, query: query)
        }
        .sorted { lhs, rhs in
            let left = lhs.sortText ?? lhs.label
            let right = rhs.sortText ?? rhs.label
            if left != right { return left < right }
            return lhs.label < rhs.label
        }
    }

    public static func matches(_ item: SaseLspCompletionItem, query: String) -> Bool {
        if query.isEmpty { return true }
        if item.label.localizedCaseInsensitiveContains(query) { return true }
        if let filter = item.filterText, filter.localizedCaseInsensitiveContains(query) {
            return true
        }
        return false
    }

    public static func isMultiline(_ item: SaseLspCompletionItem) -> Bool {
        // `\r\n` is one Character, so compare bytes.
        ([item.insertionTemplate] + item.additionalTextEdits.map(\.newText)).contains { text in
            text.utf8.contains { $0 == UInt8(ascii: "\n") || $0 == UInt8(ascii: "\r") }
        }
    }

    /// Rows a reply may offer at its own caret: whole edits that fit this
    /// payload, in the server's order. Typed text never filters them.
    public static func fresh(
        _ items: [SaseLspCompletionItem], in payload: SasePayload,
        at position: SasePayload.Position
    ) -> [SaseLspCompletionItem] {
        guard let caret = payload.draftUTF16(at: position) else { return [] }
        return items.enumerated().filter { _, item in
            if let range = item.textEdit?.range {
                // LSP wants one line around the caret.
                guard range.start.line == position.line, range.end.line == position.line,
                    (range.start.character...range.end.character).contains(position.character)
                else { return false }
            }
            return edits(of: item, in: payload, caretUTF16: caret) != nil
        }
        .map { (offset: $0, key: $1.sortText ?? $1.label, item: $1) }
        .sorted { ($0.key, $0.offset) < ($1.key, $1.offset) }
        .map(\.item)
    }

    /// The row to select after rows change. A choice the user made outlives an
    /// exact match; a default one does not.
    public static func selectedIndex(
        in rows: [SaseCompletionRow], previous: SaseCompletionIdentity? = nil,
        wasExplicit: Bool = false
    ) -> Int? {
        let survivor = previous.flatMap { choice in rows.firstIndex { $0.identity == choice } }
        if wasExplicit, let survivor { return survivor }
        return rows.firstIndex { SaseCompletionText.isExact($0.item, typed: $0.typed) }
            ?? survivor
            ?? rows.firstIndex { $0.item.preselect }
            ?? (rows.isEmpty ? nil : 0)
    }

    /// Contiguous draft UTF-16 range. Same-line edits skip prefixes; a
    /// cross-line range includes the structural bytes between payload lines.
    public static func draftRange(for range: SaseLspRange, in payload: SasePayload) -> NSRange? {
        guard
            let start = payload.draftUTF16(
                at: .init(line: range.start.line, character: range.start.character)),
            let end = payload.draftUTF16(
                at: .init(line: range.end.line, character: range.end.character)),
            start <= end
        else { return nil }
        return NSRange(location: start, length: end - start)
    }

    private struct MappedEdit {
        let range: NSRange
        let text: String
        let isPrimary: Bool
    }

    /// Every edit of one row in draft order, or nil when any of them is
    /// unsupported, out of bounds, overlapping or multiline in a tail.
    private static func edits(
        of item: SaseLspCompletionItem, in payload: SasePayload, caretUTF16: Int
    ) -> [MappedEdit]? {
        guard item.insertTextFormat == 1 || item.insertTextFormat == 2,
            !payload.isTail || !isMultiline(item)
        else { return nil }
        var mapped: [MappedEdit] = []
        if let textEdit = item.textEdit {
            guard let range = draftRange(for: textEdit.range, in: payload) else { return nil }
            mapped.append(.init(range: range, text: textEdit.newText, isPrimary: true))
        } else {
            let caret = NSRange(location: caretUTF16, length: 0)
            guard payload.containsDraftRange(caret) else { return nil }
            mapped.append(.init(range: caret, text: item.insertionTemplate, isPrimary: true))
        }
        if item.additionalTextEdits.isEmpty { return mapped }
        for extra in item.additionalTextEdits {
            guard let range = draftRange(for: extra.range, in: payload) else { return nil }
            mapped.append(.init(range: range, text: extra.newText, isPrimary: false))
        }
        mapped.sort {
            ($0.range.location, $0.range.length) < ($1.range.location, $1.range.length)
        }
        for (left, right) in zip(mapped, mapped.dropFirst()) {
            // LSP counts two edits at one insert position as overlapping.
            guard NSMaxRange(left.range) <= right.range.location, left.range != right.range else {
                return nil
            }
        }
        return mapped
    }

    /// One splice that covers all of the row's edits, so they land and undo
    /// together. Draft text between the edits is kept byte for byte.
    public static func edit(
        item: SaseLspCompletionItem,
        payload: SasePayload,
        caretUTF16: Int,
        draft: String
    ) -> SaseCompletionEdit? {
        let nsDraft = draft as NSString
        guard let edits = edits(of: item, in: payload, caretUTF16: caretUTF16),
            let first = edits.first, let last = edits.last,
            payload.lines.allSatisfy({ line in
                NSMaxRange(line.draftRange) <= nsDraft.length
                    && nsDraft.substring(with: line.draftRange).utf8.elementsEqual(line.text.utf8)
            })
        else { return nil }

        var replacement = ""
        var stops: [SnipstopPlannedStop] = []
        var exit = 0
        var copied = first.range.location
        for edit in edits {
            replacement += nsDraft.substring(
                with: NSRange(location: copied, length: edit.range.location - copied))
            copied = NSMaxRange(edit.range)
            let prefix =
                payload.lines.first(where: { line in
                    let span = line.draftRange
                    return edit.range.location >= span.location
                        && edit.range.location <= NSMaxRange(span)
                })?.source.structuralPrefix ?? ""
            let offset = replacement.utf16.count
            if edit.isPrimary, item.insertTextFormat == 2 {
                let plan = SaseLspSnippet.parse(edit.text, structuralPrefix: prefix)
                replacement += plan.text
                stops = plan.stops.map {
                    .init(index: $0.index, location: $0.location + offset, length: $0.length)
                }
                exit = plan.exit + offset
            } else {
                replacement += SaseLspSnippet.reindent(edit.text, structuralPrefix: prefix)
                if edit.isPrimary { exit = replacement.utf16.count }
            }
        }

        let range = NSRange(
            location: first.range.location,
            length: NSMaxRange(last.range) - first.range.location)
        let selection: NSRange
        if let first = stops.first {
            selection = NSRange(
                location: range.location + first.location, length: first.length)
        } else {
            selection = NSRange(location: range.location + exit, length: 0)
        }
        return SaseCompletionEdit(
            replacementRange: range,
            replacementText: replacement,
            resultingSelection: selection,
            stopsUTF16: stops,
            exitUTF16: exit,
            command: item.command,
            resultingDraft: nsDraft.replacingCharacters(in: range, with: replacement)
        )
    }

    public static func rowContent(
        item: SaseLspCompletionItem, query: String, documentation: String?
    ) -> CompletionRowContent {
        let docs = documentation ?? item.documentation
        return CompletionRowContent(
            category: .saseBlockPayload,
            symbolName: "chevron.left.forwardslash.chevron.right",
            contextLabel: "SASE",
            primaryText: item.label,
            primaryMatchRange: completionMatchRange(in: item.label, query: query),
            secondaryText: item.detail,
            badges: [],
            accessibilityLabel: item.label,
            accessibilityHint: "Insert this SASE completion",
            detailText: docs
        )
    }

    public static func presentation(
        items: [SaseLspCompletionItem],
        selectedIndex: Int,
        query: String,
        documentation: [String: String],
        sessionOpen: Bool
    ) -> SaseCompletionMenuPresentation {
        let rows = items.map { item in
            rowContent(item: item, query: query, documentation: nil)
        }
        let index = items.isEmpty ? 0 : min(max(selectedIndex, 0), items.count - 1)
        let selectedDocs: String?
        if items.indices.contains(index) {
            let item = items[index]
            selectedDocs = documentation[item.label] ?? item.documentation
        } else {
            selectedDocs = nil
        }
        return SaseCompletionMenuPresentation(
            rows: rows,
            selectedIndex: index,
            documentation: selectedDocs,
            sessionOpen: sessionOpen
        )
    }

    /// Only selectable rows open the menu, so an empty list owns no keys.
    public static func presentation(
        rows: [SaseCompletionRow], selectedIndex: Int, documentation: String? = nil
    ) -> SaseCompletionMenuPresentation? {
        guard rows.indices.contains(selectedIndex) else { return nil }
        return SaseCompletionMenuPresentation(
            rows: rows.map(\.content),
            selectedIndex: selectedIndex,
            documentation: documentation ?? rows[selectedIndex].item.documentation,
            sessionOpen: true
        )
    }
}
