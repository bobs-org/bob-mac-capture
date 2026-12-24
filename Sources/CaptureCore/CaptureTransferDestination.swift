import Foundation

/// The part of `capture-parse`'s `transfer` object the completion menu needs:
/// what the text after `>` names so far. Bob omits it while the address is
/// unfinished, and older Bob versions omit it altogether.
public struct CaptureParseTransfer: Codable, Equatable, Sendable {
    public struct Destination: Codable, Equatable, Sendable {
        /// Byte range in the draft, from the `@` to the end of the address.
        public let start: Int
        public let end: Int
        /// Bob's reading of the address, such as `note`, `notebook`, or
        /// `section`. A bare record is a `section`: it lands in the record's
        /// own notes.
        public let kind: String
        /// Set when the address names a task or a note bullet.
        public let blockID: String?

        public init(start: Int, end: Int, kind: String, blockID: String? = nil) {
            self.start = start
            self.end = end
            self.kind = kind
            self.blockID = blockID
        }

        private enum CodingKeys: String, CodingKey {
            case start
            case end
            case kind
            case blockID = "block_id"
        }
    }

    public let destination: Destination?

    public init(destination: Destination? = nil) {
        self.destination = destination
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        destination =
            (try? container.decodeIfPresent(Destination.self, forKey: .destination)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case destination
    }
}

extension CaptureParseResponse {
    /// Whether the caret is inside the address after a `>`.
    public func transferDestinationContains(cursorUTF8 cursor: Int) -> Bool {
        spans.contains {
            $0.kind == "transfer_destination" && cursor >= $0.start && cursor <= $0.end
        }
    }

    /// Whether typing at the caret is still narrowing a record or a section
    /// after `>`, so its menu should follow. Bob answers those two quickly.
    /// A bare route would search the whole vault on every key, and an address
    /// with a block ID would open the task picker over finished text.
    public func transferDestinationNarrowsMenu(cursorUTF8 cursor: Int) -> Bool {
        ([transfer] + items.map(\.transfer)).contains { transfer in
            guard let destination = transfer?.destination else { return false }
            return destination.kind == "section" && destination.blockID == nil
                && destination.end == cursor
        }
    }
}

extension CaptureCompletionResponse {
    /// Whether the text after `>` already says what a row would insert. Such a
    /// menu has nothing left to offer, and leaving it open would cost an extra
    /// Return before the capture.
    public func finishesTransferDestination(typed: String) -> Bool {
        guard !typed.isEmpty else { return false }
        switch context {
        case "record_target":
            return candidates.contains { $0.replacement == typed }
        case "section":
            // `#future-work` and `#"Future Work"` both name `Future Work`, and
            // a create row only repeats what was typed.
            let folded = Self.foldedHeading(typed)
            return candidates.contains {
                $0.creates || Self.foldedHeading($0.replacement) == folded
            }
        default:
            return false
        }
    }

    private static func foldedHeading(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}
