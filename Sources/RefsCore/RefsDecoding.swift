import CaptureCore
import Foundation

/// Lossy decoding of the `bob ref list` and `bob plan` JSON envelopes.
///
/// Every optional field uses `decodeIfPresent`, so an older `bob` still
/// decodes: a row without `blocked` reads as not blocked, and unknown fields
/// are ignored. `ref list` rows decode element by element — a row missing
/// `path` or `title` is skipped and counted in `skippedRowCount` instead of
/// failing the whole snapshot.
public struct RefsListResponse: Decodable, Equatable, Sendable, SchemaVersioned {
    public let schemaVersion: Int
    public let generatedAt: String?
    public let refs: [RefRecord]
    public let skippedRowCount: Int

    public init(
        schemaVersion: Int,
        generatedAt: String? = nil,
        refs: [RefRecord] = [],
        skippedRowCount: Int = 0
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.refs = refs
        self.skippedRowCount = skippedRowCount
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case generatedAt = "generated_at"
        case refs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        generatedAt = try container.decodeIfPresent(String.self, forKey: .generatedAt)
        let rows = try container.decodeIfPresent([LossyRefRecord].self, forKey: .refs) ?? []
        refs = rows.compactMap(\.record)
        skippedRowCount = rows.count - refs.count
    }
}

/// One located reading task from `bob ref list`: where the reference's
/// single ordinary task lives. `path` is the task's residence (a root
/// area/project/inbox note, or a `done/` archive); `blockID` is its
/// trailing block ID (`ref-<slug>`, or `ref` for a frozen v1 tracker);
/// `mark` is the checkbox mark; `archived` is true inside `done/`.
/// Absent (`null`) when the note has no task, so an older `bob` still
/// decodes. Encodes with the same keys so the snapshot cache round-trips.
public struct RefTask: Codable, Equatable, Sendable {
    public let path: String
    public let blockID: String?
    public let link: String?
    public let mark: String?
    public let archived: Bool

    public init(
        path: String,
        blockID: String? = nil,
        link: String? = nil,
        mark: String? = nil,
        archived: Bool = false
    ) {
        self.path = path
        self.blockID = blockID
        self.link = link
        self.mark = mark
        self.archived = archived
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case blockID = "block_id"
        case link
        case mark
        case archived
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        blockID = try container.decodeIfPresent(String.self, forKey: .blockID)
        link = try container.decodeIfPresent(String.self, forKey: .link)
        mark = try container.decodeIfPresent(String.self, forKey: .mark)
        archived = try container.decodeIfPresent(Bool.self, forKey: .archived) ?? false
    }
}

/// One entry in bob's parent ancestry, nearest first. `kind` remains a
/// string so newer home kinds do not make an otherwise usable row fail to
/// decode.
public struct RefParentChainEntry: Codable, Equatable, Sendable {
    public let route: String
    public let kind: String
    public let closed: Bool

    public init(route: String, kind: String, closed: Bool = false) {
        self.route = route
        self.kind = kind
        self.closed = closed
    }

    private enum CodingKeys: String, CodingKey {
        case route, kind, closed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        route = try container.decode(String.self, forKey: .route)
        kind = try container.decode(String.self, forKey: .kind)
        closed = try container.decodeIfPresent(Bool.self, forKey: .closed) ?? false
    }
}

/// One `bob ref list` row. Only `path`, `link`, and `title` are required;
/// everything else tolerates absence so older `bob` output still decodes.
/// Encodes with the same snake_case keys so the snapshot cache round-trips.
public struct RefRecord: Codable, Equatable, Sendable {
    public let path: String
    public let link: String
    public let title: String
    public let markerID: String?
    public let reportsMarkerID: Bool
    public let researchRef: String?
    public let refType: String?
    public let origin: String?
    public let status: String?
    public let readingState: String?
    public let blocked: Bool
    public let parent: String?
    /// Bob's nearest-first home ancestry. Nil means an older bob; an empty
    /// array means the reference has no resolvable home.
    public let parentChain: [RefParentChainEntry]?
    public let task: RefTask?
    public let author: String?
    public let published: String?
    public let added: String?
    public let addedSource: String?
    /// The most precise instant bob knows on the `added` day (RFC 3339),
    /// or nil when it only knows the day. Absent on an older `bob`.
    public let addedAt: String?
    public let finished: String?
    public let finishedSource: String?
    public let sourcePDF: String?
    /// Vault-relative saved Markdown pointer from bob, absent on older bob.
    public let sourceMarkdown: String?
    /// Whether the JSON row reported `source_markdown` (including null).
    public let reportsSourceMarkdown: Bool
    public let audio: String?
    public let snapshotSyncedAt: String?
    public let urls: [String]
    public let arxiv: String?
    public let doi: String?
    /// Optional synthesis-agent attribution from bob (`agent`, `agent_url`).
    /// Both decode lossily so an older bob still works and a malformed
    /// optional URL never drops its row; validation happens in `RefItem`.
    public let agent: String?
    public let agentURL: String?
    public let annotationCount: Int
    public let commentCount: Int
    /// The additive book rollup behind a `books` reference, absent on
    /// older bob output and on non-books. Invalid payloads decode as
    /// nil so one bad rollup never drops its row.
    public let book: RefBookSummary?

    public init(
        path: String,
        link: String,
        title: String,
        markerID: String? = nil,
        reportsMarkerID: Bool = false,
        researchRef: String? = nil,
        refType: String? = nil,
        origin: String? = nil,
        status: String? = nil,
        readingState: String? = nil,
        blocked: Bool = false,
        parent: String? = nil,
        parentChain: [RefParentChainEntry]? = nil,
        task: RefTask? = nil,
        author: String? = nil,
        published: String? = nil,
        added: String? = nil,
        addedSource: String? = nil,
        addedAt: String? = nil,
        finished: String? = nil,
        finishedSource: String? = nil,
        sourcePDF: String? = nil,
        sourceMarkdown: String? = nil,
        reportsSourceMarkdown: Bool = false,
        audio: String? = nil,
        snapshotSyncedAt: String? = nil,
        urls: [String] = [],
        arxiv: String? = nil,
        doi: String? = nil,
        agent: String? = nil,
        agentURL: String? = nil,
        annotationCount: Int = 0,
        commentCount: Int = 0,
        book: RefBookSummary? = nil
    ) {
        self.path = path
        self.link = link
        self.title = title
        self.markerID = markerID
        self.reportsMarkerID = reportsMarkerID
        self.researchRef = researchRef
        self.refType = refType
        self.origin = origin
        self.status = status
        self.readingState = readingState
        self.blocked = blocked
        self.parent = parent
        self.parentChain = parentChain
        self.task = task
        self.author = author
        self.published = published
        self.added = added
        self.addedSource = addedSource
        self.addedAt = addedAt
        self.finished = finished
        self.finishedSource = finishedSource
        self.sourcePDF = sourcePDF
        self.sourceMarkdown = sourceMarkdown
        self.reportsSourceMarkdown = reportsSourceMarkdown
        self.audio = audio
        self.snapshotSyncedAt = snapshotSyncedAt
        self.urls = urls
        self.arxiv = arxiv
        self.doi = doi
        self.agent = agent
        self.agentURL = agentURL
        self.annotationCount = annotationCount
        self.commentCount = commentCount
        self.book = book
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case link
        case title
        case markerID = "marker_id"
        case researchRef = "research_ref"
        case refType = "ref_type"
        case origin
        case status
        case readingState = "reading_state"
        case blocked
        case parent
        case parentChain = "parent_chain"
        case task
        case author
        case published
        case added
        case addedSource = "added_source"
        case addedAt = "added_at"
        case finished
        case finishedSource = "finished_source"
        case sourcePDF = "source_pdf"
        case sourceMarkdown = "source_markdown"
        case audio
        case snapshot
        case urls
        case identity
        case agent
        case agentURL = "agent_url"
        case annotationCount = "annotation_count"
        case commentCount = "comment_count"
        case book
    }

    private enum SnapshotKeys: String, CodingKey {
        case syncedAt = "synced_at"
    }

    private struct SnapshotPayload: Decodable {
        let syncedAt: String?

        private enum CodingKeys: String, CodingKey {
            case syncedAt = "synced_at"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            syncedAt = try container.decodeIfPresent(String.self, forKey: .syncedAt)
        }
    }

    private struct IdentityPayload: Decodable {
        let arxiv: String?
        let doi: String?

        private enum CodingKeys: String, CodingKey {
            case arxiv
            case doi
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            arxiv = try container.decodeIfPresent(String.self, forKey: .arxiv)
            doi = try container.decodeIfPresent(String.self, forKey: .doi)
        }
    }

    private enum IdentityKeys: String, CodingKey {
        case arxiv
        case doi
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        link = try container.decode(String.self, forKey: .link)
        title = try container.decode(String.self, forKey: .title)
        markerID = try container.decodeIfPresent(String.self, forKey: .markerID)
        reportsMarkerID = container.contains(.markerID)
        researchRef = try container.decodeIfPresent(String.self, forKey: .researchRef)
        refType = try container.decodeIfPresent(String.self, forKey: .refType)
        origin = try container.decodeIfPresent(String.self, forKey: .origin)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        readingState = try container.decodeIfPresent(String.self, forKey: .readingState)
        blocked = try container.decodeIfPresent(Bool.self, forKey: .blocked) ?? false
        parent = try container.decodeIfPresent(String.self, forKey: .parent)
        parentChain = try container.decodeIfPresent(
            [RefParentChainEntry].self,
            forKey: .parentChain
        )
        task = try container.decodeIfPresent(RefTask.self, forKey: .task)
        author = try container.decodeIfPresent(String.self, forKey: .author)
        published = try container.decodeIfPresent(String.self, forKey: .published)
        added = try container.decodeIfPresent(String.self, forKey: .added)
        addedSource = try container.decodeIfPresent(String.self, forKey: .addedSource)
        addedAt = try container.decodeIfPresent(String.self, forKey: .addedAt)
        finished = try container.decodeIfPresent(String.self, forKey: .finished)
        finishedSource = try container.decodeIfPresent(String.self, forKey: .finishedSource)
        sourcePDF = try container.decodeIfPresent(String.self, forKey: .sourcePDF)
        sourceMarkdown = try container.decodeIfPresent(String.self, forKey: .sourceMarkdown)
        reportsSourceMarkdown = container.contains(.sourceMarkdown)
        audio = try container.decodeIfPresent(String.self, forKey: .audio)
        snapshotSyncedAt = try container.decodeIfPresent(
            SnapshotPayload.self,
            forKey: .snapshot
        )?.syncedAt
        urls = try container.decodeIfPresent([String].self, forKey: .urls) ?? []
        let identity = try container.decodeIfPresent(IdentityPayload.self, forKey: .identity)
        arxiv = identity?.arxiv
        doi = identity?.doi
        agent = try container.decodeIfPresent(String.self, forKey: .agent)
        agentURL = try container.decodeIfPresent(String.self, forKey: .agentURL)
        annotationCount = try container.decodeIfPresent(Int.self, forKey: .annotationCount) ?? 0
        commentCount = try container.decodeIfPresent(Int.self, forKey: .commentCount) ?? 0
        do {
            book = try container.decodeIfPresent(RefBookSummary.self, forKey: .book)
        } catch {
            book = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        try container.encode(link, forKey: .link)
        try container.encode(title, forKey: .title)
        if reportsMarkerID {
            if let markerID {
                try container.encode(markerID, forKey: .markerID)
            } else {
                try container.encodeNil(forKey: .markerID)
            }
        }
        try container.encodeIfPresent(researchRef, forKey: .researchRef)
        try container.encodeIfPresent(refType, forKey: .refType)
        try container.encodeIfPresent(origin, forKey: .origin)
        try container.encodeIfPresent(status, forKey: .status)
        try container.encodeIfPresent(readingState, forKey: .readingState)
        try container.encode(blocked, forKey: .blocked)
        try container.encodeIfPresent(parent, forKey: .parent)
        try container.encodeIfPresent(parentChain, forKey: .parentChain)
        try container.encodeIfPresent(task, forKey: .task)
        try container.encodeIfPresent(author, forKey: .author)
        try container.encodeIfPresent(published, forKey: .published)
        try container.encodeIfPresent(added, forKey: .added)
        try container.encodeIfPresent(addedSource, forKey: .addedSource)
        try container.encodeIfPresent(addedAt, forKey: .addedAt)
        try container.encodeIfPresent(finished, forKey: .finished)
        try container.encodeIfPresent(finishedSource, forKey: .finishedSource)
        try container.encodeIfPresent(sourcePDF, forKey: .sourcePDF)
        if reportsSourceMarkdown {
            try container.encodeIfPresent(sourceMarkdown, forKey: .sourceMarkdown)
            if sourceMarkdown == nil {
                try container.encodeNil(forKey: .sourceMarkdown)
            }
        }
        try container.encodeIfPresent(audio, forKey: .audio)
        if let snapshotSyncedAt {
            var snapshot = container.nestedContainer(
                keyedBy: SnapshotKeys.self,
                forKey: .snapshot
            )
            try snapshot.encode(snapshotSyncedAt, forKey: .syncedAt)
        }
        try container.encode(urls, forKey: .urls)
        var identity = container.nestedContainer(keyedBy: IdentityKeys.self, forKey: .identity)
        try identity.encodeIfPresent(arxiv, forKey: .arxiv)
        try identity.encodeIfPresent(doi, forKey: .doi)
        try container.encodeIfPresent(agent, forKey: .agent)
        try container.encodeIfPresent(agentURL, forKey: .agentURL)
        try container.encode(annotationCount, forKey: .annotationCount)
        try container.encode(commentCount, forKey: .commentCount)
        try container.encodeIfPresent(book, forKey: .book)
    }
}

/// One `refs` array element that never fails: an undecodable row becomes nil
/// and is counted, so a single bad row cannot empty the library.
private struct LossyRefRecord: Decodable {
    let record: RefRecord?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        record = try? container.decode(RefRecord.self)
    }
}

/// One lossily decoded `daily_refs[]` row: an unknown place or a missing
/// path skips that row and leaves Today and the other rows alone.
private struct LossyRefsDailyRef: Decodable {
    let row: RefsDailyRef?

    init(from decoder: Decoder) throws {
        row = try? decoder.singleValueContainer().decode(RefsDailyRef.self)
    }
}

/// The `bob plan` envelope the panel reads Today and Daily from. Only the
/// keys below matter here; every other key is ignored.
public struct RefsPlanResponse: Decodable, Equatable, Sendable, SchemaVersioned {
    public let schemaVersion: Int
    public let todayTasks: [RefsPlanTodayTask]
    /// The daily note's `YYYY-MM-DD`.
    public let date: String?
    /// Bob's configured IANA time zone, when it has one.
    public let dayTimeZone: String?
    /// The PDFs behind today's Task Links, in Bob's order. Nil when Bob is
    /// too old to send them, which an empty list never means.
    public let dailyRefs: [RefsDailyRef]?

    public init(
        schemaVersion: Int,
        todayTasks: [RefsPlanTodayTask] = [],
        date: String? = nil,
        dayTimeZone: String? = nil,
        dailyRefs: [RefsDailyRef]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.todayTasks = todayTasks
        self.date = date
        self.dayTimeZone = dayTimeZone
        self.dailyRefs = dailyRefs
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case todayTasks = "today_tasks"
        case date
        case dayTimeZone = "day_timezone"
        case dailyRefs = "daily_refs"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        todayTasks = try container.decodeIfPresent(
            [RefsPlanTodayTask].self,
            forKey: .todayTasks
        ) ?? []
        date = try? container.decodeIfPresent(String.self, forKey: .date)
        dayTimeZone = try? container.decodeIfPresent(String.self, forKey: .dayTimeZone)
        let rows = try? container.decodeIfPresent(
            [LossyRefsDailyRef].self, forKey: .dailyRefs
        )
        dailyRefs = rows.map { $0.compactMap(\.row) }
    }
}

/// One `today_tasks[]` entry: the note `path` it links, the task
/// `block_id`, the Pomodoro `entry_name`, and the task `status_symbol`.
/// All other keys are ignored. `block_id` is absent on older `bob`
/// output and decodes as nil.
public struct RefsPlanTodayTask: Codable, Equatable, Sendable {
    public let path: String
    public let blockID: String?
    public let entryName: String
    public let statusSymbol: String?

    public init(
        path: String,
        blockID: String? = nil,
        entryName: String = "",
        statusSymbol: String? = nil
    ) {
        self.path = path
        self.blockID = blockID
        self.entryName = entryName
        self.statusSymbol = statusSymbol
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case blockID = "block_id"
        case entryName = "entry_name"
        case statusSymbol = "status_symbol"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        blockID = try container.decodeIfPresent(String.self, forKey: .blockID)
        entryName = try container.decodeIfPresent(String.self, forKey: .entryName) ?? ""
        statusSymbol = try container.decodeIfPresent(String.self, forKey: .statusSymbol)
    }
}
