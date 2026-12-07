import CaptureCore
import Foundation

// The `bob ref reparent -f json` contract (schema 1) as Bob Refs' Change
// Parent card consumes it. Bob alone resolves parents, computes
// consequences, and mutates the vault; these types only decode its report,
// check that a report belongs to the request that produced it, and carry
// Bob's own reverse command. Presentation fields decode tolerantly so a
// newer or older Bob never fails the decode; `RefsReparentAuthorization`
// validates the identity and command fields before any write is allowed.

/// Decodes an optional presentation field, mapping absent, null, and
/// mistyped values to nil.
private func lenient<T: Decodable, Key: CodingKey>(
    _ type: T.Type, _ container: KeyedDecodingContainer<Key>, _ key: Key
) -> T? {
    (try? container.decodeIfPresent(type, forKey: key)) ?? nil
}

/// One parent route in a reparent report (`from` or `to`).
public struct RefsReparentParent: Decodable, Equatable, Sendable {
    public let route: String?
    public let kind: String?
    public let label: String?
    /// How Bob matched the parent (`stem`, `alias`, `task_residence`, ...).
    public let matched: String?

    public init(
        route: String? = nil, kind: String? = nil, label: String? = nil, matched: String? = nil
    ) {
        self.route = route
        self.kind = kind
        self.label = label
        self.matched = matched
    }

    private enum CodingKeys: String, CodingKey {
        case route, kind, label, matched
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        route = lenient(String.self, container, .route)
        kind = lenient(String.self, container, .kind)
        label = lenient(String.self, container, .label)
        matched = lenient(String.self, container, .matched)
    }
}

/// The reading-task move Bob plans or performed, when the reference owns
/// a live or archived task.
public struct RefsReparentTask: Decodable, Equatable, Sendable {
    public let from: String?
    public let to: String?
    public let blockID: String?
    public let fromLine: Int?
    public let toLine: Int?

    public init(
        from: String? = nil, to: String? = nil, blockID: String? = nil,
        fromLine: Int? = nil, toLine: Int? = nil
    ) {
        self.from = from
        self.to = to
        self.blockID = blockID
        self.fromLine = fromLine
        self.toLine = toLine
    }

    private enum CodingKeys: String, CodingKey {
        case from, to
        case blockID = "block_id"
        case fromLine = "from_line"
        case toLine = "to_line"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        from = lenient(String.self, container, .from)
        to = lenient(String.self, container, .to)
        blockID = lenient(String.self, container, .blockID)
        fromLine = lenient(Int.self, container, .fromLine)
        toLine = lenient(Int.self, container, .toLine)
    }
}

/// The reference note's parent and managed-embed projection.
public struct RefsReparentNote: Decodable, Equatable, Sendable {
    public let path: String?
    public let parentBefore: String?
    public let parentAfter: String?
    public let embedBefore: String?
    public let embedAfter: String?

    public init(
        path: String? = nil, parentBefore: String? = nil, parentAfter: String? = nil,
        embedBefore: String? = nil, embedAfter: String? = nil
    ) {
        self.path = path
        self.parentBefore = parentBefore
        self.parentAfter = parentAfter
        self.embedBefore = embedBefore
        self.embedAfter = embedAfter
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case parentBefore = "parent_before"
        case parentAfter = "parent_after"
        case embedBefore = "embed_before"
        case embedAfter = "embed_after"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = lenient(String.self, container, .path)
        parentBefore = lenient(String.self, container, .parentBefore)
        parentAfter = lenient(String.self, container, .parentAfter)
        embedBefore = lenient(String.self, container, .embedBefore)
        embedAfter = lenient(String.self, container, .embedAfter)
    }
}

/// Annotation follow-ups that moved with the task or stayed behind.
public struct RefsReparentFollowUps: Decodable, Equatable, Sendable {
    public let moved: [String]
    public let stayed: [String]

    public init(moved: [String] = [], stayed: [String] = []) {
        self.moved = moved
        self.stayed = stayed
    }

    private enum CodingKeys: String, CodingKey {
        case moved, stayed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        moved = lenient([String].self, container, .moved) ?? []
        stayed = lenient([String].self, container, .stayed) ?? []
    }
}

/// Bob's reverse command for an applied move. `argv` starts with the `bob`
/// executable token; `RefsReparentMoveBackCommand` normalizes it.
public struct RefsReparentUndo: Decodable, Equatable, Sendable {
    public let label: String?
    public let argv: [String]

    public init(label: String? = nil, argv: [String]) {
        self.label = label
        self.argv = argv
    }

    private enum CodingKeys: String, CodingKey {
        case label, argv
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        label = lenient(String.self, container, .label)
        argv = lenient([String].self, container, .argv) ?? []
    }
}

/// One reference row in a reparent report.
public struct RefsReparentReference: Decodable, Equatable, Sendable {
    public let requested: String?
    public let path: String?
    public let title: String?
    /// `moved`, `frontmatter_updated`, `repaired`, or `unchanged`.
    public let outcome: String?
    /// `live_task`, `archived_task`, or `frontmatter_owned`.
    public let ownership: String?
    public let from: RefsReparentParent?
    public let to: RefsReparentParent?
    public let task: RefsReparentTask?
    public let note: RefsReparentNote?
    public let followUps: RefsReparentFollowUps
    /// `follows_on_scan` when a closed-v1 PDF marker follows on the next scan.
    public let marker: String?
    public let repairedFiles: [String]
    public let relocated: Bool
    public let needsReconcile: Bool
    public let relatedFamily: [String]
    public let undo: RefsReparentUndo?
    public let undoHint: String?

    public init(
        requested: String? = nil,
        path: String? = nil,
        title: String? = nil,
        outcome: String? = nil,
        ownership: String? = nil,
        from: RefsReparentParent? = nil,
        to: RefsReparentParent? = nil,
        task: RefsReparentTask? = nil,
        note: RefsReparentNote? = nil,
        followUps: RefsReparentFollowUps = RefsReparentFollowUps(),
        marker: String? = nil,
        repairedFiles: [String] = [],
        relocated: Bool = false,
        needsReconcile: Bool = false,
        relatedFamily: [String] = [],
        undo: RefsReparentUndo? = nil,
        undoHint: String? = nil
    ) {
        self.requested = requested
        self.path = path
        self.title = title
        self.outcome = outcome
        self.ownership = ownership
        self.from = from
        self.to = to
        self.task = task
        self.note = note
        self.followUps = followUps
        self.marker = marker
        self.repairedFiles = repairedFiles
        self.relocated = relocated
        self.needsReconcile = needsReconcile
        self.relatedFamily = relatedFamily
        self.undo = undo
        self.undoHint = undoHint
    }

    private enum CodingKeys: String, CodingKey {
        case requested, path, title, outcome, ownership, from, to, task, note
        case followUps = "follow_ups"
        case marker
        case repairedFiles = "repaired_files"
        case relocated
        case needsReconcile = "needs_reconcile"
        case relatedFamily = "related_family"
        case undo
        case undoHint = "undo_hint"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        requested = lenient(String.self, container, .requested)
        path = lenient(String.self, container, .path)
        title = lenient(String.self, container, .title)
        outcome = lenient(String.self, container, .outcome)
        ownership = lenient(String.self, container, .ownership)
        from = lenient(RefsReparentParent.self, container, .from)
        to = lenient(RefsReparentParent.self, container, .to)
        task = lenient(RefsReparentTask.self, container, .task)
        note = lenient(RefsReparentNote.self, container, .note)
        followUps =
            lenient(RefsReparentFollowUps.self, container, .followUps)
            ?? RefsReparentFollowUps()
        marker = lenient(String.self, container, .marker)
        repairedFiles = lenient([String].self, container, .repairedFiles) ?? []
        relocated = lenient(Bool.self, container, .relocated) ?? false
        needsReconcile = lenient(Bool.self, container, .needsReconcile) ?? false
        relatedFamily = lenient([String].self, container, .relatedFamily) ?? []
        undo = lenient(RefsReparentUndo.self, container, .undo)
        undoHint = lenient(String.self, container, .undoHint)
    }
}

/// The local commit Bob made for an applied move.
public struct RefsReparentCommit: Decodable, Equatable, Sendable {
    public let sha: String?
    public let subject: String?
    public let paths: [String]

    public init(sha: String? = nil, subject: String? = nil, paths: [String] = []) {
        self.sha = sha
        self.subject = subject
        self.paths = paths
    }

    private enum CodingKeys: String, CodingKey {
        case sha, subject, paths
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sha = lenient(String.self, container, .sha)
        subject = lenient(String.self, container, .subject)
        paths = lenient([String].self, container, .paths) ?? []
    }
}

/// Reparent's sync object. Unlike Rename's pre/post strings, this is one
/// merged cycle report.
public struct RefsReparentSync: Decodable, Equatable, Sendable {
    public let ok: Bool?
    public let filesCommitted: Int?
    public let pushed: Bool?
    public let conflicts: [String]
    public let error: String?

    public init(
        ok: Bool? = nil, filesCommitted: Int? = nil, pushed: Bool? = nil,
        conflicts: [String] = [], error: String? = nil
    ) {
        self.ok = ok
        self.filesCommitted = filesCommitted
        self.pushed = pushed
        self.conflicts = conflicts
        self.error = error
    }

    private enum CodingKeys: String, CodingKey {
        case ok
        case filesCommitted = "files_committed"
        case pushed, conflicts, error
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = lenient(Bool.self, container, .ok)
        filesCommitted = lenient(Int.self, container, .filesCommitted)
        pushed = lenient(Bool.self, container, .pushed)
        conflicts = lenient([String].self, container, .conflicts) ?? []
        error = lenient(String.self, container, .error)
    }
}

/// A candidate Bob lists for an ambiguous or missing locator.
public struct RefsReparentCandidate: Decodable, Equatable, Sendable {
    public let path: String?
    public let title: String?

    public init(path: String? = nil, title: String? = nil) {
        self.path = path
        self.title = title
    }

    private enum CodingKeys: String, CodingKey {
        case path, title
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = lenient(String.self, container, .path)
        title = lenient(String.self, container, .title)
    }
}

/// Bob's typed refusal or failure, or a transport problem mapped to the
/// same shape so the card renders one consistent problem.
public struct RefsReparentFailure: Decodable, Equatable, Sendable {
    public let code: String
    public let message: String
    public let hint: String?
    public let candidates: [RefsReparentCandidate]

    public init(
        code: String, message: String, hint: String? = nil,
        candidates: [RefsReparentCandidate] = []
    ) {
        self.code = code
        self.message = message
        self.hint = hint
        self.candidates = candidates
    }

    private enum CodingKeys: String, CodingKey {
        case code, message, hint, candidates
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // A malformed error body still marks the report as a failure.
        code = lenient(String.self, container, .code) ?? "unknown_error"
        message =
            lenient(String.self, container, .message)
            ?? "Bob reported an error without a message."
        hint = lenient(String.self, container, .hint)
        candidates = lenient([RefsReparentCandidate].self, container, .candidates) ?? []
    }
}

/// The `bob ref reparent -f json` envelope. Only `schema_version` is
/// mandatory for decoding, so refusals and nonzero exits keep their
/// applied/committed facts instead of becoming opaque transport errors.
public struct RefsReparentResponse: Decodable, Equatable, Sendable, SchemaVersioned {
    public static let expectedCommand = "ref reparent"

    public let schemaVersion: Int
    public let ok: Bool?
    public let command: String?
    /// `dry_run`, `offline`, `live`, or `not_a_worktree`.
    public let mode: String?
    public let changed: Bool?
    public let applied: Bool?
    public let committed: Bool?
    public let references: [RefsReparentReference]
    public let commit: RefsReparentCommit?
    public let sync: RefsReparentSync?
    public let warnings: [String]
    public let error: RefsReparentFailure?
    public let appliedPaths: [String]
    public let deferredPaths: [String]
    public let recovery: String?

    public init(
        schemaVersion: Int = 1,
        ok: Bool? = nil,
        command: String? = RefsReparentResponse.expectedCommand,
        mode: String? = nil,
        changed: Bool? = nil,
        applied: Bool? = nil,
        committed: Bool? = nil,
        references: [RefsReparentReference] = [],
        commit: RefsReparentCommit? = nil,
        sync: RefsReparentSync? = nil,
        warnings: [String] = [],
        error: RefsReparentFailure? = nil,
        appliedPaths: [String] = [],
        deferredPaths: [String] = [],
        recovery: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.ok = ok
        self.command = command
        self.mode = mode
        self.changed = changed
        self.applied = applied
        self.committed = committed
        self.references = references
        self.commit = commit
        self.sync = sync
        self.warnings = warnings
        self.error = error
        self.appliedPaths = appliedPaths
        self.deferredPaths = deferredPaths
        self.recovery = recovery
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case ok, command, mode, changed, applied, committed, references, commit, sync
        case warnings, error
        case appliedPaths = "applied_paths"
        case deferredPaths = "deferred_paths"
        case recovery
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        ok = lenient(Bool.self, container, .ok)
        command = lenient(String.self, container, .command)
        mode = lenient(String.self, container, .mode)
        changed = lenient(Bool.self, container, .changed)
        applied = lenient(Bool.self, container, .applied)
        committed = lenient(Bool.self, container, .committed)
        references = lenient([RefsReparentReference].self, container, .references) ?? []
        commit = lenient(RefsReparentCommit.self, container, .commit)
        sync = lenient(RefsReparentSync.self, container, .sync)
        warnings = lenient([String].self, container, .warnings) ?? []
        error = lenient(RefsReparentFailure.self, container, .error)
        appliedPaths = lenient([String].self, container, .appliedPaths) ?? []
        deferredPaths = lenient([String].self, container, .deferredPaths) ?? []
        recovery = lenient(String.self, container, .recovery)
    }

    /// The single reference row of a one-reference report.
    public var reference: RefsReparentReference? {
        references.count == 1 ? references[0] : nil
    }

    /// Bob wrote at least one file, including a partial apply that ended
    /// in an error. Callers refresh on this and never retry automatically.
    public var wroteFiles: Bool {
        applied == true || committed == true || !appliedPaths.isEmpty
    }
}

/// Why a decoded report cannot authorize a write.
public enum RefsReparentReportIssue: Error, Equatable, Sendable {
    case wrongCommand(String?)
    case wrongMode(String?)
    case refused(RefsReparentFailure)
    case notOK
    case referenceCount(Int)
    case wrongReference(String?)
    case wrongDestination(String?)
    case missingOutcome
    case missingDestination
}

/// Validation of Bob's identity and command fields. A dry run authorizes
/// Return only when it is a successful single-reference preview of exactly
/// the frozen note; an apply result offers move-back only through
/// `RefsReparentMoveBackCommand`.
public enum RefsReparentAuthorization {
    public static let outcomes: Set<String> = [
        "moved", "frontmatter_updated", "repaired", "unchanged",
    ]

    /// Checks a dry-run report for the frozen note path. When `route` is
    /// set, the report must name that canonical destination too.
    public static func validatePreview(
        _ response: RefsReparentResponse, notePath: String, route: String? = nil
    ) -> RefsReparentReportIssue? {
        if let issue = validateIdentity(response, notePath: notePath, route: route) {
            return issue
        }
        guard response.mode == "dry_run" else {
            return .wrongMode(response.mode)
        }
        return nil
    }

    /// Checks an apply or move-back report for the frozen note path.
    /// When `route` is set, the report must name that canonical destination.
    public static func validateApplied(
        _ response: RefsReparentResponse, notePath: String, route: String? = nil
    ) -> RefsReparentReportIssue? {
        if let issue = validateIdentity(response, notePath: notePath, route: route) {
            return issue
        }
        guard response.mode != "dry_run" else {
            return .wrongMode(response.mode)
        }
        return nil
    }

    private static func validateIdentity(
        _ response: RefsReparentResponse, notePath: String, route: String?
    ) -> RefsReparentReportIssue? {
        guard response.command == RefsReparentResponse.expectedCommand else {
            return .wrongCommand(response.command)
        }
        if let error = response.error {
            return .refused(error)
        }
        guard response.ok == true else {
            return .notOK
        }
        guard response.references.count == 1 else {
            return .referenceCount(response.references.count)
        }
        let reference = response.references[0]
        guard reference.path == notePath else {
            return .wrongReference(reference.path)
        }
        guard let outcome = reference.outcome, outcomes.contains(outcome) else {
            return .missingOutcome
        }
        guard let reportedRoute = reference.to?.route, !reportedRoute.isEmpty else {
            return .missingDestination
        }
        if let route, !route.isEmpty, reportedRoute != route {
            return .wrongDestination(reportedRoute)
        }
        return nil
    }
}

/// Bob's reverse argv normalized for direct execution through the
/// configured Bob client: the leading `bob` token is removed, every
/// returned locator, destination, and configuration flag is kept, and
/// `-o -f json` is added when absent. Never a shell string; never a
/// manufactured destination.
public struct RefsReparentMoveBackCommand: Equatable, Sendable {
    /// Arguments after the executable, ready for `BobProcessClient`.
    public let arguments: [String]
    /// Bob's label for the action (`move back`).
    public let label: String

    public init?(undo: RefsReparentUndo?) {
        guard let undo, let arguments = Self.normalize(undo.argv) else {
            return nil
        }
        self.arguments = arguments
        let label = undo.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.label = label.isEmpty ? "move back" : label
    }

    /// The move-back command for a successful applied move of `notePath`,
    /// or nil when Bob refused, the report belongs to another note, the
    /// outcome was a repair or no-op, or the undo is missing or malformed.
    public init?(response: RefsReparentResponse, notePath: String) {
        guard RefsReparentAuthorization.validateApplied(response, notePath: notePath) == nil,
            response.applied == true,
            let reference = response.reference,
            ["moved", "frontmatter_updated"].contains(reference.outcome ?? "")
        else {
            return nil
        }
        self.init(undo: reference.undo)
    }

    static let prefix = ["ref", "reparent"]
    private static let offlineFlags: Set<String> = ["-o", "--offline"]
    private static let dryRunFlags: Set<String> = ["-d", "--dry-run"]

    static func normalize(_ argv: [String]) -> [String]? {
        guard argv.count > 1 + prefix.count + 1,
            isBobExecutable(argv[0]),
            Array(argv[1...prefix.count]) == prefix
        else {
            return nil
        }
        let rest = Array(argv[(1 + prefix.count)...])
        guard rest.allSatisfy({ !$0.isEmpty && !$0.contains("\0") }) else {
            return nil
        }
        var hasOffline = false
        var hasJSON = false
        var index = 0
        while index < rest.count {
            let argument = rest[index]
            if argument == "--" {
                break
            }
            if dryRunFlags.contains(argument) || argument.hasPrefix("--dry-run=") {
                return nil
            }
            if offlineFlags.contains(argument) {
                hasOffline = true
            } else if argument == "-f" || argument == "--format" {
                guard index + 1 < rest.count, rest[index + 1] == "json" else {
                    return nil
                }
                hasJSON = true
                index += 1
            } else if argument.hasPrefix("--format=") || argument.hasPrefix("-f") {
                guard argument == "--format=json" || argument == "-fjson" else {
                    return nil
                }
                hasJSON = true
            }
            index += 1
        }
        var flags: [String] = []
        if !hasOffline {
            flags.append("-o")
        }
        if !hasJSON {
            flags += ["-f", "json"]
        }
        return prefix + flags + rest
    }

    private static func isBobExecutable(_ token: String) -> Bool {
        token == "bob" || (token.hasPrefix("/") && token.hasSuffix("/bob"))
    }
}

/// Maps transport failures to the report's failure shape.
public enum RefsReparentProblemMapping {
    public static let invalidResponse = RefsReparentFailure(
        code: "invalid_response",
        message: "Bob's reparent report did not match this reference."
    )

    public static func responseProblem(_ response: RefsReparentResponse) -> RefsReparentFailure? {
        if let error = response.error {
            return error
        }
        if response.ok != true {
            return RefsReparentFailure(
                code: "not_ok", message: "Bob did not complete the parent change.")
        }
        return nil
    }

    public static func problem(for issue: RefsReparentReportIssue) -> RefsReparentFailure {
        if case .refused(let failure) = issue {
            return failure
        }
        return invalidResponse
    }

    public static func transportProblem(for error: Error) -> RefsReparentFailure {
        if let clientError = error as? BobClientError {
            switch clientError {
            case .timedOut:
                return RefsReparentFailure(
                    code: "timed_out",
                    message: "Changing the parent took too long and was stopped.",
                    hint: "Check the vault's state before trying again; Bob may have applied it."
                )
            case .processFailed(_, let exitStatus, _) where exitStatus == 2:
                return RefsReparentFailure(
                    code: "bob_too_old",
                    message: "This bob can't change reference parents yet — update bob on this Mac"
                )
            case .schemaMismatch(_, _, let actual):
                return RefsReparentFailure(
                    code: "unsupported_schema",
                    message:
                        "This bob reports reparent schema \(actual), which Bob Refs can't read.",
                    hint: "Update Bob Mac Capture or bob so they agree."
                )
            default:
                break
            }
        }
        return RefsReparentFailure(
            code: "transport",
            message: boundedProcessText(String(describing: error))
        )
    }
}

// MARK: - Capability

/// Whether the configured Bob supports `bob ref reparent`, learned only
/// from the exact `ref-reparent` entry in `bob __catalog --protocol 1`.
public enum RefsReparentCapability: Equatable, Sendable {
    /// The catalog lists the exact entry; the action may show.
    case supported
    /// A definitive negative for this executable: an older Bob, an
    /// unsupported or malformed catalog, or no matching entry. Hidden until
    /// an explicit Recheck or an executable change.
    case unsupported
    /// Not known yet (never probed, transient failure, or the executable
    /// changed mid-probe). Hidden; the next explicit refresh may retry.
    case unknown

    public var showsAction: Bool { self == .supported }
}

/// The only `bob __catalog --protocol 1` fields Change Parent reads.
struct RefsCatalogDocument: Decodable {
    struct Entry: Decodable {
        let id: String?
        let path: [String]?

        private enum CodingKeys: String, CodingKey {
            case id, path
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = lenient(String.self, container, .id)
            path = lenient([String].self, container, .path)
        }
    }

    let schemaVersion: Int
    let ok: Bool?
    let protocolVersion: Int?
    let entries: [Entry]?

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case ok
        case protocolVersion = "protocol"
        case entries
    }
}

public enum RefsReparentCatalog {
    public static let protocolVersion = 1
    public static let entryID = "ref-reparent"
    public static let entryPath = ["ref", "reparent"]
    public static let arguments = ["__catalog", "--protocol", "1"]

    /// Classifies one finished catalog process. Exit 2 without a catalog is
    /// an older Bob's usage error; any other failure without a decodable
    /// catalog is transient.
    public static func capability(
        exitStatus: Int32, stdout: String
    ) -> RefsReparentCapability {
        let trimmed = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return exitStatus == 2 ? .unsupported : .unknown
        }
        guard
            let document = try? JSONDecoder().decode(
                RefsCatalogDocument.self, from: Data(trimmed.utf8))
        else {
            return exitStatus == 0 || exitStatus == 2 ? .unsupported : .unknown
        }
        guard exitStatus == 0, document.schemaVersion == 1, document.ok == true,
            document.protocolVersion == protocolVersion,
            let entries = document.entries
        else {
            return .unsupported
        }
        let listed = entries.contains { $0.id == entryID && $0.path == entryPath }
        return listed ? .supported : .unsupported
    }
}

/// Per-executable capability memory. A verdict is stored only for the
/// identity that was current when the probe started and is still current
/// when it finishes, and only if no Recheck reset happened meanwhile, so an
/// old process completing after executable replacement never answers for
/// the new one. Transient (`.unknown`) results are never stored.
public final class RefsReparentCapabilityCache: @unchecked Sendable {
    private let lock = NSLock()
    private var verdicts: [String: RefsReparentCapability] = [:]
    private var epoch: UInt64 = 0

    public init() {}

    public func cached(identity: String) -> RefsReparentCapability? {
        lock.lock()
        defer { lock.unlock() }
        return verdicts[identity]
    }

    /// Recheck: forget every stored verdict.
    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        verdicts.removeAll()
        epoch &+= 1
    }

    /// Returns the stored verdict for the current identity, or runs `probe`
    /// and stores its definitive verdict when the identity and epoch held.
    public func resolve(
        identity currentIdentity: @Sendable () -> String,
        probe: @Sendable () async -> RefsReparentCapability
    ) async -> RefsReparentCapability {
        let identity = currentIdentity()
        let start = lookup(identity: identity)
        if let verdict = start.verdict {
            return verdict
        }
        let verdict = await probe()
        guard currentIdentity() == identity else {
            return .unknown
        }
        return store(verdict, identity: identity, startEpoch: start.epoch)
    }

    private func lookup(identity: String) -> (verdict: RefsReparentCapability?, epoch: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        return (verdicts[identity], epoch)
    }

    private func store(
        _ verdict: RefsReparentCapability, identity: String, startEpoch: UInt64
    ) -> RefsReparentCapability {
        lock.lock()
        defer { lock.unlock() }
        guard epoch == startEpoch else {
            return .unknown
        }
        if verdict != .unknown {
            verdicts[identity] = verdict
        }
        return verdict
    }
}

// MARK: - Last-used destination

/// Change Parent's last-used destination, stored apart from Capture's
/// File-under choice and scoped to one vault so another vault's route never
/// ranks first.
public struct RefsReparentLastUsedStore: @unchecked Sendable {
    public static let defaultsKey = "refsReparentLastUsedParent"

    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = Self.defaultsKey) {
        self.defaults = defaults
        self.key = key
    }

    public func route(forVault vault: String) -> String? {
        let stored = defaults.dictionary(forKey: key) as? [String: String]
        return stored?[vault]
    }

    public func remember(route: String, forVault vault: String) {
        var stored = (defaults.dictionary(forKey: key) as? [String: String]) ?? [:]
        stored[vault] = route
        defaults.set(stored, forKey: key)
    }

    public func forget(vault: String) {
        var stored = (defaults.dictionary(forKey: key) as? [String: String]) ?? [:]
        stored[vault] = nil
        defaults.set(stored, forKey: key)
    }
}
