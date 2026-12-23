import Foundation

/// Which snippets a new one joins. Bob Mac Capture writes only these two layers.
public enum SnipstopSaveScope: String, Sendable, Equatable, CaseIterable {
    case global
    case sase
}

/// One snippet to save, or to check without saving.
public struct SnipstopSaveRequest: Sendable, Equatable {
    public enum Verb: Sendable, Equatable {
        case add
        /// Replaces the text of a stored snippet and keeps its other fields.
        case edit
    }

    public let verb: Verb
    public let trigger: String
    public let scope: SnipstopSaveScope
    /// Template text: `$1` is a field.
    public let text: String
    /// Saves only while the catalog still has this digest.
    public let expectedDigest: String?

    public init(
        verb: Verb,
        trigger: String,
        scope: SnipstopSaveScope,
        text: String,
        expectedDigest: String? = nil
    ) {
        self.verb = verb
        self.trigger = trigger
        self.scope = scope
        self.text = text
        self.expectedDigest = expectedDigest
    }
}

/// What to publish. `snipstop publish` refuses to take anything else along.
public struct SnipstopPublishRequest: Sendable, Equatable {
    /// Snippets that may have changed. Naming one that is committed already is fine.
    public var expectedTriggers: [String]
    /// Also takes every other edit and waiting commit. Name them to the user first.
    public var includesEverything: Bool
    public var pushes: Bool
    /// Reports what would happen from local facts alone.
    public var isDryRun: Bool

    public init(
        expectedTriggers: [String] = [],
        includesEverything: Bool = false,
        pushes: Bool = true,
        isDryRun: Bool = false
    ) {
        self.expectedTriggers = expectedTriggers
        self.includesEverything = includesEverything
        self.pushes = pushes
        self.isDryRun = isDryRun
    }
}

/// Why snipstop did not do what it was asked.
public struct SnipstopRefusal: Error, Decodable, Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        case alreadyExists = "already_exists"
        case aliasConflict = "alias_conflict"
        case applyFailed = "apply_failed"
        case chezmoiMissing = "chezmoi_missing"
        case conflict
        case emptyBody = "empty_body"
        case invalidTrigger = "invalid_trigger"
        case literalCall = "literal_call"
        case literalUnrepresentable = "literal_unrepresentable"
        case literalVariable = "literal_variable"
        case needsVariable = "needs_variable"
        case notFound = "not_found"
        case notInRepo = "not_in_repo"
        case targetEdited = "target_edited"
        case validation
        /// Anything else, such as a catalog that cannot be read.
        case other
    }

    public let kind: Kind
    /// snipstop's own sentence. It can hold paths, so a card prefers its own words.
    public let message: String
    /// The one name the reason is about.
    public let detail: String?

    public init(kind: Kind, message: String, detail: String? = nil) {
        self.kind = kind
        self.message = message
        self.detail = detail
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case message
        case detail
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = Kind(rawValue: try container.decode(String.self, forKey: .kind)) ?? .other
        message = try container.decode(String.self, forKey: .message)
        detail = try container.decodeIfPresent(String.self, forKey: .detail)
    }
}

/// Plain text turned into a template that inserts exactly that text.
public enum SnipstopEscapeReply: Decodable, Sendable, Equatable {
    case template(String)
    case refused(SnipstopRefusal)

    private enum CodingKeys: String, CodingKey {
        case ok
        case body
        case error
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if try container.decode(Bool.self, forKey: .ok) {
            self = .template(try container.decode(String.self, forKey: .body))
        } else {
            self = .refused(try container.decode(SnipstopRefusal.self, forKey: .error))
        }
    }
}

/// What an entry does, and which stored entries it meets.
public struct SnipstopEntryCheck: Decodable, Sendable, Equatable {
    /// How Bob Mac Capture treats the entry.
    public struct Capture: Decodable, Sendable, Equatable {
        public let isEligible: Bool
        /// Why it is not, such as `multiline` or `scoped`.
        public let reason: String?
        public let directTab: Bool

        private enum CodingKeys: String, CodingKey {
            case isEligible = "eligible"
            case reason
            case directTab = "direct_tab"
        }
    }

    public struct Existing: Decodable, Sendable, Equatable {
        public enum Via: String, Decodable, Sendable, Equatable {
            /// Stored under the same trigger.
            case trigger
            /// The trigger is the capital form of `canonical`.
            case alias
            /// The trigger's own capital form is already stored.
            case capital
            case other

            public init(from decoder: Decoder) throws {
                let name = try decoder.singleValueContainer().decode(String.self)
                self = Via(rawValue: name) ?? .other
            }
        }

        /// The spelling in question.
        public let trigger: String
        /// The entry to edit.
        public let canonical: String
        public let scope: String
        public let via: Via
        public let body: String
        public let text: String
    }

    public struct Warning: Decodable, Sendable, Equatable {
        public static let missingTarget = "missing_target"

        public let code: String
        public let detail: String
    }

    public let body: String
    /// What the trigger inserts, with calls expanded and fields removed.
    public let text: String
    public let stopsUTF16: [SnipstopPlannedStop]
    public let fieldCount: Int
    public let capture: Capture
    /// The entries in the checked scope come first.
    public let existing: [Existing]
    public let warnings: [Warning]

    private enum CodingKeys: String, CodingKey {
        case body
        case text
        case stopsUTF16 = "stops_utf16"
        case fieldCount = "field_count"
        case capture
        case existing
        case warnings
    }
}

/// A reply to `add` or `edit`, whether it was a check or a save, and whatever came of it.
public struct SnipstopSaveReply: Decodable, Sendable, Equatable {
    /// Where the entry is now.
    public struct State: Decodable, Sendable, Equatable {
        public let isInSource: Bool
        public let isAppliedByChezmoi: Bool

        private enum CodingKeys: String, CodingKey {
            case isInSource = "source_saved"
            case isAppliedByChezmoi = "chezmoi_applied"
        }
    }

    /// The facts snipstop reports once it could read the catalog and the text.
    public struct Facts: Decodable, Sendable, Equatable {
        public let beforeDigest: String
        public let usesChezmoi: Bool
        public let check: SnipstopEntryCheck
        public let state: State

        /// Whether the entry is stored, and in use as well.
        public var isDeployed: Bool {
            state.isInSource && (state.isAppliedByChezmoi || !usesChezmoi)
        }

        private enum CodingKeys: String, CodingKey {
            case beforeDigest = "before_digest"
            case usesChezmoi = "via_chezmoi"
            case check
            case state
        }
    }

    public let refusal: SnipstopRefusal?
    /// `nil` only beside a refusal.
    public let facts: Facts?
    /// Whether the entry was stored already. A save then only finishes a missing apply.
    public let isUnchanged: Bool
    /// The export's `revision` once a finished save is live. `nil` after a check or a refusal.
    public let savedRevision: String?

    private enum CodingKeys: String, CodingKey {
        case ok
        case error
        case dryRun = "dry_run"
        case check
        case unchanged
        case writtenDigest = "written_digest"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(Bool.self, forKey: .ok) else {
            refusal = try container.decode(SnipstopRefusal.self, forKey: .error)
            facts = container.contains(.check) ? try Facts(from: decoder) : nil
            isUnchanged = false
            savedRevision = nil
            return
        }
        refusal = nil
        facts = try Facts(from: decoder)
        isUnchanged = try container.decode(Bool.self, forKey: .unchanged)
        let isCheck = try container.decode(Bool.self, forKey: .dryRun)
        savedRevision =
            isCheck
            ? nil : "sha256:" + (try container.decode(String.self, forKey: .writtenDigest))
    }
}

/// What a publish did, or would do.
public struct SnipstopPublishReport: Decodable, Sendable, Equatable {
    public enum Status: String, Decodable, Sendable, Equatable {
        case published
        case held
        case nothingToDo = "nothing_to_do"
    }

    public enum HoldReason: String, Sendable, Equatable {
        case commitFailed = "commit_failed"
        case hookAddedFiles = "hook_added_files"
        case noUpstream = "no_upstream"
        case otherCommits = "other_commits"
        case otherEdits = "other_edits"
        case pushRejected = "push_rejected"
        case rebaseConflict = "rebase_conflict"
        case remoteAhead = "remote_ahead"
        case repoBusy = "repo_busy"
        case unreachable
        case other
    }

    public let status: Status
    /// `nil` unless the run was held.
    public let reason: HoldReason?
    /// One plain sentence.
    public let detail: String
    /// Git's own words after a failure.
    public let gitOutput: String?
    /// `owner/name` on GitHub.
    public let destination: String?
    /// The newest commit of the catalog, or `nil` while it has uncommitted changes.
    public let commit: String?
    public let isPushed: Bool
    /// Snippets that had uncommitted changes when the run started.
    public let triggers: [String]
    /// Those of them that were not expected.
    public let otherTriggers: [String]
    public let waitingCommitCount: Int
    /// The waiting commits that hold anything besides the catalog.
    public let otherCommitCount: Int
    /// Why snippets that came from the remote are not in use on this machine yet.
    public let applyError: String?

    private enum CodingKeys: String, CodingKey {
        case status
        case reason
        case detail
        case gitOutput = "git_output"
        case destination
        case commit
        case isPushed = "pushed"
        case triggers
        case otherTriggers = "other_triggers"
        case waitingCommitCount = "waiting_commit_count"
        case otherCommitCount = "other_commit_count"
        case applyError = "apply_error"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decode(Status.self, forKey: .status)
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
            .map { HoldReason(rawValue: $0) ?? .other }
        detail = try container.decode(String.self, forKey: .detail)
        gitOutput = try container.decodeIfPresent(String.self, forKey: .gitOutput)
        destination = try container.decodeIfPresent(String.self, forKey: .destination)
        commit = try container.decodeIfPresent(String.self, forKey: .commit)
        isPushed = try container.decode(Bool.self, forKey: .isPushed)
        triggers = try container.decode([String].self, forKey: .triggers)
        otherTriggers = try container.decode([String].self, forKey: .otherTriggers)
        waitingCommitCount = try container.decode(Int.self, forKey: .waitingCommitCount)
        otherCommitCount = try container.decode(Int.self, forKey: .otherCommitCount)
        applyError = try container.decodeIfPresent(String.self, forKey: .applyError)
    }
}

/// A reply to `publish`: a report, held or not, or the reason there is none.
public enum SnipstopPublishReply: Decodable, Sendable, Equatable {
    case report(SnipstopPublishReport)
    case refused(SnipstopRefusal)

    private enum CodingKeys: String, CodingKey {
        case error
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let refusal = try container.decodeIfPresent(SnipstopRefusal.self, forKey: .error) {
            self = .refused(refusal)
        } else {
            self = .report(try SnipstopPublishReport(from: decoder))
        }
    }
}
