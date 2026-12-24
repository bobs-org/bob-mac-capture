import Foundation

/// One unfinished TODO in a shown text, from `todo_marks`. Bob finds the TODOs
/// and says where they sit; the app only paints them. Ranges are half-open
/// UTF-8 byte offsets into the text the mark came with.
public struct CaptureTodoMark: Hashable, Equatable, Sendable, Codable {
    /// The marker: `TODO:`, `TODO(bryan):`, or a row that says only `TODO`.
    public let header: Range<Int>
    /// The parts of the text after it that turn warm.
    public let bodies: [Range<Int>]
    /// The TODO sits in a closed task, so it is drawn faded.
    public let faded: Bool

    public init(header: Range<Int>, bodies: [Range<Int>] = [], faded: Bool = false) {
        self.header = header
        self.bodies = bodies
        self.faded = faded
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        header = try Self.range(container.decode([Int].self, forKey: .header))
        bodies = try (container.decodeIfPresent([[Int]].self, forKey: .bodies) ?? [])
            .map(Self.range)
        faded = try container.decodeIfPresent(Bool.self, forKey: .faded) ?? false
    }

    /// Writes the byte pairs Bob sends, and `faded` only when it is set.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode([header.lowerBound, header.upperBound], forKey: .header)
        try container.encode(bodies.map { [$0.lowerBound, $0.upperBound] }, forKey: .bodies)
        if faded {
            try container.encode(true, forKey: .faded)
        }
    }

    private static func range(_ pair: [Int]) throws -> Range<Int> {
        guard pair.count == 2, pair[0] >= 0, pair[0] < pair[1] else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: [], debugDescription: "Not a byte range: \(pair)"))
        }
        return pair[0]..<pair[1]
    }

    /// The mark after `bytes` were cut off the front of its text. Nil when the
    /// header was cut into, because a mark without its header means nothing.
    func shifted(by bytes: Int) -> CaptureTodoMark? {
        guard header.lowerBound >= bytes else {
            return nil
        }
        return CaptureTodoMark(
            header: (header.lowerBound - bytes)..<(header.upperBound - bytes),
            bodies: bodies.filter { $0.lowerBound >= bytes }
                .map { ($0.lowerBound - bytes)..<($0.upperBound - bytes) },
            faded: faded
        )
    }

    /// `marks` for `shown`, which is `source` with something cut off its front.
    /// A text that is not such a tail keeps no marks.
    static func marks(
        _ marks: [CaptureTodoMark], of source: String, onTail shown: String
    ) -> [CaptureTodoMark] {
        guard !marks.isEmpty, source.utf8.count >= shown.utf8.count,
            source.utf8.suffix(shown.utf8.count).elementsEqual(shown.utf8)
        else {
            return []
        }
        let cut = source.utf8.count - shown.utf8.count
        return cut == 0 ? marks : marks.compactMap { $0.shifted(by: cut) }
    }

    private enum CodingKeys: String, CodingKey {
        case header = "header_range"
        case bodies = "body_ranges"
        case faded
    }
}

/// The pill after a task's title, from `todo`: how many TODOs the whole task
/// still has, and whether it is an open `#agent` task.
public struct CaptureTodoPill: Hashable, Equatable, Sendable, Codable {
    public let count: Int
    public let armed: Bool

    public init(count: Int, armed: Bool = false) {
        self.count = count
        self.armed = armed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        count = try container.decode(Int.self, forKey: .count)
        armed = try container.decodeIfPresent(Bool.self, forKey: .armed) ?? false
        guard count > 0 else {
            throw DecodingError.dataCorruptedError(
                forKey: .count, in: container, debugDescription: "A pill needs a TODO")
        }
    }

    /// `TODO 2`, or `⚠ TODO 2` when armed. `U+FE0E` keeps the sign text, never
    /// the emoji.
    public var text: String {
        armed ? "⚠\u{FE0E} TODO \(count)" : "TODO \(count)"
    }

    public var accessibilityLabel: String {
        let todos = count == 1 ? "1 TODO" : "\(count) TODOs"
        return armed ? "#agent task with \(todos)" : todos
    }

    /// `label` with `pill` spelled out, so nothing depends on its color.
    public static func spoken(_ label: String, _ pill: CaptureTodoPill?) -> String {
        guard let pill else {
            return label
        }
        return "\(label), \(pill.accessibilityLabel)"
    }

    private enum CodingKeys: String, CodingKey {
        case count, armed
    }
}

/// What a piece of text is to a TODO that Bob marked.
public enum CaptureTodoPart: Hashable, Sendable {
    case header(faded: Bool)
    case body(faded: Bool)
}

/// One part of a mark, placed in the text it belongs to.
public struct CaptureTodoRange: Equatable, Sendable {
    public let part: CaptureTodoPart
    public let range: Range<String.Index>

    public init(part: CaptureTodoPart, range: Range<String.Index>) {
        self.part = part
        self.range = range
    }
}

/// The parts of `marks` in text order, checked against the exact `text`. A mark
/// is dropped when its header is out of bounds, splits a character, or starts
/// before the last part ended, and so is such a part of a body. Bad marks cost
/// paint and nothing else.
public func validatedTodoRanges(
    in text: String, marks: [CaptureTodoMark]
) -> [CaptureTodoRange] {
    var ranges: [CaptureTodoRange] = []
    var end = 0
    func add(_ bytes: Range<Int>, _ part: CaptureTodoPart) -> Bool {
        guard bytes.lowerBound >= end, !bytes.isEmpty,
            let range = stringRange(in: text, start: bytes.lowerBound, end: bytes.upperBound)
        else {
            return false
        }
        ranges.append(CaptureTodoRange(part: part, range: range))
        end = bytes.upperBound
        return true
    }
    for mark in marks where add(mark.header, .header(faded: mark.faded)) {
        for body in mark.bodies {
            _ = add(body, .body(faded: mark.faded))
        }
    }
    return ranges
}

extension Array where Element == CaptureTodoRange {
    public var headers: [CaptureTodoRange] {
        filter { todo in
            if case .header = todo.part { return true }
            return false
        }
    }

    /// These parts for the draft editor, where the text after a header keeps
    /// off every piece of capture syntax: a link, tag, or placeholder there has
    /// its own color. A recipe's payload span covers prose and syntax alike, so
    /// it takes nothing away. `spans` are in text order, as
    /// `validatedSpanRanges` returns them.
    public func outsideSyntax(_ spans: [ValidatedCaptureSpan]) -> [CaptureTodoRange] {
        let syntax = spans.filter { $0.span.kind != "sase_block_payload" && !$0.range.isEmpty }
        return flatMap { todo -> [CaptureTodoRange] in
            guard case .body = todo.part else {
                return [todo]
            }
            var kept: [CaptureTodoRange] = []
            var start = todo.range.lowerBound
            for item in syntax where item.range.overlaps(todo.range) {
                if start < item.range.lowerBound {
                    kept.append(
                        CaptureTodoRange(part: todo.part, range: start..<item.range.lowerBound))
                }
                start = Swift.max(start, item.range.upperBound)
            }
            if start < todo.range.upperBound {
                kept.append(
                    CaptureTodoRange(part: todo.part, range: start..<todo.range.upperBound))
            }
            return kept
        }
    }
}

extension KeyedDecodingContainer {
    /// Bob's marks for one text. An older bob or a malformed value means no
    /// marks, never a lost row or reply.
    func todoMarks(forKey key: Key) -> [CaptureTodoMark] {
        (try? decodeIfPresent([CaptureTodoMark].self, forKey: key)) ?? []
    }

    func todoPill(forKey key: Key) -> CaptureTodoPill? {
        (try? decodeIfPresent(CaptureTodoPill.self, forKey: key)) ?? nil
    }
}
