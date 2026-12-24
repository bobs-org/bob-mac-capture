import Foundation

/// One unfinished TODO in a shown text, from `todo_marks`. Bob finds the TODOs
/// and says where they sit; the app only paints them. Ranges are half-open
/// UTF-8 byte offsets into the text the mark came with.
public struct CaptureTodoMark: Hashable, Equatable, Sendable, Decodable {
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
public struct CaptureTodoPill: Hashable, Equatable, Sendable, Decodable {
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

    private enum CodingKeys: String, CodingKey {
        case count, armed
    }
}

extension KeyedDecodingContainer {
    /// Bob's marks for one text. An older bob or a malformed value means no
    /// marks, never a lost agenda.
    func todoMarks(forKey key: Key) -> [CaptureTodoMark] {
        (try? decodeIfPresent([CaptureTodoMark].self, forKey: key)) ?? []
    }

    func todoPill(forKey key: Key) -> CaptureTodoPill? {
        (try? decodeIfPresent(CaptureTodoPill.self, forKey: key)) ?? nil
    }
}
