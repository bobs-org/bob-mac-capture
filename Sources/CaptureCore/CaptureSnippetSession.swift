import Foundation

/// Coordinate system used by a rich snippet expansion plan.
public enum SnipstopOffsetEncoding: String, Codable, Sendable, Equatable {
    case scalar
    case utf8
    case utf16
}

/// Text, selections, and exit produced by ``SnipstopExpansionPlanner``.
public struct SnipstopRichExpansionPlan: Equatable, Sendable {
    public let text: String
    public let stops: [SnipstopPlannedStop]
    public let exit: Int
    public let encoding: SnipstopOffsetEncoding

    public init(
        text: String,
        stops: [SnipstopPlannedStop],
        exit: Int,
        encoding: SnipstopOffsetEncoding
    ) {
        self.text = text
        self.stops = stops
        self.exit = exit
        self.encoding = encoding
    }
}

/// Plans snippet placeholders in scalar, UTF-8, or UTF-16 offsets.
///
/// Matches `snipstop-core` `plan_rich_snippet_expansion`: `$1`, `${1:default}`,
/// escaped `\$` / `\}`, first-occurrence-only repeated stops, and last-visited
/// numeric-order exit coalescing.
public enum SnipstopExpansionPlanner {
    /// Plan `template` in `encoding`. Continuation-line indent is off by default
    /// so Capture's UTF-16 session traces match the vendored golden vectors.
    public static func planRich(
        template: String,
        encoding: SnipstopOffsetEncoding,
        lineIndent: String = "",
        indentContinuationLines: Bool = false,
        lspEscapes: Bool = false
    ) -> SnipstopRichExpansionPlan {
        let bytes = Array(template.utf8)
        var text = ""
        var stops: [Int: (location: Int, length: Int)] = [:]
        var cursor = 0
        var explicitExit: Int?

        while cursor < bytes.count {
            if bytes[cursor] == UInt8(ascii: "\\") {
                if lspEscapes, cursor + 1 < bytes.count {
                    let next = bytes[cursor + 1]
                    if next == UInt8(ascii: "\\") || next == UInt8(ascii: "}")
                        || next == UInt8(ascii: "$")
                    {
                        text.append(Character(Unicode.Scalar(next)))
                        cursor += 2
                        continue
                    }
                }
                let start = cursor
                while cursor < bytes.count && bytes[cursor] == UInt8(ascii: "\\") {
                    cursor += 1
                }
                let slashCount = cursor - start
                if cursor < bytes.count && bytes[cursor] == UInt8(ascii: "$") {
                    text += String(repeating: "\\", count: slashCount / 2)
                    if slashCount % 2 == 1 {
                        text += "$"
                        cursor += 1
                        continue
                    }
                } else {
                    text += utf8Slice(bytes, start: start, end: cursor)
                    continue
                }
            }

            if cursor < bytes.count && bytes[cursor] == UInt8(ascii: "$") {
                if let parsed = parsePlaceholder(bytes, start: cursor) {
                    let location = text.unicodeScalars.count
                    let value = parsed.defaultValue ?? ""
                    let length = value.unicodeScalars.count
                    if parsed.index == 0 {
                        if explicitExit == nil {
                            explicitExit = location
                        }
                    } else if stops[parsed.index] == nil {
                        stops[parsed.index] = (location, length)
                    }
                    text += value
                    cursor = parsed.end
                    continue
                }
            }

            let rest = String(decoding: bytes[cursor...], as: UTF8.self)
            guard let scalar = rest.unicodeScalars.first else {
                break
            }
            text.unicodeScalars.append(scalar)
            cursor += scalar.utf8.count
        }

        if indentContinuationLines && !lineIndent.isEmpty && text.utf8.contains(10) {
            let before = text
            text = reindent(before, structuralPrefix: lineIndent)
            let indentLen = lineIndent.unicodeScalars.count
            for key in stops.keys {
                let pair = stops[key]!
                let start =
                    pair.location
                    + newlinesBefore(in: before, scalarOffset: pair.location) * indentLen
                let end = pair.location + pair.length
                let newEnd =
                    end + newlinesBefore(in: before, scalarOffset: end) * indentLen
                stops[key] = (start, newEnd - start)
            }
            if let exit = explicitExit {
                explicitExit =
                    exit + newlinesBefore(in: before, scalarOffset: exit) * indentLen
            }
        }

        if stops.isEmpty && explicitExit == nil {
            let exit = encodeOffset(
                text, scalarOffset: text.unicodeScalars.count, encoding: encoding)
            return SnipstopRichExpansionPlan(
                text: text, stops: [], exit: exit, encoding: encoding)
        }

        let scalarCount = text.unicodeScalars.count
        let scalarExit = explicitExit ?? scalarCount
        var lastStopEndsAtExit = false
        if let maxIndex = stops.keys.max(), let last = stops[maxIndex] {
            lastStopEndsAtExit =
                last.location + last.length == scalarExit && scalarExit == scalarCount
        }
        var planned = stops.keys.sorted().map { index in
            let pair = stops[index]!
            return SnipstopPlannedStop(
                index: index, location: pair.location, length: pair.length)
        }
        if !lastStopEndsAtExit {
            planned.append(
                SnipstopPlannedStop(index: 0, location: scalarExit, length: 0))
        }

        planned = planned.map { stop in
            let encodedStart = encodeOffset(
                text, scalarOffset: stop.location, encoding: encoding)
            let encodedEnd = encodeOffset(
                text, scalarOffset: stop.location + stop.length, encoding: encoding)
            return SnipstopPlannedStop(
                index: stop.index,
                location: encodedStart,
                length: max(0, encodedEnd - encodedStart)
            )
        }

        let encodedExit = encodeOffset(text, scalarOffset: scalarExit, encoding: encoding)
        return SnipstopRichExpansionPlan(
            text: text, stops: planned, exit: encodedExit, encoding: encoding)
    }

    private struct ParsedPlaceholder {
        let end: Int
        let index: Int
        let defaultValue: String?
    }

    private static func parsePlaceholder(
        _ bytes: [UInt8], start: Int
    ) -> ParsedPlaceholder? {
        guard start < bytes.count, bytes[start] == UInt8(ascii: "$") else {
            return nil
        }
        var cursor = start + 1
        if cursor < bytes.count && bytes[cursor] == UInt8(ascii: "{") {
            cursor += 1
            let digitsStart = cursor
            while cursor < bytes.count && isASCIIDigit(bytes[cursor]) {
                cursor += 1
            }
            guard digitsStart != cursor,
                cursor < bytes.count,
                bytes[cursor] == UInt8(ascii: ":")
            else {
                return nil
            }
            let indexText = utf8Slice(bytes, start: digitsStart, end: cursor)
            guard let index = Int(indexText) else {
                return nil
            }
            cursor += 1
            var defaultValue = ""
            while cursor < bytes.count {
                if bytes[cursor] == UInt8(ascii: "}") {
                    return ParsedPlaceholder(
                        end: cursor + 1, index: index, defaultValue: defaultValue)
                }
                if bytes[cursor] == UInt8(ascii: "\\") && cursor + 1 < bytes.count {
                    let next = bytes[cursor + 1]
                    if next == UInt8(ascii: "\\")
                        || next == UInt8(ascii: "}")
                        || next == UInt8(ascii: "$")
                    {
                        defaultValue.append(Character(Unicode.Scalar(next)))
                        cursor += 2
                        continue
                    }
                    defaultValue.append("\\")
                    cursor += 1
                    continue
                }
                let rest = String(decoding: bytes[cursor...], as: UTF8.self)
                guard let scalar = rest.unicodeScalars.first else {
                    return nil
                }
                defaultValue.unicodeScalars.append(scalar)
                cursor += scalar.utf8.count
            }
            return nil
        }
        let digitsStart = cursor
        while cursor < bytes.count && isASCIIDigit(bytes[cursor]) {
            cursor += 1
        }
        guard digitsStart != cursor else {
            return nil
        }
        let indexText = utf8Slice(bytes, start: digitsStart, end: cursor)
        guard let index = Int(indexText) else {
            return nil
        }
        return ParsedPlaceholder(end: cursor, index: index, defaultValue: nil)
    }

    private static func encodeOffset(
        _ text: String,
        scalarOffset: Int,
        encoding: SnipstopOffsetEncoding
    ) -> Int {
        let prefix = String(text.unicodeScalars.prefix(scalarOffset))
        switch encoding {
        case .scalar:
            return scalarOffset
        case .utf8:
            return prefix.utf8.count
        case .utf16:
            return prefix.utf16.count
        }
    }

    static func reindent(_ text: String, structuralPrefix: String) -> String {
        text.replacingOccurrences(of: "\n", with: "\n" + structuralPrefix, options: .literal)
    }

    private static func newlinesBefore(in text: String, scalarOffset: Int) -> Int {
        text.unicodeScalars.prefix(scalarOffset).filter { $0 == "\n" }.count
    }

    private static func isASCIIDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }

    private static func utf8Slice(_ bytes: [UInt8], start: Int, end: Int) -> String {
        String(decoding: bytes[start..<end], as: UTF8.self)
    }
}

/// One tabstop in the flat, document-ordered stop list, tagged with the
/// session that produced it and the planner's numbered index.
public struct CaptureSnippetStop: Equatable, Sendable {
    public let offset: Int
    public let length: Int
    public let stopIndex: Int
    public let session: UInt32

    public init(offset: Int, length: Int, stopIndex: Int, session: UInt32) {
        self.offset = offset
        self.length = length
        self.stopIndex = stopIndex
        self.session = session
    }

    /// What selecting this stop selects.
    public var range: NSRange {
        NSRange(location: offset, length: length)
    }
}

/// The document span of one live expansion.
public struct CaptureSnippetSpan: Equatable, Sendable {
    public let id: UInt32
    public let start: Int
    public let end: Int

    public init(id: UInt32, start: Int, end: Int) {
        self.id = id
        self.start = start
        self.end = end
    }
}

/// Footer / VoiceOver copy for the active numbered field.
public struct CaptureSnippetFieldIndicator: Equatable, Sendable {
    public let current: Int
    public let total: Int

    public init(current: Int, total: Int) {
        self.current = current
        self.total = total
    }

    public var accessibilityLabel: String {
        "Field \(current) of \(total)"
    }

    public var footerCapsule: String {
        "⇥ \(current)/\(total)"
    }
}

/// Nested snippet session: one flat ordered stop list with a single cursor.
/// An empty `stops` list is the canonical inactive state.
public struct CaptureSnippetSession: Equatable, Sendable {
    public static let schemaVersion: UInt32 = 1
    public static let maxSessionDepth = 8

    public private(set) var schemaVersion: UInt32
    public private(set) var stops: [CaptureSnippetStop]
    public private(set) var index: Int
    public private(set) var sessions: [CaptureSnippetSpan]
    public private(set) var nextSessionId: UInt32

    public init(
        schemaVersion: UInt32 = CaptureSnippetSession.schemaVersion,
        stops: [CaptureSnippetStop] = [],
        index: Int = 0,
        sessions: [CaptureSnippetSpan] = [],
        nextSessionId: UInt32 = 0
    ) {
        self.schemaVersion = schemaVersion
        self.stops = stops
        self.index = index
        self.sessions = sessions
        self.nextSessionId = nextSessionId
    }

    public static func empty() -> CaptureSnippetSession {
        CaptureSnippetSession()
    }

    public var isActive: Bool {
        !stops.isEmpty
    }

    public var currentStop: CaptureSnippetStop? {
        guard isActive, index >= 0, index < stops.count else {
            return nil
        }
        return stops[index]
    }

    /// Non-nil only while a positive numbered stop (`stopIndex >= 1`) remains
    /// and is current. `total` is the current session's highest numbered stop.
    public var fieldIndicator: CaptureSnippetFieldIndicator? {
        guard isActive, let current = currentStop, current.stopIndex >= 1 else {
            return nil
        }
        let numbered = stops.filter {
            $0.session == current.session && $0.stopIndex >= 1
        }
        guard let total = numbered.map(\.stopIndex).max() else {
            return nil
        }
        return CaptureSnippetFieldIndicator(current: current.stopIndex, total: total)
    }

    /// Apply a new expansion over document range `[rangeStart, rangeEnd)`.
    /// Nests when the range is fully contained in the innermost session.
    public mutating func expandRich(
        rangeStart: Int, rangeEnd: Int, stops planned: [SnipstopPlannedStop]
    ) {
        let contained =
            sessions.last.map {
                rangeStart >= $0.start && rangeEnd <= $0.end
            } ?? false
        if planned.isEmpty {
            if !contained {
                self = .empty()
            }
            return
        }
        let sessionId = nextSessionId
        let newSpan = CaptureSnippetSpan(
            id: sessionId, start: rangeStart, end: rangeEnd)
        let newStops = planned.map { stop in
            CaptureSnippetStop(
                offset: rangeStart + stop.location,
                length: stop.length,
                stopIndex: stop.index,
                session: sessionId
            )
        }
        if contained {
            let insertAt = index + 1
            stops.insert(contentsOf: newStops, at: insertAt)
            index = insertAt
            sessions.append(newSpan)
        } else {
            stops = newStops
            index = 0
            sessions = [newSpan]
        }
        nextSessionId = sessionId + 1
        if sessions.count > Self.maxSessionDepth, let outermost = sessions.first {
            removeSession(outermost.id)
        }
    }

    /// Move to the next stop. Advancing off the last stop clears the session.
    @discardableResult
    public mutating func advance() -> Int? {
        guard isActive else {
            return nil
        }
        if index + 1 < stops.count {
            index += 1
            return stops[index].offset
        }
        self = .empty()
        return nil
    }

    /// Move to the previous stop. Retreating at the first stop leaves the
    /// session active and reports no target.
    @discardableResult
    public mutating func retreat() -> Int? {
        guard isActive, index > 0 else {
            return nil
        }
        index -= 1
        return stops[index].offset
    }

    /// Remap stored offsets for a document edit `[editStart, editEnd)` that
    /// inserted `insertedLen` units. Zero-length stops are sticky-right;
    /// ranged stops and session spans use sticky-left starts / sticky-right ends.
    public mutating func applyEdit(editStart: Int, editEnd: Int, insertedLen: Int) {
        guard isActive else {
            return
        }
        let start = min(editStart, editEnd)
        let end = max(editStart, editEnd)
        stops = stops.map { stop in
            if stop.length == 0 {
                let offset = Self.remapStickyRight(
                    offset: stop.offset, editStart: start, editEnd: end,
                    insertedLen: insertedLen)
                return CaptureSnippetStop(
                    offset: offset, length: 0, stopIndex: stop.stopIndex,
                    session: stop.session)
            }
            let oldStart = stop.offset
            let oldEnd = oldStart + stop.length
            let newStart = Self.remapStickyLeft(
                offset: oldStart, editStart: start, editEnd: end,
                insertedLen: insertedLen)
            let newEnd = Self.remapStickyRight(
                offset: oldEnd, editStart: start, editEnd: end,
                insertedLen: insertedLen)
            return CaptureSnippetStop(
                offset: newStart,
                length: max(0, newEnd - newStart),
                stopIndex: stop.stopIndex,
                session: stop.session
            )
        }
        sessions = sessions.map { session in
            CaptureSnippetSpan(
                id: session.id,
                start: Self.remapStickyLeft(
                    offset: session.start, editStart: start, editEnd: end,
                    insertedLen: insertedLen),
                end: Self.remapStickyRight(
                    offset: session.end, editStart: start, editEnd: end,
                    insertedLen: insertedLen)
            )
        }
        let stale = sessions.filter { session in
            session.end <= session.start
                || !stops.contains(where: { $0.session == session.id })
        }.map(\.id)
        for sessionId in stale {
            guard isActive else {
                break
            }
            removeSession(sessionId)
        }
    }

    /// End every innermost snippet that `selection` is no longer inside. Both
    /// ends of a snippet still count as inside. Leaving only an inner snippet
    /// resumes the outer one at the field that held it.
    public mutating func leave(outside selection: NSRange) {
        while let span = sessions.last,
            selection.location < span.start || NSMaxRange(selection) > span.end
        {
            removeSession(span.id)
        }
    }

    /// Tab: the next stop that would move `selection`, or nil when the key is
    /// free for something else. Running out of stops ends the snippet. A
    /// default that is still fully selected then collapses to its end.
    public mutating func tab(selection: NSRange) -> NSRange? {
        leave(outside: selection)
        var finished = currentStop
        while advance() != nil, let stop = currentStop {
            if stop.range != selection {
                return stop.range
            }
            finished = stop
        }
        guard let finished, finished.length > 0, finished.range == selection else {
            return nil
        }
        return NSRange(location: NSMaxRange(finished.range), length: 0)
    }

    /// Shift-Tab: the previous stop that would move `selection`, or nil when
    /// there is none. Nil leaves the snippet on its current field.
    public mutating func shiftTab(selection: NSRange) -> NSRange? {
        leave(outside: selection)
        var earlier = self
        while earlier.retreat() != nil, let stop = earlier.currentStop {
            if stop.range != selection {
                self = earlier
                return stop.range
            }
        }
        return nil
    }

    /// Record an edit that wrote `inserted` over `range`, in UTF-16 units.
    /// Text typed right after a snippet ends it, unless that text still fills
    /// the numbered field it ends with. A new row never fills a field.
    public mutating func noteEdit(replacing range: NSRange, with inserted: String) {
        noteEdit(
            replacing: range, insertedLen: inserted.utf16.count,
            startsNewRow: inserted.utf16.first.map(Self.isLineBreak) ?? false)
    }

    /// Record the one edit that turned `oldText` into `newText`. Repeated
    /// characters leave more than one place for it. `caret`, the UTF-16 caret
    /// after the edit, picks one; without it the rightmost place wins.
    public mutating func reconcile(oldText: String, newText: String, caret: Int? = nil) {
        guard isActive else {
            return
        }
        let old = Array(oldText.utf16)
        let new = Array(newText.utf16)
        guard old != new else {
            return
        }
        let shorter = min(old.count, new.count)
        var prefix = 0
        while prefix < shorter, old[prefix] == new[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < shorter, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }
        var start = prefix
        if prefix + suffix > shorter {
            if let caret {
                let editStart = caret - max(0, new.count - old.count)
                start = min(max(editStart, shorter - suffix), prefix)
            }
            suffix = shorter - start
        }
        noteEdit(
            replacing: NSRange(location: start, length: old.count - suffix - start),
            insertedLen: new.count - suffix - start,
            startsNewRow: start < new.count && Self.isLineBreak(new[start]))
    }

    private mutating func noteEdit(
        replacing range: NSRange, insertedLen: Int, startsNewRow: Bool
    ) {
        if range.length == 0, insertedLen > 0 {
            while let span = sessions.last, span.end == range.location {
                if !startsNewRow, let stop = currentStop, stop.session == span.id,
                    stop.stopIndex >= 1, NSMaxRange(stop.range) == range.location
                {
                    break
                }
                removeSession(span.id)
            }
        }
        applyEdit(
            editStart: range.location, editEnd: NSMaxRange(range), insertedLen: insertedLen)
    }

    private static func isLineBreak(_ unit: UInt16) -> Bool {
        unit == 0x0A || unit == 0x0D
    }

    public mutating func clear() {
        self = .empty()
    }

    private mutating func removeSession(_ sessionId: UInt32) {
        let oldIndex = index
        var newStops: [CaptureSnippetStop] = []
        newStops.reserveCapacity(stops.count)
        var newIndex: Int?
        for (i, stop) in stops.enumerated() {
            if stop.session == sessionId {
                continue
            }
            newStops.append(stop)
            if i <= oldIndex {
                newIndex = newStops.count - 1
            }
        }
        if newStops.isEmpty {
            self = .empty()
            return
        }
        sessions.removeAll { $0.id == sessionId }
        stops = newStops
        index = newIndex ?? 0
    }

    private static func remapStickyRight(
        offset: Int, editStart: Int, editEnd: Int, insertedLen: Int
    ) -> Int {
        if offset < editStart {
            return offset
        }
        if offset >= editEnd {
            return offset - (editEnd - editStart) + insertedLen
        }
        return editStart + insertedLen
    }

    private static func remapStickyLeft(
        offset: Int, editStart: Int, editEnd: Int, insertedLen: Int
    ) -> Int {
        if offset <= editStart {
            return offset
        }
        if offset >= editEnd {
            return offset - (editEnd - editStart) + insertedLen
        }
        return editStart
    }
}
