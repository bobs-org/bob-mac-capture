import Foundation

/// The current chapter bob selected for a `books` reference: In Progress
/// or Next first, else the first open unblocked chapter in chain order.
/// Clients must not reselect it; counts are bob's totals, not annotation
/// counts. Only the title reaches the queue caption; the rest is
/// preserved for identity and future surfaces.
public struct RefBookCurrent: Codable, Equatable, Sendable {
    public let blockID: String
    public let title: String
    public let link: String
    public let statusSymbol: String?
    public let statusName: String?

    public init(
        blockID: String,
        title: String,
        link: String,
        statusSymbol: String? = nil,
        statusName: String? = nil
    ) {
        self.blockID = blockID
        self.title = title
        self.link = link
        self.statusSymbol = statusSymbol
        self.statusName = statusName
    }

    private enum CodingKeys: String, CodingKey {
        case blockID = "block_id"
        case title
        case link
        case statusSymbol = "status_symbol"
        case statusName = "status_name"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let blockID = try container.decode(String.self, forKey: .blockID)
        let title = try container.decode(String.self, forKey: .title)
        let link = try container.decode(String.self, forKey: .link)
        guard !blockID.isEmpty, !title.isEmpty, !link.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .blockID,
                in: container,
                debugDescription: "book current needs block_id, title and link"
            )
        }
        self.blockID = blockID
        self.title = title
        self.link = link
        statusSymbol = try container.decodeIfPresent(String.self, forKey: .statusSymbol)
        statusName = try container.decodeIfPresent(String.self, forKey: .statusName)
    }
}

/// The additive `book` rollup behind one `books` reference: bob's
/// chapter totals plus the current chapter kicker. Detail rows
/// (`chapters.rows`) are deliberately not decoded here; the queue keeps
/// one row per book and never spawns `ref show` per item.
public struct RefBookSummary: Codable, Equatable, Sendable {
    /// Vault-relative book project path (`book_<id>.md`).
    public let project: String
    public let total: Int
    public let read: Int
    public let skipped: Int
    public let current: RefBookCurrent?

    public init(
        project: String,
        total: Int,
        read: Int,
        skipped: Int,
        current: RefBookCurrent? = nil
    ) {
        self.project = project
        self.total = total
        self.read = read
        self.skipped = skipped
        self.current = current
    }

    private enum CodingKeys: String, CodingKey {
        case project
        case chapters
    }

    private enum ChaptersKeys: String, CodingKey {
        case total
        case read
        case skipped
        case current
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let project = try container.decode(String.self, forKey: .project)
        let chapters = try container.nestedContainer(keyedBy: ChaptersKeys.self, forKey: .chapters)
        let total = try chapters.decode(Int.self, forKey: .total)
        let read = try chapters.decode(Int.self, forKey: .read)
        let skipped = try chapters.decode(Int.self, forKey: .skipped)
        guard !project.isEmpty, total >= 0, read >= 0, skipped >= 0 else {
            throw DecodingError.dataCorruptedError(
                forKey: ChaptersKeys.total,
                in: chapters,
                debugDescription: "book needs a project and nonnegative counts"
            )
        }
        var current: RefBookCurrent?
        do {
            current = try chapters.decodeIfPresent(RefBookCurrent.self, forKey: .current)
        } catch {
            current = nil
        }
        self.project = project
        self.total = total
        self.read = read
        self.skipped = skipped
        self.current = current
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(project, forKey: .project)
        var chapters = container.nestedContainer(keyedBy: ChaptersKeys.self, forKey: .chapters)
        try chapters.encode(total, forKey: .total)
        try chapters.encode(read, forKey: .read)
        try chapters.encode(skipped, forKey: .skipped)
        try chapters.encodeIfPresent(current, forKey: .current)
    }
}

/// Queue caption pieces for a book rollup: `read/total`, plus
/// `next <current title>` when bob names a current chapter, plus
/// `skipped N` when nonzero. Zero-chapter books and invalid counts
/// yield no kicker rather than a misleading fraction. All-read books
/// keep `total/total` while their project stays open.
public enum RefBookCaption {
    public static func kickerParts(for book: RefBookSummary?) -> [String] {
        guard let book, book.total > 0, book.read >= 0, book.skipped >= 0 else {
            return []
        }
        var parts = ["\(book.read)/\(book.total)"]
        if let current = book.current, !current.title.isEmpty {
            parts.append("next \(current.title)")
        }
        if book.skipped > 0 {
            parts.append("skipped \(book.skipped)")
        }
        return parts
    }
}
