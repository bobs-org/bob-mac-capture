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

/// Rank, filter, and map sase completion items in the payload's UTF-16 space.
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
        let text = item.textEdit?.newText ?? item.insertText ?? item.label
        return text.contains(where: { $0 == "\n" || $0 == "\r" })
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

    public static func edit(
        item: SaseLspCompletionItem,
        payload: SasePayload,
        caretUTF16: Int,
        draft: String
    ) -> SaseCompletionEdit? {
        let range: NSRange
        let template: String
        if let textEdit = item.textEdit {
            guard let mapped = draftRange(for: textEdit.range, in: payload) else { return nil }
            range = mapped
            template = textEdit.newText
        } else {
            range = NSRange(location: caretUTF16, length: 0)
            template = item.insertText ?? item.label
        }
        let nsDraft = draft as NSString
        guard range.location >= 0, NSMaxRange(range) <= nsDraft.length else { return nil }

        let prefix =
            payload.lines.first(where: { line in
                let span = line.draftRange
                return range.location >= span.location && range.location <= NSMaxRange(span)
            })?.source.structuralPrefix ?? ""

        let replacement: String
        let stops: [SnipstopPlannedStop]
        let exit: Int
        if item.insertTextFormat == 2 {
            let plan = SaseLspSnippet.parse(template, structuralPrefix: prefix)
            replacement = plan.text
            stops = plan.stops
            exit = plan.exit
        } else {
            replacement = SaseLspSnippet.reindent(template, structuralPrefix: prefix)
            stops = []
            exit = (replacement as NSString).length
        }

        let resulting = nsDraft.replacingCharacters(in: range, with: replacement)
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
            resultingDraft: resulting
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
}
