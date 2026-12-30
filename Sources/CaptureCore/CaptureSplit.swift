import Foundation

/// Bob owns item boundaries and any shared lead lines. Offsets address UTF-8 bytes.
public struct CaptureSplit: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public let index: Int
        public let range: CaptureRange
        public let context: Int
        public let text: String
        public let cursor: Int
    }

    public struct Rest: Codable, Equatable, Sendable {
        public let text: String
        public let cursor: Int
        public let count: Int
    }

    public let grammar: Int
    public let count: Int
    public let item: Item
    public let rest: Rest?

    func matches(_ input: String, cursor: Int) -> Bool {
        guard grammar > 0, count > 0, count <= input.utf8.count,
            item.index > 0, item.index <= count, item.range.isValid(in: input),
            input.hasByteBoundary(cursor)
        else { return false }

        // A singleton's range can exclude surrounding whitespace or a header.
        if count == 1 {
            return rest == nil && item.context == 0 && item.cursor == cursor
                && item.text.utf8.elementsEqual(input.utf8)
        }

        let range = item.range
        guard let rest, rest.count == count - 1, rest.count <= rest.text.utf8.count,
            rest.text.hasByteBoundary(rest.cursor), item.text.hasByteBoundary(item.context),
            item.text.hasByteBoundary(item.cursor), item.cursor >= item.context,
            item.cursor - item.context == min(max(cursor, range.start), range.end) - range.start
        else { return false }
        let source = input.utf8.dropFirst(range.start).prefix(range.end - range.start)
        return item.text.utf8.dropFirst(item.context).elementsEqual(source)
    }
}

public struct CaptureSplitRefusal: Decodable, Equatable, Sendable {
    public struct Item: Decodable, Equatable, Sendable {
        public let index: Int
        public let range: CaptureRange
    }

    public let grammar: Int
    public let count: Int
    public let item: Item?
    public let code: String
    public let message: String

    fileprivate func matches(_ input: String) -> Bool {
        guard grammar > 0, count >= 0, count <= input.utf8.count,
            !code.isEmpty, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return false }
        guard let item else { return true }
        return item.index > 0 && item.index <= count && item.range.isValid(in: input)
    }
}

public enum CaptureSplitResponse: Equatable, Sendable {
    case success(CaptureSplit)
    case refusal(CaptureSplitRefusal)

    private struct Envelope: Decodable {
        let schemaVersion: Int
        let response: CaptureSplitResponse

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case ok, item, rest
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = try fields.decode(Int.self, forKey: .schemaVersion)
            // Nullable keys must still be present, even with a one-item draft.
            if try fields.decode(Bool.self, forKey: .ok) {
                _ = try fields.decodeNil(forKey: .rest)
                response = .success(try CaptureSplit(from: decoder))
            } else {
                _ = try fields.decodeNil(forKey: .item)
                response = .refusal(try CaptureSplitRefusal(from: decoder))
            }
        }
    }

    static func decode(
        _ result: BobProcessResult, input: String, cursor: Int, using decoder: JSONDecoder
    ) throws -> Self {
        let stderr = boundedProcessText(result.stderr)
        guard result.exitStatus == 0 || (result.exitStatus == 1 && !result.stdout.isEmpty) else {
            throw BobClientError.processFailed(
                command: result.command, exitStatus: result.exitStatus, stderr: stderr
            )
        }
        guard !result.stdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: result.command, exitStatus: result.exitStatus, stderr: stderr
            )
        }
        let envelope = try? decoder.decode(Envelope.self, from: Data(result.stdout.utf8))
        if let envelope {
            guard envelope.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: result.command, expected: 1, actual: envelope.schemaVersion
                )
            }
            switch envelope.response {
            case .success(let split)
            where result.exitStatus == 0 && split.matches(input, cursor: cursor):
                return envelope.response
            case .refusal(let refusal)
            where result.exitStatus == 1 && input.hasByteBoundary(cursor)
                && refusal.matches(input):
                return envelope.response
            default:
                break
            }
        }
        throw BobClientError.malformedJSON(
            command: result.command, exitStatus: result.exitStatus, stderr: stderr,
            reason: "Invalid capture-split reply for this draft"
        )
    }
}

extension CaptureRange {
    fileprivate func isValid(in text: String) -> Bool {
        start < end && text.hasByteBoundary(start) && text.hasByteBoundary(end)
    }
}

extension String {
    // Bob accepts every scalar boundary, including between CR and LF or before
    // a combining mark. String.Index(within:) would require a whole grapheme.
    fileprivate func hasByteBoundary(_ offset: Int) -> Bool {
        guard offset >= 0, offset <= utf8.count else { return false }
        let index = utf8.index(utf8.startIndex, offsetBy: offset)
        return index.samePosition(in: unicodeScalars) != nil
    }
}
