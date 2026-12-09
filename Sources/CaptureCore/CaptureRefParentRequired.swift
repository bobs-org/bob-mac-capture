import Foundation

/// One queued-reference item in a `ref_parent_required` refusal. Older Bob
/// omits the whole payload; a mistyped `insert_at` degrades to nil so the
/// rest of the failure still decodes.
public struct CaptureRefParentRequiredItem: Codable, Equatable, Sendable {
    public let item: Int
    public let url: String
    public let display: String
    public let verdict: String
    public let line: Int
    /// UTF-8 byte offset into the raw draft: the end of this item's head
    /// line. Nil for template-expanded rows (`template_row` is set); the
    /// Mac never splices into template text.
    public let insertAt: Int?

    public init(
        item: Int = 1,
        url: String = "",
        display: String = "",
        verdict: String = "",
        line: Int = 1,
        insertAt: Int? = nil
    ) {
        self.item = item
        self.url = url
        self.display = display
        self.verdict = verdict
        self.line = line
        self.insertAt = insertAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        item = (try? container.decodeIfPresent(Int.self, forKey: .item)) ?? 1
        url = (try? container.decodeIfPresent(String.self, forKey: .url)) ?? ""
        display = (try? container.decodeIfPresent(String.self, forKey: .display)) ?? ""
        verdict = (try? container.decodeIfPresent(String.self, forKey: .verdict)) ?? ""
        line = (try? container.decodeIfPresent(Int.self, forKey: .line)) ?? 1
        insertAt = (try? container.decodeIfPresent(Int.self, forKey: .insertAt)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case item
        case url
        case display
        case verdict
        case line
        case insertAt = "insert_at"
    }
}

/// Nested `ref_parent_required` object on a capture failure. Older Bob
/// omits it; a malformed value degrades to nil on the failure type.
public struct CaptureRefParentRequired: Codable, Equatable, Sendable {
    public let items: [CaptureRefParentRequiredItem]

    public init(items: [CaptureRefParentRequiredItem] = []) {
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items =
            (try? container.decode(
                CaptureLossyArray<CaptureRefParentRequiredItem>.self,
                forKey: .items
            ))?.values ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case items
    }
}
