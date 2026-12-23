import Foundation

/// One change that vault sync set aside, as `bob conflicts` lists it. Only the
/// fields the badge and the idle band draw are kept. Bob decides what counts;
/// this app never reads a note or a diff to learn more.
public struct ConflictItem: Decodable, Equatable, Sendable {
    public let id: String
    /// Bob's name for what happened. `missing` is a task that is gone.
    public let change: String?
    /// Vault-relative path of the note or file.
    public let path: String
    public let title: String

    public init(id: String, change: String? = nil, path: String, title: String) {
        self.id = id
        self.change = change
        self.path = path
        self.title = title
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        change = container.text(.change)
        path = container.text(.path) ?? ""
        title = container.text(.title) ?? container.text(.path) ?? id
    }

    /// The note's name without its folder and `.md`, or a file's full name.
    public var noteName: String {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        return name.hasSuffix(".md") ? String(name.dropLast(3)) : name
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case change
        case path
        case title
    }
}

/// `bob conflicts -f json`, schema 1. Unknown fields, kinds, and changes are
/// accepted, and an item without an ID is skipped rather than failing the list.
/// Times that move on every sync are left out, so two reports are equal exactly
/// when they would be drawn the same.
public struct ConflictReport: Decodable, Equatable, Sendable, SchemaVersioned {
    public let ok: Bool
    public let schemaVersion: Int
    public let openCount: Int
    /// Sync stopped until somebody finishes a merge by hand.
    public let halted: Bool
    public let haltReason: String?
    /// Only an `https` page: anything else is dropped, never opened.
    public let runbook: URL?
    public let items: [ConflictItem]

    public init(
        openCount: Int = 0,
        halted: Bool = false,
        haltReason: String? = nil,
        runbook: URL? = nil,
        items: [ConflictItem] = []
    ) {
        ok = true
        schemaVersion = 1
        self.openCount = openCount
        self.halted = halted
        self.haltReason = haltReason
        self.runbook = runbook
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = try container.decode(Bool.self, forKey: .ok)
        // A failure must never read as "nothing is open".
        guard ok else {
            throw DecodingError.dataCorruptedError(
                forKey: .ok, in: container, debugDescription: "Bob reported a failure")
        }
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        let entries = (try? container.decode([Lossy].self, forKey: .items)) ?? []
        items = entries.compactMap(\.item)
        let counts = try? container.decode(Counts.self, forKey: .counts)
        let counted = max(0, counts?.open ?? 0)
        openCount = counted > 0 ? counted : items.count
        let sync = try? container.decode(Sync.self, forKey: .sync)
        halted = sync?.state == "halted"
        haltReason = sync?.reason
        runbook = sync?.runbook.flatMap(URL.init(string:)).flatMap {
            $0.scheme?.lowercased() == "https" && $0.host != nil ? $0 : nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case ok
        case schemaVersion = "schema_version"
        case counts
        case sync
        case items
    }

    private struct Lossy: Decodable {
        let item: ConflictItem?

        init(from decoder: Decoder) throws {
            item = try? ConflictItem(from: decoder)
        }
    }

    private struct Counts: Decodable {
        let open: Int?
    }

    private struct Sync: Decodable {
        let state: String?
        let reason: String?
        let runbook: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            state = container.text(.state)
            reason = container.text(.reason)
            runbook = container.text(.runbook)
        }

        private enum CodingKeys: String, CodingKey {
            case state
            case reason
            case runbook
        }
    }
}

/// Bob's own failure: `ok: false` with a code and a sentence, on stdout.
struct ConflictErrorEnvelope: Decodable {
    struct Details: Decodable {
        let code: String
        let message: String
    }

    let ok: Bool
    let error: Details
}

extension KeyedDecodingContainer {
    /// Nonempty text, or nil when the field is absent, null, empty, or not text.
    fileprivate func text(_ key: Key) -> String? {
        guard let value = try? decodeIfPresent(String.self, forKey: key), !value.isEmpty else {
            return nil
        }
        return value
    }
}
