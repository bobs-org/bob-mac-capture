import Foundation

/// One walk family bob reports attention for: `s`, `w`, and `b` in the
/// `walks` report's array, `a` in that report's `agent_walk`, and `t` in
/// the saved agenda's `today_walk`. Unknown family strings decode to
/// `.other` and are ignored by the presentation, never thrown, so a future
/// bob family cannot break an older app.
public enum WalkAttentionFamily: Hashable, Equatable, Sendable {
    case review
    case today
    case lanes
    case agents
    case bank
    case other(String)

    /// Canonical single-letter family key from `docs/walks.md`: s, t, w, a, b.
    public var letter: String? {
        switch self {
        case .review: return "s"
        case .today: return "t"
        case .lanes: return "w"
        case .agents: return "a"
        case .bank: return "b"
        case .other: return nil
        }
    }

    public init(family: String) {
        switch family {
        case "s": self = .review
        case "t": self = .today
        case "w": self = .lanes
        case "a": self = .agents
        case "b": self = .bank
        default: self = .other(family)
        }
    }
}

/// One family's attention row, from `bob walks --format json` or, for `t`,
/// from `today_walk` in `bob capture-pomodoros --tasks`. `counts` carries
/// the display count for the `s` (walk landings) and `b` (waiting) marks;
/// `t` and `w` carry Bob's excess (`counts.excess`), and `a` carries the
/// tasks whose agent is waiting (`counts.tasks`). An older bob without the
/// lane count keeps a bare `w`. Counts come from bob's JSON, never from the
/// app.
public struct WalkAttention: Decodable, Equatable, Sendable {
    public let family: WalkAttentionFamily
    public let name: String
    public let available: Bool
    public let attention: Bool
    public let tier: String?
    public let label: String?
    public let reason: String?
    /// Display count for `s` (walk landings), `t` (Bob's link excess), `w`
    /// (Bob's lane excess), `a` (tasks with a waiting agent), and `b`
    /// (waiting). Nil when bob omits the field, including older `w` data.
    public let count: Int?
    /// The links meter `t` was projected from. The presentation only compares
    /// it with the saved `plan_budget`; nil for every other family.
    public let meter: WalkAttentionLinkMeter?

    public init(
        family: WalkAttentionFamily = .other(""),
        name: String = "",
        available: Bool = false,
        attention: Bool = false,
        tier: String? = nil,
        label: String? = nil,
        reason: String? = nil,
        count: Int? = nil,
        meter: WalkAttentionLinkMeter? = nil
    ) {
        self.family = family
        self.name = name
        self.available = available
        self.attention = attention
        self.tier = tier
        self.label = label
        self.reason = reason
        self.count = count
        self.meter = meter
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawFamily = try container.decodeIfPresent(String.self, forKey: .family) ?? ""
        family = WalkAttentionFamily(family: rawFamily)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        available = try container.decodeIfPresent(Bool.self, forKey: .available) ?? false
        attention = try container.decodeIfPresent(Bool.self, forKey: .attention) ?? false
        tier = try container.decodeIfPresent(String.self, forKey: .tier)
        label = try container.decodeIfPresent(String.self, forKey: .label)
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
        // Counts live under `counts` with per-family keys: `walk` for `s`
        // (falling back to legacy `commitments`), `excess` for `t` and `w`,
        // `tasks` for `a`, and `waiting` for `b`. An older bob without
        // `excess` leaves `w` bare.
        if let counts = try? container.decodeIfPresent(
            WalkAttentionCounts.self, forKey: .counts)
        {
            switch family {
            case .review: count = counts.walk ?? counts.commitments
            case .today, .lanes: count = counts.excess
            case .agents: count = counts.tasks
            case .bank: count = counts.waiting
            case .other: count = nil
            }
        } else {
            count = nil
        }
        meter =
            family == .today
            ? (try? container.decodeIfPresent(WalkAttentionLinkMeter.self, forKey: .counts)) ?? nil
            : nil
    }

    private enum CodingKeys: String, CodingKey {
        case family
        case name
        case available
        case attention
        case tier
        case label
        case reason
        case counts
    }
}

/// The counted links and cap behind bob's `t` excess (`counts.links` and
/// `counts.cap`). A report missing either has no meter.
public struct WalkAttentionLinkMeter: Decodable, Equatable, Sendable {
    public let links: Int
    public let cap: Int

    public init(links: Int, cap: Int) {
        self.links = links
        self.cap = cap
    }
}

private struct WalkAttentionCounts: Decodable {
    let walk: Int?
    let commitments: Int?
    let excess: Int?
    let tasks: Int?
    let waiting: Int?
}

/// One marked ledger Task Link from `bob walks --format json` (`link_marks[]`):
/// planning marks (`🔓` unblocked, `🔑` frees) for a plain, unstruck Task Link
/// under an open Pomodoro of today's daily note. The first three fields name
/// one agenda row (`ledger_line`, `relative_target`, `block_id`).
public struct WalkAttentionLinkMarks: Decodable, Equatable, Sendable {
    /// 1-based line of the link in today's daily note.
    public let ledgerLine: Int
    /// Vault-relative path of the linked task's note (with `.md`), matching
    /// `CaptureAgendaItem.relativeTarget`.
    public let path: String
    /// Block ID of the linked task, matching `CaptureAgendaItem.blockID`.
    public let blockID: String
    /// Planning marks in draw order.
    public let marks: [CaptureTaskMark]

    public init(
        ledgerLine: Int,
        path: String,
        blockID: String,
        marks: [CaptureTaskMark]
    ) {
        self.ledgerLine = ledgerLine
        self.path = path
        self.blockID = blockID
        self.marks = marks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedLine = try container.decode(Int.self, forKey: .ledgerLine)
        guard decodedLine > 0 else {
            throw DecodingError.dataCorruptedError(
                forKey: .ledgerLine,
                in: container,
                debugDescription: "Link marks ledger_line must be positive"
            )
        }
        let decodedPath = try container.decode(String.self, forKey: .path)
        guard !decodedPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .path,
                in: container,
                debugDescription: "Link marks path must not be empty"
            )
        }
        let decodedBlockID = try container.decode(String.self, forKey: .blockID)
        guard !decodedBlockID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .blockID,
                in: container,
                debugDescription: "Link marks block_id must not be empty"
            )
        }
        let decodedMarks = container.taskMarks(forKey: .marks)
        guard !decodedMarks.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .marks,
                in: container,
                debugDescription: "Link marks entry carries no valid marks"
            )
        }
        ledgerLine = decodedLine
        path = decodedPath
        blockID = decodedBlockID
        marks = decodedMarks
    }

    private enum CodingKeys: String, CodingKey {
        case ledgerLine = "ledger_line"
        case path
        case blockID = "block_id"
        case marks
    }
}

private struct LossyWalkAttentionLinkMarks: Decodable {
    let value: WalkAttentionLinkMarks?

    init(from decoder: Decoder) {
        value = try? WalkAttentionLinkMarks(from: decoder)
    }
}

/// The whole `bob walks --format json` report (schema 1).
public struct WalkAttentionSnapshot: Decodable, Equatable, Sendable {
    public let schemaVersion: Int
    public let date: String?
    public let walks: [WalkAttention]
    /// Bob's `agent_walk`: the open tasks whose agent is waiting on the
    /// user. It sits beside `walks`, which stays `s`, `w`, `b`. Nil on an
    /// older bob and when the object is malformed, so the title shows no
    /// `a` mark and the other families are unaffected.
    public let agentWalk: WalkAttention?
    /// Bob's `gmail_tasks`: the counts behind Obsidian's envelope. Nil on an
    /// older bob and when the object is malformed, which hides only the
    /// Gmail marks.
    public let gmailTasks: GmailTasksReport?
    /// Bob's `link_marks`: planning marks (`🔓`, `🔑`) for eligible plain Task
    /// Links in today's saved ledger. Empty on an older bob, when no link has
    /// a mark, when the scan failed, or when the list is malformed; a
    /// malformed list or entry never affects `walks`, `agentWalk`, or
    /// `gmailTasks`.
    public let linkMarks: [WalkAttentionLinkMarks]

    public init(
        schemaVersion: Int = 1,
        date: String? = nil,
        walks: [WalkAttention] = [],
        agentWalk: WalkAttention? = nil,
        gmailTasks: GmailTasksReport? = nil,
        linkMarks: [WalkAttentionLinkMarks] = []
    ) {
        self.schemaVersion = schemaVersion
        self.date = date
        self.walks = walks
        self.agentWalk = agentWalk
        self.gmailTasks = gmailTasks
        self.linkMarks = linkMarks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        date = try container.decodeIfPresent(String.self, forKey: .date)
        walks = try container.decodeIfPresent([WalkAttention].self, forKey: .walks) ?? []
        // A malformed optional object must not fail its siblings.
        agentWalk = (try? container.decodeIfPresent(WalkAttention.self, forKey: .agentWalk)) ?? nil
        gmailTasks =
            (try? container.decodeIfPresent(GmailTasksReport.self, forKey: .gmailTasks)) ?? nil
        if let decodedLinkMarks = try? container.decodeIfPresent(
            [LossyWalkAttentionLinkMarks].self,
            forKey: .linkMarks
        ) {
            linkMarks = decodedLinkMarks.compactMap(\.value)
        } else {
            linkMarks = []
        }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case date
        case walks
        case agentWalk = "agent_walk"
        case gmailTasks = "gmail_tasks"
        case linkMarks = "link_marks"
    }
}

extension WalkAttentionSnapshot: SchemaVersioned {}

/// One `walkAttention` fetch outcome: byte-identical output is `.unchanged`
/// (no decode happened), anything else is `.changed` with the snapshot and
/// the raw stdout bytes it came from.
public enum WalkAttentionFetch: Equatable, Sendable {
    case unchanged
    case changed(snapshot: WalkAttentionSnapshot, bytes: Data)
}
