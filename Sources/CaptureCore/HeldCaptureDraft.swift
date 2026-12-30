import Foundation

/// The original editor state stays intact until the isolated item is resolved.
/// The selection belongs to the original NSTextView and uses UTF-16.
public struct HeldCaptureDraft: Codable, Equatable, Sendable {
    public let original: String
    public let selection: NSRange
    public let templateOrigin: String?
    public let split: CaptureSplit

    public init?(
        original: String, selection: NSRange, templateOrigin: String?, split: CaptureSplit
    ) {
        guard selection.length == 0,
            let cursor = utf8Offset(in: original, utf16Offset: selection.location),
            split.rest != nil, split.matches(original, cursor: cursor)
        else { return nil }
        self.original = original
        self.selection = selection
        self.templateOrigin = templateOrigin
        self.split = split
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        guard
            let held = try Self(
                original: fields.decode(String.self, forKey: .original),
                selection: fields.decode(NSRange.self, forKey: .selection),
                templateOrigin: fields.decodeIfPresent(String.self, forKey: .templateOrigin),
                split: fields.decode(CaptureSplit.self, forKey: .split)
            )
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .split, in: fields, debugDescription: "Invalid held capture draft"
            )
        }
        self = held
    }

    /// Both initializers require a bulk split.
    public var rest: CaptureSplit.Rest { split.rest! }

    public enum Recovery: Equatable, Sendable {
        case joined(text: String, selection: NSRange, templateOrigin: String?)
        case isolated(text: String, held: HeldCaptureDraft, message: String)
    }

    /// Only an unchanged item or an explicit choice to abandon edits can use this.
    public var revert: Recovery {
        .joined(text: original, selection: selection, templateOrigin: templateOrigin)
    }

    /// The answer that needs no proof: the item is unchanged, or nothing is left of it.
    public func rejoinWithoutProof(_ edited: String) -> Recovery? {
        if edited.utf8.elementsEqual(split.item.text.utf8) { return revert }
        if edited.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return joined(rest.text, cursor: rest.cursor)
        }
        return nil
    }

    /// Ask Bob once on Back, never on each edit. The caller can retain or stash
    /// an isolated result exactly as it stands, including edits to the header.
    public func rejoin(
        _ edited: String,
        using resplit: (String, Int) async throws -> CaptureSplitResponse
    ) async -> Recovery {
        let item = split.item
        if let settled = rejoinWithoutProof(edited) { return settled }
        func isolated(_ reason: String) -> Recovery {
            .isolated(
                text: edited, held: self,
                message: "\(reason) Fix the item or revert it to bring back all captures."
            )
        }
        guard edited.utf8.starts(with: item.text.utf8.prefix(item.context)) else {
            return isolated("The shared header changed.")
        }

        let body = edited.utf8.dropFirst(item.context)
        let start = item.range.start
        var bytes = Array(original.utf8)
        bytes.replaceSubrange(start..<item.range.end, with: body)
        let candidate = String(decoding: bytes, as: UTF8.self)
        do {
            switch try await resplit(candidate, start) {
            case .refusal(let refusal):
                return isolated(refusal.message)
            case .success(let proof):
                guard proof.matches(candidate, cursor: start),
                    proof.count == split.count, proof.item.index == item.index,
                    proof.item.range == CaptureRange(start: start, end: start + body.count),
                    proof.item.text.utf8.elementsEqual(edited.utf8),
                    let remaining = proof.rest, remaining.text.utf8.elementsEqual(rest.text.utf8)
                else {
                    return isolated("Rejoining would change another capture.")
                }
                return joined(candidate, cursor: proof.item.range.end)
            }
        } catch {
            return isolated("Bob couldn’t verify the combined draft.")
        }
    }

    private func joined(_ text: String, cursor: Int) -> Recovery {
        let prefix = String(decoding: text.utf8.prefix(cursor), as: UTF8.self)
        let caret = NSRange(location: prefix.utf16.count, length: 0)
        return .joined(text: text, selection: caret, templateOrigin: templateOrigin)
    }
}
