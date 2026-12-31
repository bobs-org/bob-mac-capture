@preconcurrency import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

public struct BobProcessResult: Equatable {
    public let generation: UInt64
    public let command: [String]
    public let exitStatus: Int32
    public let stdout: String
    public let stderr: String
}

/// A deliberate answer to Bob's successor-offer prompt. Keys are Bob's
/// opaque identities, kept in display order; `.none` is distinct from no
/// decision so an explicit empty choice can be committed safely.
public enum CapturePullInSelection: Equatable, Sendable {
    case keys([String])
    case none
}

/// One inbox-route answer: Bob's opaque candidate key plus the destination
/// vault-relative path, or nil to keep the candidate in its inbox. Keys stay
/// opaque; the client never parses them.
public struct CaptureInboxRouteSubmission: Equatable, Sendable {
    public let key: String
    public let destination: String?

    public init(key: String, destination: String? = nil) {
        self.key = key
        self.destination = destination
    }
}

/// One `bob relations rename` answer: bob's previewed or applied rename, or
/// bob's refusal (`ok: false` with a `code` like `label_exists` and a
/// human message the card renders inline).
public enum RelationRenameResult: Equatable, Sendable {
    case renamed(CaptureRelationRenameResponse)
    case refused(code: String, message: String)
}

/// One `bob relations describe` answer. Bob's `unchanged` refusal means the
/// label already carries exactly this sentence, so it counts as described.
public enum RelationDescribeResult: Equatable, Sendable {
    case described
    case refused(code: String, message: String)
}

/// The thin envelope every `bob relations rename` and `describe` answer
/// carries. `ok: true` rename bodies decode as
/// `CaptureRelationRenameResponse`; `ok: false` bodies carry only `code` and
/// `message`.
struct RelationRenameEnvelope: Decodable {
    let ok: Bool
    let code: String?
    let message: String?

    private enum CodingKeys: String, CodingKey {
        case ok
        case code
        case message
    }
}

/// Typed `bob gkeep status` failure document (`ok: false`, exit 2).
/// Bob prints the actionable `error` on stdout with empty stderr, so
/// the client decodes it before falling back to a generic failure.
struct KeepStatusErrorEnvelope: Decodable {
    let ok: Bool
    let error: KeepStatusErrorDetails?

    private enum CodingKeys: String, CodingKey {
        case ok
        case error
    }
}

struct KeepStatusErrorDetails: Decodable {
    let kind: String
    let message: String
    let hint: String?

    private enum CodingKeys: String, CodingKey {
        case kind
        case message
        case hint
    }
}

private actor SnoozeAddProcessLane {
    private var occupied = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !occupied {
            occupied = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if waiters.isEmpty {
            occupied = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}

public final class BobProcessClient: @unchecked Sendable {
    // Every `bob` invocation is local, offline, and expected to finish in well under a
    // second; 20s is a generous bound that only fires for a genuinely wedged process
    // (missing dependency, stuck filesystem mount) so the panel can never wait forever.
    public static let defaultTimeout: TimeInterval = 20
    /// When a newer request is waiting on a cancelling lane, terminate the
    /// in-flight process only after this bound so a slow but live parse can
    /// still land. Explicit hide/discard/submit cancels still terminate at
    /// once.
    public static let supersededLaneBound: TimeInterval = 8
    /// Keystroke `capture-complete` work. Background prefetch uses
    /// `completionBackgroundLane` so the two never kill each other.
    public static let completionLane = "completion"
    public static let completionBackgroundLane = "completion-background"
    /// Speculative history reads must never replace a foreground or warm Open read.
    public static let closedTaskCacheLane = "completion-closed-cache"
    /// Go To rows. Its own lane, so a slow draft completion neither
    /// delays the card nor replaces its fetch, and the card never cancels
    /// draft work it will need again after Escape.
    public static let gotoLane = "completion-goto"
    /// The one copy that Return asks for on the Duplicate card.
    public static let taskDuplicateLane = "task-duplicate"
    /// Bob reads one note and parses the draft a few times. Three seconds is
    /// long past useful, and the draft stays open meanwhile.
    public static let taskDuplicateTimeout: TimeInterval = 3
    /// Independent `gkeep-status` lane for the Keep mark. It never
    /// shares a lane with or delays the agenda, walks, or capture
    /// lanes, and it is non-cancelling.
    public static let keepStatusLane = "gkeep-status"
    /// Timeout for the Keep lane: bob's never-prompting token read
    /// (10 s) plus the 30 s snapshot deadline, with slack. The
    /// default 20 s would kill legitimate checks.
    public static let keepStatusTimeout: TimeInterval = 60
    /// Independent `bob --version` lane for the capture-panel title. It
    /// never shares a lane with or delays agenda, walks, or capture
    /// lanes, and it is non-cancelling.
    public static let bobVersionLane = "bob-version"
    /// Timeout for `bob --version`: the command is milliseconds of
    /// work and never touches the vault.
    public static let bobVersionTimeout: TimeInterval = 5
    /// Independent lane for the conflict badge. It never shares a lane with
    /// or delays the agenda, walks, or capture lanes, and a newer check never
    /// cancels one that is running.
    public static let conflictsLane = "conflicts"
    /// Independent lane for the machines' free agent room. It waits on the
    /// network, so it never shares a lane with local work.
    public static let machineCapacityLane = "machine-capacity"
    /// Bob gives each machine two seconds and another caller's fetch three.
    public static let machineCapacityTimeout: TimeInterval = 10

    private let executablePath: String
    private let environment: [String: String]
    private let decoder: JSONDecoder
    private let snoozeAddLane = SnoozeAddProcessLane()
    private let stateQueue = DispatchQueue(label: "org.bobs.bob-mac-capture.process-client")
    private var activeProcesses: [String: ActiveProcess] = [:]
    private var laneTurns: [String: LaneTurnState] = [:]
    /// Runs after a cancelling lane grants a turn and before cancellation is
    /// checked. Tests use this to exercise the grant/cancel race deterministically.
    var laneTurnGrantedHookForTests: (@Sendable () -> Void)?
    private var activeGeneration: UInt64 = 0
    private var unsupportedGuardIdentity: String?
    private var unsupportedGuardFlags: Set<String> = []
    private var unsupportedRelatedIdentity: String?
    private var unsupportedSplitIdentity: String?
    private var unsupportedTaskDuplicateIdentity: String?
    private var unsupportedGmailPeekIdentity: String?
    private var unsupportedGcalNoteIdentity: String?
    private var unsupportedMeetingNotesIdentity: String?
    private var unsupportedLogHistoryIdentity: String?
    private var unsupportedLinksOnlyIdentity: String?
    private var unsupportedGotoIdentity: String?
    private var unsupportedSnoozeWakeIdentity: String?
    private var unsupportedSnoozeListIdentity: String?
    private var unsupportedSnoozeAddIdentity: String?
    private var unsupportedTaskLinksIdentity: String?
    private var unsupportedOpenFirstIdentity: String?
    private var unsupportedPullInClosedIdentity: String?
    private var unsupportedDraftCandidatesIdentity: String?
    private var savedTemplatesIdentity: String?
    /// Per-executable memory that some decoded capture JSON carried
    /// `inbox_route.supported == true`. Once remembered for the current
    /// executable identity, every real submit sends
    /// `--require-inbox-route-choice`, so "always" holds even when Return
    /// beats the live preview.
    private var inboxRouteCapabilityIdentities: Set<String> = []
    /// Requirement-card support is learned only from Bob's positive
    /// `pull_in.reqs.supported` response and remains scoped to that executable.
    private var requirementChoiceCapabilityIdentities: Set<String> = []
    /// Copy-text support is learned from a successful capture response and
    /// remains scoped to the executable that returned it.
    private var copyTextCapabilityIdentities: Set<String> = []
    /// Took (`-T/--took`) support is learned from a decoded
    /// `past_record.supported == true` response and remains scoped to that
    /// executable. Older binaries file unknown flags as text, so `-T` is
    /// never emitted without this proof.
    private var tookCapabilityIdentities: Set<String> = []

    public init(
        executablePath: String,
        environment: [String: String],
        decoder: JSONDecoder = BobProcessClient.makeDecoder()
    ) {
        self.executablePath = executablePath
        self.environment = environment
        self.decoder = decoder
    }

    public static func makeDecoder() -> JSONDecoder {
        JSONDecoder()
    }

    /// Test seam: when set, `identityToken` uses this instead of stating the
    /// executable. Production leaves it nil.
    var identityTokenProvider: (() -> String)?

    /// Changes if the resolved executable is replaced in place, which
    /// invalidates the cached compatibility result for its guard flags.
    public var identityToken: String {
        if let identityTokenProvider {
            return identityTokenProvider()
        }
        return fileIdentityToken()
    }

    /// Stable namespace for per-vault presentation preferences. `BOB_DIR` is
    /// the configured vault root; when Bob uses its default configuration,
    /// the config file (or home directory) keeps that preference separate
    /// from other Bob setups on this machine.
    public var vaultDirectoryIdentity: String {
        let path = environment["BOB_DIR"] ?? environment["BOB_CONFIG_FILE"]
            ?? environment["HOME"] ?? "default"
        return URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
            .standardizedFileURL.path
    }

    /// Whether captures land in `directory`, the `bob_dir` Bob reported. True
    /// when either side leaves the vault unnamed, as an older Bob does.
    public func capturesInto(vault directory: String?) -> Bool {
        guard let directory, !directory.isEmpty,
            let configured = environment["BOB_DIR"], !configured.isEmpty
        else {
            return true
        }
        func resolved(_ path: String) -> String {
            URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
                .resolvingSymlinksInPath().standardizedFileURL.path
        }
        return resolved(directory) == resolved(configured)
    }

    private func fileIdentityToken() -> String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: executablePath)
        let device = attributes?[.systemNumber].map { String(describing: $0) } ?? "?"
        let inode = attributes?[.systemFileNumber].map { String(describing: $0) } ?? "?"
        let size = attributes?[.size].map { String(describing: $0) } ?? "?"
        let modified = attributes?[.modificationDate].map { String(describing: $0) } ?? "?"
        return "\(executablePath)|\(device)|\(inode)|\(size)|\(modified)"
    }

    public var refuseOverrideKnownUnsupported: Bool {
        guardFlagKnownUnsupported("--refuse-override")
    }

    /// Whether this executable already rejected `--require-inbox-route-choice`
    /// as an unexpected argument. Scoped to the current Bob file identity, so
    /// replacing Bob retries the guard once.
    public var requireInboxRouteChoiceKnownUnsupported: Bool {
        guardFlagKnownUnsupported("--require-inbox-route-choice")
    }

    /// Whether any decoded capture JSON from the current executable advertised
    /// `inbox_route.supported == true`. Remembered per executable identity, so
    /// replacing Bob clears the memory.
    public var inboxRouteCapabilityKnown: Bool {
        stateQueue.sync {
            inboxRouteCapabilityIdentities.contains(identityToken)
        }
    }

    /// Whether this executable positively advertised `copy_text.supported`.
    public var copyTextCapabilityKnown: Bool {
        let identity = identityToken
        return stateQueue.sync {
            copyTextCapabilityIdentities.contains(identity)
        }
    }

    /// A proof suitable for a later guarded preview or submit. Replacing Bob
    /// changes the executable identity and makes this return nil.
    public var requirementChoiceCapabilityProof: CaptureRequirementCapabilityProof? {
        let identity = identityToken
        guard stateQueue.sync(execute: {
            requirementChoiceCapabilityIdentities.contains(identity)
        }) else {
            return nil
        }
        return CaptureRequirementCapabilityProof(executableIdentity: identity)
    }

    /// Whether the current executable advertised `past_record.supported`.
    /// Same-module check for callers that only need currency, not the proof.
    public var hasCurrentTookCapability: Bool {
        if case .some = tookCapabilityProof {
            return true
        }
        return false
    }

    /// A proof that this executable advertised `past_record.supported`.
    /// Replacing Bob changes the identity and makes this return nil.
    public var tookCapabilityProof: CaptureTookCapabilityProof? {
        let identity = identityToken
        guard stateQueue.sync(execute: {
            tookCapabilityIdentities.contains(identity)
        }) else {
            return nil
        }
        return CaptureTookCapabilityProof(executableIdentity: identity)
    }

    /// Records that the current executable advertised inbox-route support.
    /// Callers may also rely on `decodeCaptureResult` remembering it
    /// automatically from any decoded capture response.
    public func rememberInboxRouteCapability() {
        let identity = identityToken
        stateQueue.sync {
            _ = inboxRouteCapabilityIdentities.insert(identity)
        }
    }

    /// Whether this executable has already rejected `ref scan -a`. The
    /// answer is scoped to the current Bob file identity, so replacing Bob
    /// retries the flag once.
    public var attendedFlagKnownUnsupported: Bool {
        guardFlagKnownUnsupported("-a")
    }

    /// Whether this executable has already rejected `ref scan -p` /
    /// `--pdf`. Scoped to the current Bob file identity, so replacing Bob
    /// retries the flag once.
    public var pdfFlagKnownUnsupported: Bool {
        guardFlagKnownUnsupported("-p")
    }

    /// Records that the current executable rejected `-p`/`--pdf`.
    public func rememberPdfFlagUnsupported() {
        rememberGuardFlagUnsupported("-p")
    }

    /// Whether this executable has already rejected `capture-related`. The
    /// answer is scoped to the current Bob file identity, so replacing Bob
    /// retries the capability once.
    public var captureRelatedKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedRelatedIdentity else { return false }
            let identity = identityToken
            if unsupportedRelatedIdentity != identity {
                self.unsupportedRelatedIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether this executable has already rejected `gmail peek`. The
    /// answer is scoped to the current Bob file identity, so replacing Bob
    /// retries the capability once.
    public var gmailPeekKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedGmailPeekIdentity else { return false }
            let identity = identityToken
            if unsupportedGmailPeekIdentity != identity {
                self.unsupportedGmailPeekIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether this executable has already rejected `gcal note`. Cached per
    /// executable identity so replacing Bob permits a fresh capability probe.
    public var gcalNoteKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedGcalNoteIdentity else { return false }
            let identity = identityToken
            if unsupportedGcalNoteIdentity != identity {
                self.unsupportedGcalNoteIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether this executable has already rejected `ref meet`. The cache is
    /// scoped to the executable identity, so replacing Bob permits a new probe.
    public var meetingNotesKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedMeetingNotesIdentity else { return false }
            let identity = identityToken
            if unsupportedMeetingNotesIdentity != identity {
                self.unsupportedMeetingNotesIdentity = nil
                return false
            }
            return true
        }
    }

    /// Forget an unsupported result so callers can explicitly recheck Bob.
    public func recheckMeetingNotesCapability() {
        stateQueue.sync {
            unsupportedMeetingNotesIdentity = nil
        }
    }

    /// Whether this executable has already rejected `logs list`. Cached per
    /// executable identity so replacing Bob permits a fresh capability probe.
    public var logHistoryKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedLogHistoryIdentity else { return false }
            let identity = identityToken
            if unsupportedLogHistoryIdentity != identity {
                self.unsupportedLogHistoryIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether this executable has already rejected `capture-complete
    /// --links-only`. Cached per executable identity so replacing Bob
    /// permits a fresh capability probe.
    public var linksOnlyKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedLinksOnlyIdentity else { return false }
            let identity = identityToken
            if unsupportedLinksOnlyIdentity != identity {
                self.unsupportedLinksOnlyIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether this executable has already rejected `capture-complete
    /// --goto`. Cached per executable identity like `--links-only`, so
    /// replacing Bob permits a fresh capability probe.
    public var gotoKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedGotoIdentity else { return false }
            let identity = identityToken
            if unsupportedGotoIdentity != identity {
                self.unsupportedGotoIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether this executable has already rejected `capture-complete
    /// --task-links`. Cached per executable identity like `--links-only`, so
    /// replacing Bob permits a fresh capability probe. Bob without `-T`
    /// still serves `[[` completion; only `((` stays literal.
    public var taskLinksKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedTaskLinksIdentity else { return false }
            let identity = identityToken
            if unsupportedTaskLinksIdentity != identity {
                self.unsupportedTaskLinksIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether this executable rejected `capture-complete --open-first`.
    /// The client remembers this per Bob file identity and falls back to the
    /// full default response on later calls.
    public var openFirstKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedOpenFirstIdentity else { return false }
            let identity = identityToken
            if unsupportedOpenFirstIdentity != identity {
                self.unsupportedOpenFirstIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether this executable rejected `capture-complete --draft-candidates`.
    /// Remembered per Bob file identity. Grammar 53 can predate the flag, so
    /// the grammar gate alone does not prove support.
    public var draftCandidatesKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedDraftCandidatesIdentity else { return false }
            let identity = identityToken
            if unsupportedDraftCandidatesIdentity != identity {
                self.unsupportedDraftCandidatesIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether `text` reaches a child process byte for byte. On macOS
    /// Foundation's `Process` decomposes its arguments (`é` becomes `e` and
    /// U+0301), so Bob's byte offsets for such a draft are not this draft's.
    public static func argumentKeepsItsBytes(_ text: String) -> Bool {
        text.utf8.elementsEqual(text.decomposedStringWithCanonicalMapping.utf8)
    }

    public func captureParse(
        _ draft: String,
        lane: String = "parse"
    ) async throws -> CaptureParseResponse {
        let result = try await runProcess(
            arguments: ["capture-parse", "--format", "json"], draft: draft, lane: lane
        )
        return try decodeResult(result, acceptedSchemas: 1...1)
    }

    public var captureSplitKnownUnsupported: Bool {
        let identity = identityToken
        return stateQueue.sync { unsupportedSplitIdentity == identity }
    }

    /// Only an explicit gesture or a rejoin proof asks Bob for this read.
    public func captureSplit(_ draft: String, cursor: Int) async throws -> CaptureSplitResponse {
        let identity = identityToken
        if stateQueue.sync(execute: { unsupportedSplitIdentity == identity }) {
            throw BobClientError.unsupportedCommand("capture-split")
        }
        let result = try await runProcess(
            arguments: ["capture-split", "--cursor", String(cursor), "--format", "json"],
            draft: draft,
            lane: "split"
        )
        if Self.isUnsupportedCommandFailure(
            "capture-split", exitStatus: result.exitStatus,
            stderr: boundedProcessText(result.stderr)
        ) {
            stateQueue.sync { unsupportedSplitIdentity = identity }
            throw BobClientError.unsupportedCommand("capture-split")
        }
        return try CaptureSplitResponse.decode(result, input: draft, cursor: cursor, using: decoder)
    }

    /// Ask Bob for a copy of one saved task, placed for a caret on the 1-based
    /// `line` of `draft`. It never writes. Only an explicit Return calls it.
    public func taskDuplicate(
        notePath: String, ref: String, draft: String, line: Int
    ) async throws -> CaptureTaskDuplicateResponse {
        let identity = identityToken
        if stateQueue.sync(execute: { unsupportedTaskDuplicateIdentity == identity }) {
            throw BobClientError.unsupportedCommand("capture-draft")
        }
        let result = try await run(
            arguments: [
                "capture-draft", "--format", "json", "--note", notePath, "--task-ref", ref,
                "--at", String(line), "--", draft,
            ],
            lane: Self.taskDuplicateLane,
            timeout: Self.taskDuplicateTimeout
        )
        let stderr = boundedProcessText(result.stderr)
        let isOld =
            Self.isUnsupportedCommandFailure(
                "capture-draft", exitStatus: result.exitStatus, stderr: stderr)
            || (result.exitStatus == 2
                && ["'--task-ref'", "'--at'"].contains {
                    Self.isUnsupportedOptionFailure(stderr: stderr, option: $0)
                })
        if isOld {
            stateQueue.sync { unsupportedTaskDuplicateIdentity = identity }
            throw BobClientError.unsupportedCommand("capture-draft")
        }
        return try CaptureTaskDuplicateResponse.decode(
            result, notePath: notePath, ref: ref, draft: draft, using: decoder
        )
    }

    /// Reads the draft-mode similar-task contract. It uses an independent
    /// process lane so edits cancel a stale related scan without delaying the
    /// parser or live preview. `excluding` names the originals of copies that
    /// are in the draft.
    public func captureRelated(
        _ draft: String, excluding originals: [String] = []
    ) async throws -> CaptureRelatedResponse {
        if captureRelatedKnownUnsupported {
            throw BobClientError.unsupportedCommand("capture-related")
        }

        let arguments =
            ["capture-related", "--format", "json"]
            + originals.flatMap { ["--exclude", $0] } + ["--", draft]
        let result = try await run(arguments: arguments, lane: "related")
        let stderr = boundedProcessText(result.stderr)
        if Self.isUnsupportedCaptureRelatedFailure(exitStatus: result.exitStatus, stderr: stderr) {
            stateQueue.sync {
                unsupportedRelatedIdentity = identityToken
            }
            throw BobClientError.unsupportedCommand("capture-related")
        }

        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let response = try decoder.decode(CaptureRelatedResponse.self, from: Data(trimmedStdout.utf8))
            guard response.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: 1,
                    actual: response.schemaVersion
                )
            }
            guard result.exitStatus == 0 else {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            return response
        } catch let error as BobClientError {
            throw error
        } catch {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    static func isUnsupportedCaptureRelatedFailure(exitStatus: Int32, stderr: String) -> Bool {
        guard exitStatus == 2 else { return false }
        let normalized = stderr.lowercased()
        return normalized.contains("unrecognized subcommand 'capture-related'")
            || normalized.contains("unrecognized subcommand \"capture-related\"")
    }

    /// The words the vault already uses. It reads the whole vault, so it has a
    /// lane of its own and is never asked for on a keystroke. An older bob
    /// throws `unsupportedCommand`.
    public func captureLexicon() async throws -> CaptureLexiconResponse {
        try await decodeTemplateCommand(
            arguments: ["capture-lexicon", "--format", "json"],
            expectedSchema: 1,
            lane: "capture-lexicon"
        )
    }

    /// Reads one Gmail thread's metadata-only preview. It runs on its own
    /// `gmail-peek` process lane so a settled keystroke's peek never delays
    /// the parser or live preview, and a newer keystroke's lane replacement
    /// cancels the stale peek. Peek failures that are not capability probes
    /// surface to the caller; the panel keeps the offline line.
    public func gmailPeek(_ url: String) async throws -> CaptureGmailPeekResponse {
        if gmailPeekKnownUnsupported {
            throw BobClientError.unsupportedCommand("gmail peek")
        }

        let arguments = ["gmail", "peek", url, "-f", "json"]
        let result = try await run(arguments: arguments, lane: "gmail-peek")
        let stderr = boundedProcessText(result.stderr)
        if Self.isUnsupportedGmailPeekFailure(exitStatus: result.exitStatus, stderr: stderr) {
            stateQueue.sync {
                unsupportedGmailPeekIdentity = identityToken
            }
            throw BobClientError.unsupportedCommand("gmail peek")
        }

        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let response = try decoder.decode(
                CaptureGmailPeekResponse.self, from: Data(trimmedStdout.utf8))
            guard response.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: 1,
                    actual: response.schemaVersion
                )
            }
            guard result.exitStatus == 0 else {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            return response
        } catch let error as BobClientError {
            throw error
        } catch {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    static func isUnsupportedGmailPeekFailure(exitStatus: Int32, stderr: String) -> Bool {
        guard exitStatus == 2 else { return false }
        let normalized = stderr.lowercased()
        return normalized.contains("unrecognized subcommand 'peek'")
            || normalized.contains("unrecognized subcommand \"peek\"")
            || normalized.contains("unrecognized subcommand 'gmail'")
            || normalized.contains("unrecognized subcommand \"gmail\"")
    }

    /// Reads Bob's private event-note JSON contract. Each operation has its
    /// own lane; mutation calls share a non-cancelling lane and are serialized
    /// by the event-note model.
    public func gcalNoteList() async throws -> GcalNoteListResponse {
        try await decodeGcalNote(
            arguments: ["gcal", "note", "-l", "-a", "-f", "json"],
            as: GcalNoteListResponse.self,
            lane: "gcal-note-list"
        )
    }

    /// Select an event by the identity returned from Bob, or pass the user's
    /// original title/Calendar URL as `query` and let Bob resolve it.
    public func gcalNoteShow(
        query: String? = nil,
        eventID: String? = nil,
        calendarID: String? = nil,
        scope: GcalNoteScope? = nil
    ) async throws -> GcalNoteShowResponse {
        var arguments = Self.gcalNoteSelectionArguments(
            query: query, eventID: eventID, calendarID: calendarID, scope: scope)
        arguments += ["-f", "json"]
        return try await decodeGcalNote(
            arguments: arguments,
            as: GcalNoteShowResponse.self,
            lane: "gcal-note-show"
        )
    }

    public func gcalNotePreview(
        text: String,
        query: String? = nil,
        eventID: String? = nil,
        calendarID: String? = nil,
        scope: GcalNoteScope? = nil
    ) async throws -> GcalNoteWriteResponse {
        var arguments = Self.gcalNoteSelectionArguments(
            query: query, eventID: eventID, calendarID: calendarID, scope: scope)
        arguments += ["-d", "-f", "json", "--", text]
        return try await decodeGcalNote(
            arguments: arguments,
            as: GcalNoteWriteResponse.self,
            lane: "gcal-note-preview"
        )
    }

    public func gcalNoteSave(
        text: String,
        eventID: String,
        calendarID: String,
        scope: GcalNoteScope
    ) async throws -> GcalNoteWriteResponse {
        var arguments = Self.gcalNoteSelectionArguments(
            query: nil, eventID: eventID, calendarID: calendarID, scope: scope)
        arguments += ["-f", "json", "--", text]
        return try await decodeGcalNote(
            arguments: arguments,
            as: GcalNoteWriteResponse.self,
            lane: "gcal-note-write",
            cancelsPreviousInLane: false
        )
    }

    public func gcalNoteClear(
        eventID: String,
        calendarID: String,
        scope: GcalNoteScope
    ) async throws -> GcalNoteWriteResponse {
        var arguments = Self.gcalNoteSelectionArguments(
            query: nil, eventID: eventID, calendarID: calendarID, scope: scope)
        arguments += ["-c", "-f", "json"]
        return try await decodeGcalNote(
            arguments: arguments,
            as: GcalNoteWriteResponse.self,
            lane: "gcal-note-write",
            cancelsPreviousInLane: false
        )
    }

    /// Lists Bob's recent meeting rows. This uses its own lane so the list can
    /// finish independently of clipboard preview.
    public func meetingNotesList() async throws -> MeetingNotesListResponse {
        try await decodeMeetingNotes(
            arguments: ["ref", "meet", "-l", "-f", "json"],
            as: MeetingNotesListResponse.self,
            lane: "meeting-notes-list"
        )
    }

    /// Reads the system clipboard through Bob and previews the proposed filing.
    /// Event references are appended as one opaque argv element.
    public func meetingNotesPreview(
        _ options: MeetingNotesOptions
    ) async throws -> MeetingNotesResponse {
        var arguments = Self.meetingNotesArguments(options)
        arguments += ["-c", "-d", "-f", "json"]
        return try await decodeMeetingNotes(
            arguments: arguments,
            as: MeetingNotesResponse.self,
            lane: "meeting-notes-preview"
        )
    }

    /// Files only the clipboard bytes Bob previewed. The longer, bounded
    /// timeout allows PDF rendering; this lane is never replaced by a later
    /// request, and reads use separate lanes.
    public func meetingNotesFile(
        _ request: MeetingNotesFileRequest
    ) async throws -> MeetingNotesResponse {
        var arguments = Self.meetingNotesArguments(request.options)
        arguments += ["-c", "-f", "json", "--expect-sha256", request.sha256]
        return try await decodeMeetingNotes(
            arguments: arguments,
            as: MeetingNotesResponse.self,
            lane: "meeting-notes-write",
            cancelsPreviousInLane: false,
            timeout: 180
        )
    }

    public func cancelMeetingNotesReads() {
        cancelLanes(["meeting-notes-list", "meeting-notes-preview"])
    }

    private static func meetingNotesArguments(_ options: MeetingNotesOptions) -> [String] {
        var arguments = ["ref", "meet"]
        if let eventToken = options.eventToken {
            arguments.append(eventToken)
        }
        if let parent = options.parent {
            arguments += ["--parent", parent]
        }
        if let status = options.status {
            arguments += ["--status", status.rawValue]
        }
        if options.overwrite {
            arguments.append("--overwrite")
        }
        return arguments
    }

    private func decodeMeetingNotes<T: Decodable & SchemaVersioned>(
        arguments: [String],
        as type: T.Type,
        lane: String,
        cancelsPreviousInLane: Bool = true,
        timeout: TimeInterval = BobProcessClient.defaultTimeout
    ) async throws -> T {
        if meetingNotesKnownUnsupported {
            throw BobClientError.unsupportedCommand("ref meet")
        }
        do {
            return try await decodeReport(
                arguments: arguments,
                expectedSchema: 1,
                lane: lane,
                cancelsPreviousInLane: cancelsPreviousInLane,
                timeout: timeout
            )
        } catch let error as BobClientError {
            if case .processFailed(_, let exitStatus, let stderr) = error,
                Self.isUnsupportedMeetingNotesFailure(exitStatus: exitStatus, stderr: stderr)
            {
                stateQueue.sync {
                    unsupportedMeetingNotesIdentity = identityToken
                }
                throw BobClientError.unsupportedCommand("ref meet")
            }
            throw error
        }
    }

    static func isUnsupportedMeetingNotesFailure(exitStatus: Int32, stderr: String) -> Bool {
        guard exitStatus == 2 else { return false }
        let normalized = stderr.lowercased()
        return normalized.hasPrefix("error: unrecognized subcommand 'meet'")
            || normalized.hasPrefix("error: unrecognized subcommand \"meet\"")
    }

    private static func gcalNoteSelectionArguments(
        query: String?,
        eventID: String?,
        calendarID: String?,
        scope: GcalNoteScope?
    ) -> [String] {
        var arguments = ["gcal", "note"]
        if let eventID {
            arguments += ["-i", eventID]
        }
        if let calendarID {
            arguments += ["-C", calendarID]
        }
        if let scope {
            arguments += ["-s", scope.wireValue]
        }
        if let query {
            arguments.append(query)
        }
        return arguments
    }

    private func decodeGcalNote<T: Decodable & SchemaVersioned>(
        arguments: [String],
        as type: T.Type,
        lane: String,
        cancelsPreviousInLane: Bool = true
    ) async throws -> T {
        if gcalNoteKnownUnsupported {
            throw BobClientError.unsupportedCommand("gcal note")
        }
        do {
            return try await decodeReport(
                arguments: arguments,
                expectedSchema: 1,
                lane: lane,
                cancelsPreviousInLane: cancelsPreviousInLane
            )
        } catch let error as BobClientError {
            if case .processFailed(_, let exitStatus, let stderr) = error,
                Self.isUnsupportedGcalNoteFailure(exitStatus: exitStatus, stderr: stderr)
            {
                stateQueue.sync {
                    unsupportedGcalNoteIdentity = identityToken
                }
                throw BobClientError.unsupportedCommand("gcal note")
            }
            throw error
        }
    }

    static func isUnsupportedGcalNoteFailure(exitStatus: Int32, stderr: String) -> Bool {
        guard exitStatus == 2 else { return false }
        let normalized = stderr.lowercased()
        return normalized.contains("unrecognized subcommand 'gcal'")
            || normalized.contains("unrecognized subcommand \"gcal\"")
            || normalized.contains("unrecognized subcommand 'note'")
            || normalized.contains("unrecognized subcommand \"note\"")
    }

    static func isUnsupportedRelationsFailure(exitStatus: Int32, stderr: String) -> Bool {
        guard exitStatus == 2 else { return false }
        let normalized = stderr.lowercased()
        return normalized.contains("unrecognized subcommand 'relations'")
            || normalized.contains("unrecognized subcommand \"relations\"")
    }

    public func capturePomodoros(includeCompleted: Bool = false) async throws
        -> CapturePomodorosResponse
    {
        var arguments = ["capture-pomodoros", "--format", "json"]
        if includeCompleted {
            arguments.append("--all")
        }
        let response: CapturePomodorosResponse = try await decode(
            arguments: arguments,
            expectedSchema: 1,
            lane: "pomodoros"
        )
        return response
    }

    /// Today's agenda from `bob capture-pomodoros --tasks --format json`.
    /// Byte-identical stdout is a no-op: when `previous` matches the fresh
    /// output bytes, nothing is decoded and `.unchanged` is returned. An
    /// older bob without `--tasks` fails with clap's unexpected-argument
    /// error, which maps to `BobClientError.unsupportedOption`.
    public func captureAgenda(previous: Data? = nil) async throws -> CaptureAgendaFetch {
        let arguments = ["capture-pomodoros", "--format", "json", "--tasks"]
        let result = try await run(arguments: arguments, lane: "agenda")
        let command = [executablePath] + arguments
        let stderr = boundedProcessText(result.stderr)

        if result.exitStatus != 0 {
            if Self.isUnsupportedOptionFailure(stderr: stderr, option: "--tasks") {
                throw BobClientError.unsupportedOption("--tasks")
            }
            throw BobClientError.processFailed(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        let bytes = Data(result.stdout.utf8)
        if let previous, previous == bytes {
            return .unchanged
        }

        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let snapshot = try decoder.decode(
                CaptureAgendaSnapshot.self,
                from: Data(trimmedStdout.utf8)
            )
            guard snapshot.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: command,
                    expected: 1,
                    actual: snapshot.schemaVersion
                )
            }
            return .changed(snapshot: snapshot, bytes: bytes)
        } catch let error as BobClientError {
            throw error
        } catch {
            throw BobClientError.malformedJSON(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    /// Ask Bob's pinned writer host to wake due snoozed tasks. This command
    /// has its own non-cancelling lane: agenda reads, previews, and repeated
    /// timer notifications must not terminate a writer already in progress.
    public func snoozeWake() async throws -> CaptureSnoozeWakeResponse {
        let identity = identityToken
        let alreadyUnsupported = stateQueue.sync {
            unsupportedSnoozeWakeIdentity == identity
        }
        guard !alreadyUnsupported else {
            throw BobClientError.unsupportedCommand("snooze wake")
        }

        let arguments = ["snooze", "wake", "-q", "-f", "json"]
        let result = try await run(
            arguments: arguments,
            lane: "snooze-wake",
            cancelsPreviousInLane: false,
            timeout: Self.defaultTimeout
        )
        let stderr = boundedProcessText(result.stderr)
        if result.exitStatus != 0 {
            if Self.isUnsupportedSnoozeWakeFailure(
                exitStatus: result.exitStatus,
                stderr: stderr
            ) {
                // Pin the verdict to the executable identity captured at
                // launch: re-reading `identityToken` here could poison a
                // replacement executable installed mid-flight.
                stateQueue.sync {
                    unsupportedSnoozeWakeIdentity = identity
                }
                throw BobClientError.unsupportedCommand("snooze wake")
            }
            throw BobClientError.processFailed(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let response = try decoder.decode(
                CaptureSnoozeWakeResponse.self,
                from: Data(trimmedStdout.utf8)
            )
            guard response.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: 1,
                    actual: response.schemaVersion
                )
            }
            return response
        } catch let error as BobClientError {
            throw error
        } catch {
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    /// Whether this executable has already rejected `snooze list`. Cached
    /// per executable identity so replacing Bob permits a fresh probe.
    public var snoozeListKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedSnoozeListIdentity else { return false }
            let identity = identityToken
            if unsupportedSnoozeListIdentity != identity {
                self.unsupportedSnoozeListIdentity = nil
                return false
            }
            return true
        }
    }

    /// Whether this executable has already rejected `snooze add`. Cached
    /// per executable identity so replacing Bob permits a fresh probe.
    public var snoozeAddKnownUnsupported: Bool {
        stateQueue.sync {
            guard let unsupportedSnoozeAddIdentity else { return false }
            let identity = identityToken
            if unsupportedSnoozeAddIdentity != identity {
                self.unsupportedSnoozeAddIdentity = nil
                return false
            }
            return true
        }
    }

    /// Reads bob's snooze list (`bob snooze -f json`) on its own
    /// `snooze-list` lane so agenda reads and wake writes never cancel it
    /// and it never cancels them. An older bob without the `snooze`
    /// subcommand fails with clap's unrecognized-subcommand error, which
    /// maps to `BobClientError.unsupportedCommand`.
    public func snoozeList() async throws -> SnoozeWakeListResponse {
        try await snoozeList(lane: "snooze-list", cancelsPreviousInLane: true)
    }

    /// A notice-verification read uses its own non-cancelling process lane.
    /// HUD revalidation and coordinator verification therefore cannot
    /// terminate each other's reads.
    public func snoozeListForWakeVerification() async throws -> SnoozeWakeListResponse {
        try await snoozeList(lane: "snooze-notice-verify", cancelsPreviousInLane: false)
    }

    private func snoozeList(
        lane: String, cancelsPreviousInLane: Bool
    ) async throws -> SnoozeWakeListResponse {
        let identity = identityToken
        let alreadyUnsupported = stateQueue.sync {
            unsupportedSnoozeListIdentity == identity
        }
        guard !alreadyUnsupported else {
            throw BobClientError.unsupportedCommand("snooze list")
        }

        let arguments = ["snooze", "-f", "json"]
        let result = try await run(
            arguments: arguments,
            lane: lane,
            cancelsPreviousInLane: cancelsPreviousInLane,
            timeout: Self.defaultTimeout
        )
        let stderr = boundedProcessText(result.stderr)
        if result.exitStatus != 0 {
            if Self.isUnsupportedSnoozeFailure(
                exitStatus: result.exitStatus, stderr: stderr)
            {
                stateQueue.sync {
                    unsupportedSnoozeListIdentity = identity
                }
                throw BobClientError.unsupportedCommand("snooze list")
            }
            throw BobClientError.processFailed(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let response = try decoder.decode(
                SnoozeWakeListResponse.self,
                from: Data(trimmedStdout.utf8)
            )
            guard response.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: 1,
                    actual: response.schemaVersion
                )
            }
            return response
        } catch let error as BobClientError {
            throw error
        } catch {
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    /// Applies `+15m` to one snoozed task through
    /// `bob snooze add <route:block-id> +15m -f json`. It shares a
    /// separately serialized, non-cancelling `snooze-add` mutation lane:
    /// UI dismissal and another read must not cancel a started mutation,
    /// and a second write waits for the first instead of racing it.
    /// Only bob's successful `added` outcome proves a write; confirm it
    /// and use its returned target for the `Snoozed until HH:MM` label
    /// instead of computing an exact 15-minute label independently.
    public func snoozeAdd(route: String, blockID: String, offset: String = "+15m")
        async throws -> SnoozeWakeAddResponse
    {
        await snoozeAddLane.acquire()
        do {
            let response = try await performSnoozeAdd(
                route: route, blockID: blockID, offset: offset)
            await snoozeAddLane.release()
            return response
        } catch {
            await snoozeAddLane.release()
            throw error
        }
    }

    private func performSnoozeAdd(route: String, blockID: String, offset: String)
        async throws -> SnoozeWakeAddResponse
    {
        let identity = identityToken
        let alreadyUnsupported = stateQueue.sync {
            unsupportedSnoozeAddIdentity == identity
        }
        guard !alreadyUnsupported else {
            throw BobClientError.unsupportedCommand("snooze add")
        }

        let arguments = ["snooze", "add", "\(route):\(blockID)", offset, "-f", "json"]
        let result = try await run(
            arguments: arguments,
            lane: "snooze-add",
            cancelsPreviousInLane: false,
            cancelsOnTaskCancellation: false,
            timeout: Self.defaultTimeout
        )
        let stderr = boundedProcessText(result.stderr)
        if result.exitStatus != 0 {
            if let refusal = Self.decodeSnoozeRefusal(stdout: result.stdout) {
                throw BobClientError.snoozeRefused(
                    kind: refusal.kind, message: refusal.message)
            }
            if Self.isUnsupportedSnoozeFailure(
                exitStatus: result.exitStatus, stderr: stderr)
            {
                stateQueue.sync {
                    unsupportedSnoozeAddIdentity = identity
                }
                throw BobClientError.unsupportedCommand("snooze add")
            }
            throw BobClientError.processFailed(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let response = try decoder.decode(
                SnoozeWakeAddResponse.self,
                from: Data(trimmedStdout.utf8)
            )
            guard response.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: 1,
                    actual: response.schemaVersion
                )
            }
            return response
        } catch let error as BobClientError {
            throw error
        } catch {
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    private struct SnoozeRefusal: Decodable {
        struct Detail: Decodable {
            let kind: String
            let message: String
        }

        let ok: Bool
        let error: Detail?
    }

    private static func decodeSnoozeRefusal(stdout: String) -> SnoozeRefusal.Detail? {
        guard
            let refusal = try? JSONDecoder().decode(
                SnoozeRefusal.self, from: Data(stdout.utf8)),
            refusal.ok == false,
            let detail = refusal.error,
            !detail.kind.isEmpty,
            !detail.message.isEmpty
        else {
            return nil
        }
        return detail
    }

    static func isUnsupportedSnoozeFailure(exitStatus: Int32, stderr: String) -> Bool {
        guard exitStatus == 2 else { return false }
        let normalized = stderr.lowercased()
        guard normalized.contains("unrecognized subcommand") else {
            return false
        }
        return normalized.contains("'snooze'")
            || normalized.contains("\"snooze\"")
            || normalized.contains("'list'")
            || normalized.contains("\"list\"")
            || normalized.contains("'add'")
            || normalized.contains("\"add\"")
    }

    /// Walk attention from `bob walks --format json` on its own lane, so
    /// it never cancels or delays the agenda lane. Byte-identical stdout
    /// is a no-op: when `previous` matches the fresh output bytes, nothing
    /// is decoded and `.unchanged` is returned. An older bob without the
    /// `walks` subcommand fails with clap's unrecognized-subcommand error,
    /// which maps to `BobClientError.unsupportedCommand`.
    public func walkAttention(previous: Data? = nil) async throws -> WalkAttentionFetch {
        let arguments = ["walks", "--format", "json"]
        let result = try await run(arguments: arguments, lane: "walks")
        let command = [executablePath] + arguments
        let stderr = boundedProcessText(result.stderr)

        if result.exitStatus != 0 {
            if Self.isUnsupportedWalksFailure(stderr: stderr) {
                throw BobClientError.unsupportedCommand("walks")
            }
            throw BobClientError.processFailed(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        let bytes = Data(result.stdout.utf8)
        if let previous, previous == bytes {
            return .unchanged
        }

        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let snapshot = try decoder.decode(
                WalkAttentionSnapshot.self,
                from: Data(trimmedStdout.utf8)
            )
            guard snapshot.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: command,
                    expected: 1,
                    actual: snapshot.schemaVersion
                )
            }
            return .changed(snapshot: snapshot, bytes: bytes)
        } catch let error as BobClientError {
            throw error
        } catch {
            throw BobClientError.malformedJSON(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    static func isUnsupportedWalksFailure(stderr: String) -> Bool {
        guard stderr.contains("unrecognized subcommand") else {
            return false
        }
        return stderr.contains("walks")
    }

    /// What vault sync set aside and whether sync has stopped, from
    /// `bob conflicts -f json` on its own lane. Bob's own `ok: false` answer
    /// throws `conflictsFailed`, and a bob without the command throws
    /// `unsupportedCommand`. There is no byte comparison as in the walks lane:
    /// the document carries sync times that move every minute, so callers
    /// compare decoded reports.
    public func conflicts() async throws -> ConflictReport {
        let arguments = ["conflicts", "-f", "json"]
        let result = try await run(
            arguments: arguments,
            lane: Self.conflictsLane,
            cancelsPreviousInLane: false
        )
        let command = [executablePath] + arguments
        let stderr = boundedProcessText(result.stderr)
        let stdout = Data(result.stdout.utf8)

        if let refused = try? decoder.decode(ConflictErrorEnvelope.self, from: stdout),
            !refused.ok
        {
            throw BobClientError.conflictsFailed(
                code: refused.error.code, message: refused.error.message)
        }
        guard result.exitStatus == 0 else {
            if result.exitStatus == 2, stderr.contains("unrecognized subcommand") {
                throw BobClientError.unsupportedCommand("conflicts")
            }
            throw BobClientError.processFailed(
                command: command, exitStatus: result.exitStatus, stderr: stderr)
        }
        guard !stdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: command, exitStatus: result.exitStatus, stderr: stderr)
        }
        let report: ConflictReport
        do {
            report = try decoder.decode(ConflictReport.self, from: stdout)
        } catch {
            throw BobClientError.malformedJSON(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
        guard report.schemaVersion == 1 else {
            throw BobClientError.schemaMismatch(
                command: command, expected: 1, actual: report.schemaVersion)
        }
        return report
    }

    /// Free agent room on every configured machine, from
    /// `bob agents capacity -f json` on its own lane. A machine that does not
    /// answer is a row, not an error. `refresh` ignores Bob's 20-second cache.
    /// Bob's own `ok: false` answer throws `capacityFailed`, and a bob without the
    /// command throws `unsupportedCommand`.
    public func machineCapacity(refresh: Bool = false) async throws -> MachineCapacityReport {
        let arguments = ["agents", "capacity"] + (refresh ? ["-r"] : []) + ["-f", "json"]
        let result = try await run(
            arguments: arguments,
            lane: Self.machineCapacityLane,
            cancelsPreviousInLane: false,
            timeout: Self.machineCapacityTimeout
        )
        let command = [executablePath] + arguments
        let stderr = boundedProcessText(result.stderr)
        let stdout = Data(result.stdout.utf8)

        if let refused = try? decoder.decode(ConflictErrorEnvelope.self, from: stdout),
            !refused.ok
        {
            throw BobClientError.capacityFailed(
                code: refused.error.code, message: refused.error.message)
        }
        guard result.exitStatus == 0 else {
            if result.exitStatus == 2, stderr.contains("unrecognized subcommand") {
                throw BobClientError.unsupportedCommand("agents capacity")
            }
            throw BobClientError.processFailed(
                command: command, exitStatus: result.exitStatus, stderr: stderr)
        }
        guard !stdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: command, exitStatus: result.exitStatus, stderr: stderr)
        }
        let report: MachineCapacityReport
        do {
            report = try decoder.decode(MachineCapacityReport.self, from: stdout)
        } catch {
            throw BobClientError.malformedJSON(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
        guard report.schemaVersion == 1 else {
            throw BobClientError.schemaMismatch(
                command: command, expected: 1, actual: report.schemaVersion)
        }
        return report
    }

    /// Installed bob CLI version from `bob --version` on its own
    /// `bob-version` lane. Nonzero exit and unparseable output return
    /// nil rather than a garbled string. Timeouts and launch failures
    /// still throw.
    public func bobVersion() async throws -> String? {
        let result = try await run(
            arguments: ["--version"],
            lane: Self.bobVersionLane,
            cancelsPreviousInLane: false,
            timeout: Self.bobVersionTimeout
        )
        guard result.exitStatus == 0 else {
            return nil
        }
        return BobVersion.parse(stdout: result.stdout)
    }

    /// Keep status from `bob gkeep status -f json` on its own
    /// `gkeep-status` lane, so it never cancels or delays the agenda,
    /// walks, or capture lanes. It is non-cancelling: a `-r` check that
    /// gets SIGTERMed mid-snapshot would spend a check and record
    /// nothing. Byte-identical stdout is a no-op: when `previous`
    /// matches the fresh output bytes, nothing is decoded and
    /// `.unchanged` is returned. An older bob without `gkeep status`
    /// fails with clap's unrecognized-subcommand error, which maps to
    /// `BobClientError.unsupportedCommand`. An error document
    /// (`ok: false`, exit 2) decodes as a typed bob error.
    public func keepStatus(refresh: Bool = false, previous: Data? = nil) async throws
        -> KeepStatusFetch
    {
        var arguments = ["gkeep", "status", "-f", "json"]
        if refresh {
            arguments.append("-r")
        }
        let result = try await run(
            arguments: arguments,
            lane: Self.keepStatusLane,
            cancelsPreviousInLane: false,
            timeout: Self.keepStatusTimeout
        )
        let command = [executablePath] + arguments
        let stderr = boundedProcessText(result.stderr)

        if result.exitStatus != 0 {
            if Self.isUnsupportedKeepStatusFailure(
                exitStatus: result.exitStatus, stderr: stderr)
            {
                throw BobClientError.unsupportedCommand("gkeep status")
            }
            // A real exit-2 `ok:false` document carries Bob's typed
            // error details on stdout with empty stderr; preserve its
            // kind/message/hint instead of a generic process failure.
            // Unknown-subcommand stays distinct for the upgrade hint;
            // malformed/non-JSON output falls back below.
            if let typed = Self.decodeKeepStatusError(
                stdout: result.stdout)
            {
                throw typed
            }
            throw BobClientError.processFailed(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        let bytes = Data(result.stdout.utf8)
        if let previous, previous == bytes {
            return .unchanged
        }

        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let snapshot = try decoder.decode(
                KeepStatusSnapshot.self,
                from: Data(trimmedStdout.utf8)
            )
            guard snapshot.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: command,
                    expected: 1,
                    actual: snapshot.schemaVersion
                )
            }
            guard snapshot.ok else {
                if let typed = Self.decodeKeepStatusError(
                    stdout: trimmedStdout)
                {
                    throw typed
                }
                throw BobClientError.processFailed(
                    command: command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            return .changed(snapshot: snapshot, bytes: bytes)
        } catch let error as BobClientError {
            throw error
        } catch {
            throw BobClientError.malformedJSON(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    static func isUnsupportedKeepStatusFailure(exitStatus: Int32, stderr: String) -> Bool {
        guard exitStatus == 2 else {
            return false
        }
        guard stderr.contains("unrecognized subcommand") else {
            return false
        }
        return stderr.contains("gkeep") || stderr.contains("status")
    }

    /// Typed Bob error from an `ok:false` Keep status document. Returns
    /// nil when stdout is not a valid error document, so callers fall
    /// back to a generic process failure for malformed/non-JSON output.
    static func decodeKeepStatusError(stdout: String) -> BobClientError? {
        let trimmed = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return nil
        }
        guard let envelope = try? JSONDecoder().decode(
            KeepStatusErrorEnvelope.self, from: data),
            !envelope.ok,
            let details = envelope.error
        else {
            return nil
        }
        return .keepFailed(
            kind: details.kind, message: details.message, hint: details.hint)
    }

    static func isUnsupportedSnoozeWakeFailure(
        exitStatus: Int32,
        stderr: String
    ) -> Bool {
        guard exitStatus == 2 else {
            return false
        }
        let normalized = stderr.lowercased()
        guard normalized.contains("unrecognized subcommand") else {
            return false
        }
        return normalized.contains("'snooze'")
            || normalized.contains("\"snooze\"")
            || normalized.contains("'wake'")
            || normalized.contains("\"wake\"")
    }

    /// Cancel phrase history from `bob logs list -l cancel -f json` on its
    /// own `log-history` lane. Fetch when a pull-in card opens, reusing the
    /// last good snapshot instantly (stale-while-revalidate); never fetch
    /// per keystroke. An older bob without the `logs` subcommand fails with
    /// clap's unrecognized-subcommand error, which maps to
    /// `BobClientError.unsupportedCommand` and is remembered per executable
    /// identity.
    public func logHistory(kinds: [String] = ["cancel"]) async throws -> LogRecallCatalog {
        if logHistoryKnownUnsupported {
            throw BobClientError.unsupportedCommand("logs list")
        }
        var arguments = ["logs", "list", "-f", "json"]
        for kind in kinds {
            arguments += ["-l", kind]
        }
        let result = try await run(arguments: arguments, lane: "log-history")
        let command = [executablePath] + arguments
        let stderr = boundedProcessText(result.stderr)
        if result.exitStatus != 0 {
            if Self.isUnsupportedLogsFailure(stderr: stderr) {
                stateQueue.sync {
                    unsupportedLogHistoryIdentity = identityToken
                }
                throw BobClientError.unsupportedCommand("logs list")
            }
            throw BobClientError.processFailed(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }
        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }
        do {
            let catalog = try decoder.decode(
                LogRecallCatalog.self,
                from: Data(trimmedStdout.utf8)
            )
            guard catalog.schemaVersion == 1 else {
                throw BobClientError.schemaMismatch(
                    command: command,
                    expected: 1,
                    actual: catalog.schemaVersion
                )
            }
            return catalog
        } catch let error as BobClientError {
            throw error
        } catch {
            throw BobClientError.malformedJSON(
                command: command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    /// Writes an offered Gap Note by its stable day and clock pin. Bob
    /// re-resolves that pin at write time; the client never computes a range.
    public func gapNoteSave(
        text: String,
        date: String,
        pin: String
    ) async throws -> GapNoteWriteResponse {
        try await decodeReport(
            arguments: ["gaps", "note", "-D", date, "-a", pin, "-f", "json", "--", text],
            expectedSchema: 1,
            lane: "gap-note-write",
            cancelsPreviousInLane: false
        )
    }

    static func isUnsupportedLogsFailure(stderr: String) -> Bool {
        guard stderr.contains("unrecognized subcommand") else {
            return false
        }
        return stderr.contains("logs")
    }

    /// Clap reports an unknown flag as `error: unexpected argument
    /// '<flag>' found` on stderr: that is an old bob, not a broken vault.
    static func isUnsupportedOptionFailure(stderr: String, option: String) -> Bool {
        stderr.contains("unexpected argument") && stderr.contains(option)
    }

    /// Capability probes use their own lane so they cannot cancel editor edits.
    public func captureRewrite(
        _ draft: String,
        cursor: Int,
        lane: String = "rewrite",
        timeout: TimeInterval = BobProcessClient.defaultTimeout
    ) async throws -> CaptureRewriteResponse {
        let response: CaptureRewriteResponse = try await decode(
            arguments: [
                "capture-rewrite",
                "--cursor",
                String(cursor),
                "--format",
                "json",
                "--",
                draft,
            ],
            expectedSchema: 1,
            lane: lane,
            timeout: timeout
        )
        return response
    }

    /// Asks Bob to expand the `%c*` that ends at `cursor`. Unlike every other
    /// rewrite this reads the clipboard and can save a clip, so send it once per
    /// typed star or menu pick. It shares the rewrite lane, so the editor's next
    /// rewrite stops it.
    public func captureExpandClip(
        _ draft: String, cursor: Int
    ) async throws -> CaptureRewriteResponse {
        do {
            return try await decode(
                arguments: [
                    "capture-rewrite", "--cursor", String(cursor), Self.expandClipOption,
                    "--format", "json", "--", draft,
                ],
                expectedSchema: 1,
                lane: "rewrite",
                timeout: CaptureClipExpansion.deadline
            )
        } catch BobClientError.processFailed(_, _, let stderr)
            where Self.isUnsupportedOptionFailure(stderr: stderr, option: Self.expandClipOption)
        {
            throw BobClientError.unsupportedOption(Self.expandClipOption)
        }
    }

    private static let expandClipOption = "--expand-clip"

    /// Pull-In shares one prose request for notes and tasks. Only a Bob
    /// that supports both task partitions gets scope controls. A rejected
    /// flag downgrades this executable only, never an ordinary empty reply.
    public func capturePullInLinks(
        _ text: String, cursor: Int, sourceNote: String?, includesClosedTasks: Bool
    ) async throws -> (response: CaptureCompletionResponse, supportsTaskScope: Bool) {
        let tasks = text.contains("((") && !taskLinksKnownUnsupported
        let scoped =
            tasks && !openFirstKnownUnsupported
            && stateQueue.sync {
                guard let unsupportedPullInClosedIdentity else { return true }
                return unsupportedPullInClosedIdentity != identityToken
            }

        func fetch(tasks: Bool, scoped: Bool) async throws -> CaptureCompletionResponse {
            try Task.checkCancellation()
            return try await captureComplete(
                text, cursor: cursor, includeClosedTasks: scoped && includesClosedTasks,
                openFirst: scoped && !includesClosedTasks, linksOnly: true, taskLinks: tasks,
                sourceNote: sourceNote, lane: Self.completionBackgroundLane)
        }

        do {
            let response = try await fetch(tasks: tasks, scoped: scoped)
            // captureComplete already retries --open-first unflagged.
            return (response, scoped && !openFirstKnownUnsupported)
        } catch BobClientError.unsupportedOption("--closed-tasks") {
            stateQueue.sync { unsupportedPullInClosedIdentity = identityToken }
            return (try await fetch(tasks: true, scoped: false), false)
        } catch BobClientError.unsupportedOption("--task-links") {
            return (try await fetch(tasks: false, scoped: false), false)
        }
    }

    /// `goto` sends `--goto tasks|notes`: `draft` is then a plain Go To query,
    /// not draft grammar, and Bob answers with that scope's pool.
    /// `true` `includeClosedTasks` requests Bob's closed-only task list.
    /// `true` `includeArchivedNotes` appends `--archived-notes` for the
    /// Notes archive catalog. Record parameters are default-off:
    /// `nextMissingField` sends `--next-missing-field` and `recordField`
    /// sends `--record-field KEY`. Callers gate named requests on
    /// `record.assist_version` so independently installed Mac clients can
    /// leave unsupported controls unavailable while ordinary draft editing
    /// keeps working. An older Bob rejects unknown flags; that maps to
    /// `unsupportedOption` and never to an unrelated task request.
    ///
    /// `draftCandidates` adds the draft's own tasks to an open relationship
    /// pool. Like `openFirst`, it is an enhancement: a Bob that rejects it is
    /// asked once more without it, then never again. A draft that cannot reach
    /// Bob byte for byte is never asked for them, because their edits would
    /// land at the wrong offsets.
    public func captureComplete(
        _ draft: String,
        cursor: Int,
        goto gotoScope: CaptureGotoScope? = nil,
        includeClosedTasks: Bool = false,
        openFirst: Bool = false,
        draftCandidates: Bool = false,
        includeArchivedNotes: Bool = false,
        nextMissingField: Bool = false,
        recordField: String? = nil,
        linksOnly: Bool = false,
        taskLinks: Bool = false,
        sourceNote: String? = nil,
        lane: String = BobProcessClient.completionLane
    ) async throws -> CaptureCompletionResponse {
        if linksOnlyKnownUnsupported, linksOnly {
            throw BobClientError.unsupportedOption("--links-only")
        }
        if gotoScope != nil, gotoKnownUnsupported {
            throw BobClientError.unsupportedOption("--goto")
        }
        // `--task-links` only exists beside `--links-only`.
        let taskLinks = taskLinks && linksOnly
        if taskLinks, taskLinksKnownUnsupported {
            throw BobClientError.unsupportedOption("--task-links")
        }
        let requestOpenFirst = openFirst && !includeClosedTasks && !openFirstKnownUnsupported
        let requestDraftCandidates =
            draftCandidates && !includeClosedTasks && !linksOnly
            && !draftCandidatesKnownUnsupported && Self.argumentKeepsItsBytes(draft)
        var arguments = ["capture-complete", "--all-tasks"]
        if let gotoScope {
            arguments += ["--goto", gotoScope.rawValue]
        }
        if linksOnly {
            arguments.append("--links-only")
        }
        if taskLinks {
            arguments.append("--task-links")
        }
        if linksOnly, let sourceNote, !sourceNote.isEmpty {
            arguments += ["--source-note", sourceNote]
        }
        if includeArchivedNotes {
            arguments.append("--archived-notes")
        }
        if includeClosedTasks {
            arguments.append("--closed-tasks")
        }
        if requestOpenFirst {
            arguments.append("--open-first")
        }
        if requestDraftCandidates {
            arguments.append("--draft-candidates")
        }
        if let recordField, !recordField.isEmpty {
            arguments += ["--record-field", recordField]
        } else if nextMissingField {
            arguments.append("--next-missing-field")
        }
        arguments += ["--cursor", String(cursor), "--format", "json", "--", draft]
        do {
            return try await decode(
                arguments: arguments,
                expectedSchema: 1,
                lane: lane
            )
        } catch let error as BobClientError {
            if case .processFailed(_, _, let stderr) = error {
                if gotoScope != nil,
                    Self.isUnsupportedOptionFailure(stderr: stderr, option: "--goto")
                {
                    stateQueue.sync {
                        unsupportedGotoIdentity = identityToken
                    }
                    throw BobClientError.unsupportedOption("--goto")
                }
                if linksOnly,
                    Self.isUnsupportedOptionFailure(
                        stderr: stderr,
                        option: "--links-only"
                    )
                {
                    stateQueue.sync {
                        unsupportedLinksOnlyIdentity = identityToken
                    }
                    throw BobClientError.unsupportedOption("--links-only")
                }
                if taskLinks,
                    Self.isUnsupportedOptionFailure(
                        stderr: stderr,
                        option: "--task-links"
                    )
                {
                    stateQueue.sync {
                        unsupportedTaskLinksIdentity = identityToken
                    }
                    throw BobClientError.unsupportedOption("--task-links")
                }
                if includeArchivedNotes,
                    Self.isUnsupportedOptionFailure(
                        stderr: stderr,
                        option: "--archived-notes"
                    )
                {
                    throw BobClientError.unsupportedOption("--archived-notes")
                }
                if includeClosedTasks,
                    Self.isUnsupportedOptionFailure(
                        stderr: stderr,
                        option: "--closed-tasks"
                    )
                {
                    throw BobClientError.unsupportedOption("--closed-tasks")
                }
                if requestOpenFirst,
                    Self.isUnsupportedOptionFailure(
                        stderr: stderr,
                        option: "--open-first"
                    )
                {
                    stateQueue.sync {
                        unsupportedOpenFirstIdentity = identityToken
                    }
                    // Each retry drops the rejected flag, so a Bob that knows
                    // neither enhancement is asked at most three times.
                    return try await captureComplete(
                        draft,
                        cursor: cursor,
                        goto: gotoScope,
                        draftCandidates: draftCandidates,
                        includeArchivedNotes: includeArchivedNotes,
                        nextMissingField: nextMissingField,
                        recordField: recordField,
                        linksOnly: linksOnly,
                        taskLinks: taskLinks,
                        sourceNote: sourceNote,
                        lane: lane
                    )
                }
                if requestDraftCandidates,
                    Self.isUnsupportedOptionFailure(
                        stderr: stderr,
                        option: "--draft-candidates"
                    )
                {
                    stateQueue.sync {
                        unsupportedDraftCandidatesIdentity = identityToken
                    }
                    return try await captureComplete(
                        draft,
                        cursor: cursor,
                        goto: gotoScope,
                        openFirst: openFirst,
                        includeArchivedNotes: includeArchivedNotes,
                        nextMissingField: nextMissingField,
                        recordField: recordField,
                        linksOnly: linksOnly,
                        taskLinks: taskLinks,
                        sourceNote: sourceNote,
                        lane: lane
                    )
                }
                if nextMissingField,
                    Self.isUnsupportedOptionFailure(
                        stderr: stderr,
                        option: "--next-missing-field"
                    )
                {
                    throw BobClientError.unsupportedOption("--next-missing-field")
                }
                if recordField != nil,
                    Self.isUnsupportedOptionFailure(
                        stderr: stderr,
                        option: "--record-field"
                    )
                {
                    throw BobClientError.unsupportedOption("--record-field")
                }
            }
            throw error
        }
    }

    /// Read recent theme suggestions from Bob's catalog for the Name it prompt.
    /// Passing a query asks Bob to apply the same exact/prefix/substring ranking
    /// used by its other theme menus.
    public func pomodoroThemes(
        query: String,
        limit: Int
    ) async throws -> CapturePomodoroThemesResponse {
        var arguments = ["themes", "list", "--format", "json", "--limit", String(max(0, limit))]
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            arguments += ["--query", trimmedQuery]
        }
        return try await decode(
            arguments: arguments,
            expectedSchema: 1,
            lane: "theme-list"
        )
    }

    /// Read the relation-label vocabulary for the card's Hidden section.
    /// `hiddenOnly` passes `--hidden` so the card prefetches just the hidden
    /// rows after it learns `hidden_count > 0`. Runs on a cancellable lane
    /// the card reuses for catalog-adjacent reads.
    public func relationLabels(hiddenOnly: Bool) async throws -> CaptureRelationLabelsResponse {
        var arguments = ["relations", "list", "--format", "json"]
        if hiddenOnly {
            arguments += ["--hidden"]
        }
        return try await decode(
            arguments: arguments,
            expectedSchema: 1,
            lane: "relation-labels"
        )
    }

    /// Ask Bob to append a hide/unhide event to the relation-label journal.
    /// Mac Capture never writes the vault directly. Runs on a serial,
    /// non-cancelling lane so a hide survives card dismissal and a second
    /// press undoes the first instead of racing it. An older bob without the
    /// `relations` group fails here; callers render the update hint.
    public func setRelationLabelHidden(_ name: String, hidden: Bool) async throws {
        let arguments = [
            "relations",
            hidden ? "hide" : "unhide",
            name,
            "--via",
            "bob-mac-capture",
            "--format",
            "json",
        ]
        let result = try await run(
            arguments: arguments,
            lane: "relation-label-pref",
            cancelsPreviousInLane: false
        )
        guard result.exitStatus == 0 else {
            throw BobClientError.processFailed(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: boundedProcessText(result.stderr)
            )
        }
    }

    /// Save what a relation label means through `bob relations describe`. It
    /// shares the serial, non-cancelling lane with hides and renames, so a
    /// save survives closing the panel. Flags come first and `--` ends them:
    /// a sentence may start with a dash. An older bob throws
    /// `unsupportedCommand`; callers render the update hint.
    public func describeRelationLabel(
        _ label: String,
        sentence: String
    ) async throws -> RelationDescribeResult {
        let result = try await run(
            arguments: [
                "relations", "describe", "--via", "bob-mac-capture",
                "--format", "json", "--", label, sentence,
            ],
            lane: "relation-label-pref",
            cancelsPreviousInLane: false
        )
        if let envelope = try? decoder.decode(
            RelationRenameEnvelope.self, from: Data(result.stdout.utf8))
        {
            if envelope.ok || envelope.code == "unchanged" {
                return .described
            }
            return .refused(
                code: envelope.code ?? "refused",
                message: envelope.message ?? boundedProcessText(result.stderr)
            )
        }
        let stderr = boundedProcessText(result.stderr)
        if result.exitStatus == 2, stderr.lowercased().contains("unrecognized subcommand") {
            throw BobClientError.unsupportedCommand("relations describe")
        }
        throw BobClientError.processFailed(
            command: result.command,
            exitStatus: result.exitStatus,
            stderr: stderr
        )
    }

    /// Preview (`dryRun`, `-d`) or apply a relation-label rename through
    /// `bob relations rename -f json --via bob-mac-capture`. Bob reports
    /// refusals (`unknown_label`, `label_exists`, `invalid_label`, …) as
    /// `ok: false` with a `code` and a `message` on a non-zero exit, so this
    /// decodes stdout itself instead of using `decode`, which rejects
    /// non-zero exits. An older bob without the `relations` group throws
    /// `unsupportedCommand`; callers render the update hint.
    public func renameRelationLabel(
        oldName: String,
        newName: String,
        dryRun: Bool,
        merge: Bool = false,
        lane: String = "relation-rename-preview",
        cancelsPreviousInLane: Bool = true,
        timeout: TimeInterval = BobProcessClient.defaultTimeout
    ) async throws -> RelationRenameResult {
        var arguments = [
            "relations",
            "rename",
            oldName,
            newName,
            "--format",
            "json",
            "--via",
            "bob-mac-capture",
        ]
        if dryRun {
            arguments.append("--dry-run")
        }
        if merge {
            arguments.append("--merge")
        }
        let result = try await run(
            arguments: arguments,
            lane: lane,
            cancelsPreviousInLane: cancelsPreviousInLane,
            timeout: timeout
        )
        let stderr = boundedProcessText(result.stderr)
        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedStdout.isEmpty,
              let envelope = try? decoder.decode(RelationRenameEnvelope.self, from: Data(trimmedStdout.utf8))
        {
            if envelope.ok {
                do {
                    let preview = try decoder.decode(
                        CaptureRelationRenameResponse.self, from: Data(trimmedStdout.utf8))
                    guard preview.schemaVersion == 1 else {
                        throw BobClientError.schemaMismatch(
                            command: result.command, expected: 1, actual: preview.schemaVersion)
                    }
                    return .renamed(preview)
                } catch let error as BobClientError {
                    throw error
                } catch {
                    throw BobClientError.malformedJSON(
                        command: result.command,
                        exitStatus: result.exitStatus,
                        stderr: stderr,
                        reason: error.localizedDescription
                    )
                }
            }
            return .refused(code: envelope.code ?? "refused", message: envelope.message ?? stderr)
        }
        if Self.isUnsupportedRelationsFailure(exitStatus: result.exitStatus, stderr: stderr) {
            throw BobClientError.unsupportedCommand("relations rename")
        }
        guard !trimmedStdout.isEmpty else {
            throw BobClientError.processFailed(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }
        throw BobClientError.malformedJSON(
            command: result.command,
            exitStatus: result.exitStatus,
            stderr: stderr,
            reason: "unexpected relations rename output"
        )
    }

    /// Ask Bob to append a hide/unhide event to the theme journal. Mac Capture
    /// never writes the vault directly.
    public func setPomodoroThemeHidden(_ name: String, hidden: Bool) async throws {
        let arguments = [
            "themes",
            hidden ? "hide" : "unhide",
            name,
            "--via",
            "bob-mac-capture",
            "--format",
            "json",
        ]
        let result = try await run(arguments: arguments, lane: "theme-write")
        guard result.exitStatus == 0 else {
            throw BobClientError.processFailed(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: boundedProcessText(result.stderr)
            )
        }
    }

    public func assignCaptureTaskID(
        route: String,
        taskRef: String,
        blockID: String,
        dryRun: Bool = false
    ) async throws -> CaptureTaskIDResponse {
        var arguments = [
            "capture-task-id",
            "--route",
            route,
            "--task-ref",
            taskRef,
            "--block-id",
            blockID,
            "--format",
            "json",
        ]
        if dryRun {
            arguments.append("--dry-run")
        }

        return try await decodeCaptureTaskIDResult(arguments: arguments, lane: "task-id")
    }

    /// Explicit Add block ID for a `task_dependency` candidate: the exact
    /// vault-relative `notePath` round-trips nested, case-sensitive, and
    /// quoted paths without touching the lowercasing route parser, so the
    /// app never rebuilds a locator with string interpolation. `allowClosed`
    /// additionally permits Done/Cancelled history rows without reopening
    /// them. The success carries Bob's `dependency_replacement` to splice.
    public func assignDependencyTaskID(
        notePath: String,
        taskRef: String,
        blockID: String,
        dryRun: Bool = false,
        allowClosed: Bool = false
    ) async throws -> CaptureTaskIDResponse {
        var arguments = [
            "capture-task-id",
            "--note-path",
            notePath,
            "--task-ref",
            taskRef,
            "--block-id",
            blockID,
            "--format",
            "json",
        ]
        if dryRun {
            arguments.append("--dry-run")
        }
        if allowClosed {
            arguments.append("--allow-closed")
        }

        return try await decodeCaptureTaskIDResult(arguments: arguments, lane: "task-id")
    }

    public func assignPomodoroName(
        ref: String,
        name: String,
        dryRun: Bool = false
    ) async throws -> CapturePomodoroNameResponse {
        var arguments = [
            "capture-pomodoro-name",
            "--pomodoro-ref",
            ref,
            "--name",
            name,
            "--format",
            "json",
        ]
        if dryRun {
            arguments.append("--dry-run")
        }

        return try await decodeCapturePomodoroNameResult(arguments: arguments, lane: "pomodoro-name")
    }

    public func captureTargets() async throws -> CaptureTargetsResponse {
        let response: CaptureTargetsResponse = try await decode(
            arguments: ["capture-targets", "--format", "json"],
            expectedSchema: 1,
            lane: "targets"
        )
        return response
    }

    /// Read the bob-owned template shelf. A successful read proves that this
    /// executable understands `--template-origin`; the identity token is
    /// checked again before remembering that capability in case bob changed
    /// while the child process was running.
    public func savedTemplates() async throws -> CaptureSavedTemplatesResponse {
        let requestedIdentity = identityToken
        let response: CaptureSavedTemplatesResponse = try await decodeTemplateCommand(
            arguments: ["capture-templates", "--format", "json"],
            expectedSchema: 1,
            lane: "template-list"
        )
        let currentIdentity = identityToken
        if requestedIdentity == currentIdentity {
            stateQueue.sync {
                savedTemplatesIdentity = currentIdentity
            }
        }
        return response
    }

    public func saveTemplate(
        _ draft: String,
        origin: String? = nil
    ) async throws -> CaptureTemplateSaveResponse {
        var arguments = ["capture-templates", "save", "--format", "json"]
        if let origin, !origin.isEmpty {
            arguments += ["--template-origin", origin]
        }
        arguments += ["--", draft]
        return try await decodeTemplateCommand(
            arguments: arguments,
            lane: "template-save"
        )
    }

    public func deleteSavedTemplates(ids: [String]) async throws -> CaptureTemplateDeleteResponse {
        var arguments = ["capture-templates", "delete"] + ids
        arguments += ["--format", "json"]
        return try await decodeTemplateCommand(
            arguments: arguments,
            lane: "template-delete"
        )
    }

    public func clearSavedTemplates() async throws -> CaptureTemplateClearResponse {
        try await decodeTemplateCommand(
            arguments: ["capture-templates", "clear", "--format", "json"],
            lane: "template-clear"
        )
    }

    /// The named templates in Bob's config, with what each would add today.
    /// An older bob throws `unsupportedCommand`.
    public func taskTemplates() async throws -> CaptureTaskTemplatesResponse {
        try await decodeTemplateCommand(
            arguments: ["templates", "list", "--format", "json"],
            expectedSchema: 1,
            lane: "task-template-list"
        )
    }

    /// One named template as Bob would add it now. A refusal is a response
    /// whose `shown` is nil.
    public func showTaskTemplate(id: String) async throws -> CaptureTaskTemplateShowResponse {
        try await decodeTemplateCommand(
            arguments: ["templates", "show", "--format", "json", "--", id],
            expectedSchema: 1,
            lane: "task-template-show"
        )
    }

    /// Debounced continuous preview. `readClipboard` must be true only when
    /// the same draft's accepted `capture-parse` has `readsLiveClipboard`: the
    /// panel threads that evidence in, and the precondition below refuses a
    /// read without it. Every other draft keeps `--no-clip`, so the preview
    /// never touches the pasteboard it was not asked to read. Bob still files
    /// a draft's saved clips (`%c:<name>`) under `--no-clip`. `--dry-run` and
    /// JSON stay unconditional.
    ///
    /// `lane` lets a card dry-run a draft that is not on screen without
    /// cancelling the panel's own preview.
    public func captureLivePreview(
        _ draft: String,
        priorityRollSeed: String,
        readClipboard: Bool = false,
        requirementCapabilityProof: CaptureRequirementCapabilityProof? = nil,
        lane: String = "preview"
    ) async throws -> CaptureCommandResponse {
        let requestedIdentity = identityToken
        let requirementCapability = requirementCapabilityProofIsCurrent(
            requirementCapabilityProof,
            identity: requestedIdentity
        )
        var arguments = [
            "capture",
            "--dry-run",
        ]
        if requirementCapability {
            arguments.append("--req-choice")
        }
        if !readClipboard {
            arguments.append("--no-clip")
        }
        arguments += ["--format", "json"]
        Self.preconditionLivePreviewArguments(arguments, clipAuthorized: readClipboard)

        let response = try await decodeCaptureResult(
            arguments: arguments,
            draft: draft,
            environmentOverrides: ["BOB_PRIORITY_ROLL_SEED": priorityRollSeed],
            lane: lane
        )
        return response
    }

    public func capture(
        _ draft: String,
        dryRun: Bool = false,
        readClipboard: Bool = true,
        priorityRollSeed: String? = nil,
        moveInSelection: String? = nil,
        moveInCapabilityAdvertised: Bool = false,
        pullInSelection: CapturePullInSelection? = nil,
        offerVerdicts: CapturePullInOfferVerdicts? = nil,
        requirementSubmission: CaptureRequirementSubmission? = nil,
        requirementCapabilityProof: CaptureRequirementCapabilityProof? = nil,
        jumpOffer: String? = nil,
        requirePullInChoice: Bool = false,
        refuseOverride: Bool = false,
        pullInCapabilityAdvertised: Bool = false,
        offerCloseCapabilityAdvertised: Bool = false,
        jumpCapabilityAdvertised: Bool = false,
        inboxRouteAnswers: [CaptureInboxRouteSubmission]? = nil,
        requireInboxRouteChoice: Bool = false,
        inboxRouteCapabilityAdvertised: Bool = false,
        templateOrigin: String? = nil,
        expectPastWindows: String? = nil,
        tookAnswer: String? = nil,
        tookCapabilityProof: CaptureTookCapabilityProof? = nil,
        expectClipSHA256: String? = nil,
        mailCloseDigest: String? = nil,
        agentTodoDigest: String? = nil,
        copyTaskText: Bool = false
    ) async throws -> CaptureCommandResponse {
        let requestIdentity = identityToken
        if copyTaskText,
            !stateQueue.sync(execute: {
                copyTextCapabilityIdentities.contains(requestIdentity)
            })
        {
            throw BobClientError.unsupportedOption(
                "--copy-text (Update bob to copy task text with ⌃⇧↩)")
        }
        let reqSubmission = requirementSubmission ?? CaptureRequirementSubmission()
        let hasRequirementChoices = !reqSubmission.isEmpty
        let hasRequirementMetOrDrop = reqSubmission.verdicts.contains { verdict in
            switch verdict {
            case .met, .drop: return true
            case .carry, .carryAndPull: return false
            }
        }
        let hasRequirementCarryPull = reqSubmission.verdicts.contains {
            if case .carryAndPull = $0 { return true }
            return false
        }
        let hasRequirementCapability = requirementCapabilityProofIsCurrent(
            requirementCapabilityProof,
            identity: requestIdentity
        )

        if hasRequirementChoices && !hasRequirementCapability {
            throw BobClientError.unsupportedOption("--req-choice")
        }
        if hasRequirementMetOrDrop && !offerCloseCapabilityAdvertised {
            throw BobClientError.unsupportedOption("--complete-offer / --cancel-offer")
        }
        if hasRequirementCarryPull && !pullInCapabilityAdvertised {
            throw BobClientError.unsupportedOption("--pull-in")
        }
        if moveInSelection != nil, !moveInCapabilityAdvertised {
            throw BobClientError.unsupportedOption("--move-in")
        }
        if pullInSelection != nil, !pullInCapabilityAdvertised {
            throw BobClientError.unsupportedOption("--pull-in")
        }
        if let offerVerdicts, !offerVerdicts.isEmpty, !offerCloseCapabilityAdvertised {
            let option = offerVerdicts.completeKeys.isEmpty ? "--cancel-offer" : "--complete-offer"
            throw BobClientError.unsupportedOption(option)
        }
        if let jumpOffer, !jumpOffer.isEmpty, !jumpCapabilityAdvertised {
            throw BobClientError.unsupportedOption("--jump-offer")
        }
        let rememberedInboxCapability: Bool = stateQueue.sync {
            inboxRouteCapabilityIdentities.contains(identityToken)
        }
        let inboxCapabilityKnown = inboxRouteCapabilityAdvertised || rememberedInboxCapability
        if inboxRouteAnswers != nil, !inboxCapabilityKnown {
            throw BobClientError.unsupportedOption("--inbox-route")
        }
        let hasTookCapability = tookCapabilityProofIsCurrent(
            tookCapabilityProof,
            identity: requestIdentity
        )
        if let tookAnswer {
            guard !tookAnswer.isEmpty else {
                throw BobClientError.unsupportedOption(
                    "-T/--took requires an opaque answer")
            }
            guard hasTookCapability else {
                throw BobClientError.unsupportedOption("-T/--took")
            }
        }
        var arguments = ["capture", "--format", "json"]
        if dryRun {
            arguments.append("--dry-run")
        }
        if !readClipboard {
            arguments.append("--no-clip")
        }
        if let tookAnswer {
            arguments += ["-T", tookAnswer]
        }
        if let expectPastWindows, !expectPastWindows.isEmpty {
            arguments += ["--expect-past-windows", expectPastWindows]
        }
        // Bob's hidden stale-clipboard guard: the digest of the preview the
        // user saw. Only a Bob that reported `clip_sha256` knows the flag, and
        // only a well-formed digest is echoed back.
        if let digest = CaptureClipSite.validDigest(expectClipSHA256) {
            arguments += ["--expect-clip-sha256", digest]
        }
        if let moveInSelection {
            guard !moveInSelection.isEmpty else {
                throw BobClientError.unsupportedOption(
                    "--move-in requires opaque task keys or none")
            }
            arguments += ["--move-in", moveInSelection]
        }
        var pullInKeys: [String] = []
        var explicitNoPullIn = false
        if let pullInSelection {
            switch pullInSelection {
            case .keys(let keys):
                guard !keys.isEmpty, keys.allSatisfy({ !$0.isEmpty }) else {
                    throw BobClientError.unsupportedOption("--pull-in requires opaque offer keys")
                }
                pullInKeys.append(contentsOf: keys)
            case .none:
                explicitNoPullIn = true
            }
        }
        let ordinaryPullInKeys = pullInKeys
        let requirementCarryPullKeys = reqSubmission.verdicts.compactMap { verdict -> String? in
            guard case .carryAndPull(let key) = verdict else { return nil }
            return key
        }
        if explicitNoPullIn && !requirementCarryPullKeys.isEmpty {
            throw BobClientError.unsupportedOption(
                "--pull-in none conflicts with carry-and-pull requirement verdicts")
        }
        pullInKeys.append(contentsOf: requirementCarryPullKeys)
        let requirementMetKeys = reqSubmission.verdicts.compactMap { verdict -> String? in
            guard case .met(let key) = verdict else { return nil }
            return key
        }
        let requirementDrops = reqSubmission.verdicts.compactMap {
            verdict -> CapturePullInCancelOffer? in
            guard case .drop(let key, let reason) = verdict else { return nil }
            return CapturePullInCancelOffer(key: key, reason: reason)
        }
        let ordinaryCompleteKeys = offerVerdicts?.completeKeys ?? []
        let ordinaryCancelOffers = offerVerdicts?.cancelOffers ?? []
        let ordinaryVerdictKeys = ordinaryCompleteKeys + ordinaryCancelOffers.map(\.key)
        guard Set(ordinaryVerdictKeys).count == ordinaryVerdictKeys.count else {
            throw BobClientError.unsupportedOption(
                "offer verdicts require unique opaque offer keys")
        }
        let allVerdictKeys =
            ordinaryCompleteKeys
            + ordinaryCancelOffers.map(\.key)
            + reqSubmission.verdicts.map(\.key)
        guard allVerdictKeys.allSatisfy({ !$0.isEmpty }),
            Set(allVerdictKeys).count == allVerdictKeys.count,
            Set(pullInKeys).count == pullInKeys.count,
            Set(ordinaryPullInKeys).isDisjoint(with: reqSubmission.verdicts.map(\.key))
        else {
            throw BobClientError.unsupportedOption(
                "offer and requirement verdicts require unique opaque keys")
        }
        if !pullInKeys.isEmpty {
            guard pullInKeys.allSatisfy({ !$0.isEmpty }) else {
                throw BobClientError.unsupportedOption("--pull-in requires opaque offer keys")
            }
            arguments += ["--pull-in", pullInKeys.joined(separator: ",")]
        } else if explicitNoPullIn {
            arguments += ["--pull-in", "none"]
        }
        if !ordinaryCompleteKeys.isEmpty {
            arguments += ["--complete-offer", ordinaryCompleteKeys.joined(separator: ",")]
        }
        for key in requirementMetKeys {
            arguments += ["--complete-offer", key]
        }
        for offer in ordinaryCancelOffers + requirementDrops {
            let value = offer.reason.isEmpty ? offer.key : "\(offer.key)=\(offer.reason)"
            arguments += ["--cancel-offer", value]
        }
        let requirementCarryKeys = reqSubmission.verdicts.compactMap { verdict -> String? in
            guard case .carry(let key) = verdict else { return nil }
            return key
        }
        for key in requirementCarryKeys {
            arguments += ["--carry", key]
        }
        if let jumpOffer, !jumpOffer.isEmpty {
            arguments += ["--jump-offer", jumpOffer]
        }
        if let inboxRouteAnswers {
            guard inboxRouteAnswers.allSatisfy({ !$0.key.isEmpty }) else {
                throw BobClientError.unsupportedOption("--inbox-route requires opaque candidate keys")
            }
            for answer in inboxRouteAnswers {
                if let destination = answer.destination {
                    arguments += ["--inbox-route", "\(answer.key)=\(destination)"]
                } else {
                    arguments += ["--inbox-route", "\(answer.key)="]
                }
            }
        }
        // Positive capability gate (bob-cli-8a): `--require-pull-in-choice`
        // goes out only after this executable proved support through a preview
        // whose `pull_in.supported` was true (`pullInCapabilityAdvertised`).
        // Older bobs file unknown flags as task text instead of rejecting them,
        // so an ungated flag would file the flag plus the draft as a junk task.
        let requireGuard = requirePullInChoice && pullInCapabilityAdvertised
        if requireGuard {
            arguments.append("--require-pull-in-choice")
        }
        // Known support adds `--req-choice` to previews, guarded submits, and
        // final verdict submissions, including all-default Met commits that
        // send no structural requirement flags. The legacy
        // `--require-pull-in-choice` handshake alone omits requirement groups.
        if hasRequirementCapability {
            arguments.append("--req-choice")
        }
        // Same positive gate for inbox routing: `--require-inbox-route-choice`
        // goes out only after this executable proved support through a preview
        // whose `inbox_route.supported` was true, or through the remembered
        // per-identity capability. Unlike `--require-pull-in-choice`, an old bob
        // that still receives it retries without the flag (see
        // `unsupportedGuardFlag`).
        let requireInboxGuard =
            requireInboxRouteChoice && inboxCapabilityKnown
            && !guardFlagKnownUnsupported("--require-inbox-route-choice")
        if requireInboxGuard {
            arguments.append("--require-inbox-route-choice")
        }
        let sendRefuseOverride = refuseOverride && !refuseOverrideKnownUnsupported
        if sendRefuseOverride {
            arguments.append("--refuse-override")
        }
        if let mailCloseDigest, !mailCloseDigest.isEmpty {
            arguments += ["--mail-close", mailCloseDigest]
        }
        if let agentTodoDigest, !agentTodoDigest.isEmpty {
            arguments += ["--agent-todos", agentTodoDigest]
        }
        let currentIdentity = requestIdentity
        let maySendTemplateOrigin = stateQueue.sync {
            savedTemplatesIdentity == currentIdentity
        }
        if maySendTemplateOrigin, let templateOrigin, !templateOrigin.isEmpty {
            arguments += ["--template-origin", templateOrigin]
        }
        if copyTaskText {
            arguments.append("--copy-text")
        }
        let environmentOverrides = priorityRollSeed.map { ["BOB_PRIORITY_ROLL_SEED": $0] } ?? [:]
        let lane = dryRun ? "preview-explicit" : "submit"
        return try await decodeCaptureResult(
            arguments: arguments,
            draft: draft,
            environmentOverrides: environmentOverrides,
            lane: lane,
            allowsGuardFallback: tookAnswer == nil && (sendRefuseOverride || requireInboxGuard),
            requiredTookIdentity: tookAnswer == nil ? nil : requestIdentity
        )
    }

    private func guardFlagKnownUnsupported(_ flag: String) -> Bool {
        stateQueue.sync {
            if unsupportedGuardFlags.isEmpty {
                return false
            }
            let identity = identityToken
            if unsupportedGuardIdentity != identity {
                unsupportedGuardIdentity = identity
                unsupportedGuardFlags = []
                return false
            }
            return unsupportedGuardFlags.contains(flag)
        }
    }

    private func requirementCapabilityProofIsCurrent(
        _ proof: CaptureRequirementCapabilityProof?,
        identity: String
    ) -> Bool {
        if let proof {
            return proof.applies(to: identity)
        }
        return stateQueue.sync {
            requirementChoiceCapabilityIdentities.contains(identity)
        }
    }

    private func tookCapabilityProofIsCurrent(
        _ proof: CaptureTookCapabilityProof?,
        identity: String
    ) -> Bool {
        if let proof {
            return proof.applies(to: identity)
        }
        return stateQueue.sync {
            tookCapabilityIdentities.contains(identity)
        }
    }

    private func rememberGuardFlagUnsupported(_ flag: String) {
        let identity = identityToken
        stateQueue.sync {
            if unsupportedGuardIdentity != identity {
                unsupportedGuardIdentity = identity
                unsupportedGuardFlags = []
            }
            unsupportedGuardFlags.insert(flag)
        }
    }

    private static func unsupportedGuardFlag(
        exitStatus: Int32,
        stderr: String,
        arguments: [String] = []
    ) -> String? {
        guard exitStatus == 2 else { return nil }
        let normalized = stderr.lowercased()
        for flag in [
            "--refuse-override", "--require-inbox-route-choice", "-a", "--attended",
            "-p", "--pdf",
        ] {
            let mentioned =
                normalized.contains("unexpected argument '\(flag)'")
                || normalized.contains("unexpected argument \"\(flag)\"")
            guard mentioned else {
                continue
            }
            if arguments.isEmpty {
                return flag
            }
            if arguments.contains(flag) {
                return flag
            }
            if flag == "--attended", arguments.contains("-a") {
                return "-a"
            }
            if flag == "-a", arguments.contains("--attended") {
                return "--attended"
            }
            if flag == "--pdf", arguments.contains("-p") {
                return "-p"
            }
            if flag == "-p", arguments.contains("--pdf") {
                return "--pdf"
            }
        }
        return nil
    }

    public func run(
        arguments: [String],
        environmentOverrides: [String: String] = [:],
        lane: String = "default",
        cancelsPreviousInLane: Bool = true,
        cancelsOnTaskCancellation: Bool = true,
        timeout: TimeInterval = BobProcessClient.defaultTimeout
    ) async throws -> BobProcessResult {
        try await runProcess(
            arguments: arguments,
            environmentOverrides: environmentOverrides,
            lane: lane,
            cancelsPreviousInLane: cancelsPreviousInLane,
            cancelsOnTaskCancellation: cancelsOnTaskCancellation,
            timeout: timeout,
            requiredExecutableIdentity: nil
        )
    }

    private func runProcess(
        arguments: [String],
        draft: String? = nil,
        environmentOverrides: [String: String] = [:],
        lane: String = "default",
        cancelsPreviousInLane: Bool = true,
        cancelsOnTaskCancellation: Bool = true,
        timeout: TimeInterval = BobProcessClient.defaultTimeout,
        requiredExecutableIdentity: String? = nil
    ) async throws -> BobProcessResult {
        let requestID = UUID()
        if cancelsPreviousInLane {
            try await waitForLaneTurn(lane: lane, requestID: requestID)
        }
        defer {
            if cancelsPreviousInLane {
                finishLaneTurn(lane: lane, requestID: requestID)
            }
        }
        if cancelsPreviousInLane {
            laneTurnGrantedHookForTests?()
            try Task.checkCancellation()
        }
        // Took launches (both `-T 0` writes and `-T <raw>` dry-run validations)
        // must hit the exact executable whose preview advertised `past_record`.
        if let requiredExecutableIdentity, identityToken != requiredExecutableIdentity {
            throw BobClientError.unsupportedOption("-T/--took")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        // Split always sees stdin. Keep the usual short, byte-stable argv path for
        // parse and capture, including previews. A guard retry repeats this choice.
        var arguments = arguments
        var input: (pipe: Pipe, bytes: Data)?
        if let draft {
            if arguments.first != "capture-split", draft.utf8.count < 65_536,
                !draft.utf8.contains(0), Self.argumentKeepsItsBytes(draft)
            {
                arguments += ["--", draft]
            } else {
                let pipe = Pipe()
                process.standardInput = pipe
                input = (pipe, Data(draft.utf8))
            }
        }
        process.arguments = arguments
        process.environment = environment.merging(environmentOverrides) { _, override in override }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let command = [executablePath] + arguments
        let generation = nextGeneration(
            replacingWith: process,
            lane: lane,
            cancelsPreviousInLane: cancelsPreviousInLane
        )

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // Both the timeout and the real termination handler race to resume the
                // continuation; this guard makes whichever fires first authoritative and
                // makes the other a no-op instead of a fatal double-resume.
                let resumeGuard = ResumeGuard()

                // A pipe holds at most 64 KiB: a child writing more blocks in
                // `write(2)` until someone drains it. `task_link` responses are
                // hundreds of KiB, so stdout and stderr must drain concurrently
                // while the child runs — never only after it exits.
                let drain = ProcessOutputDrain(
                    input: input,
                    stdout: stdoutPipe.fileHandleForReading,
                    stderr: stderrPipe.fileHandleForReading
                )

                // Runs on `stateQueue` (see `asyncAfter` below), so it must use the
                // already-on-the-queue clear helper, not the `.sync`-wrapping one.
                //
                // `DispatchWorkItem.cancel()` is documented thread-safe, so it's sound to
                // share this across the termination handler's `@Sendable` closure even
                // though the type itself isn't `Sendable`.
                //
                // The timeout covers exit, stdin and both output drains.
                // It is cancelled only when all are done. A grandchild
                // that inherits a pipe then times out instead of hanging forever.
                nonisolated(unsafe) let timeoutWorkItem = DispatchWorkItem { [weak self] in
                    guard resumeGuard.markResumed() else { return }
                    Self.terminateIfRunning(process)
                    self?.clearActiveProcessAlreadyOnStateQueue(
                        process: process, generation: generation, lane: lane)
                    continuation.resume(throwing: BobClientError.timedOut(command: command, seconds: timeout))
                }
                // Every resume funnels through `ResumeGuard`, so sharing the
                // continuation with the `@Sendable` drain completion below is sound.
                let unsafeContinuation = continuation
                let completionQueue = stateQueue
                stateQueue.asyncAfter(deadline: .now() + timeout, execute: timeoutWorkItem)

                process.terminationHandler = { [weak self] completedProcess in
                    let exitStatus = completedProcess.terminationStatus
                    drain.notifyComplete(on: completionQueue) {
                        [weak self] stdout, stderr, inputError in
                        timeoutWorkItem.cancel()
                        guard resumeGuard.markResumed() else { return }
                        // Already on `stateQueue` (see `notifyComplete` call site),
                        // so use the already-on-the-queue clear helper to keep the
                        // no-reentrant `stateQueue.sync` rule.
                        if let self {
                            self.clearActiveProcessAlreadyOnStateQueue(
                                process: completedProcess,
                                generation: generation,
                                lane: lane
                            )
                        }
                        // An older Bob can reject an option before reading stdin.
                        // Keep that diagnostic, but never accept a short write as success.
                        if let inputError, exitStatus == 0 {
                            unsafeContinuation.resume(throwing: inputError)
                            return
                        }
                        unsafeContinuation.resume(
                            returning: BobProcessResult(
                                generation: generation,
                                command: command,
                                exitStatus: exitStatus,
                                stdout: stdout,
                                stderr: stderr
                            )
                        )
                    }
                }

                do {
                    try Self.launch(process)
                    drain.start()
                } catch {
                    drain.cancelForLaunchFailure()
                    timeoutWorkItem.cancel()
                    guard resumeGuard.markResumed() else { return }
                    clearActiveProcess(process: process, generation: generation, lane: lane)
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if cancelsOnTaskCancellation {
                Self.terminateIfRunning(process)
            }
        }
    }

    public func cancelActiveProcess() {
        stateQueue.sync {
            cancelAllLaneWaitersAlreadyOnStateQueue()
            for active in activeProcesses.values {
                Self.terminateIfRunning(active.process)
            }
            activeProcesses.removeAll()
        }
    }

    /// Cancels only the named lanes. Event-note leave uses this for list/show/
    /// preview so a started write is not killed by an unrelated `cancelAll`.
    public func cancelLanes(_ lanes: Set<String>) {
        stateQueue.sync {
            for lane in lanes {
                cancelLaneWaitersAlreadyOnStateQueue(lane)
                if let active = activeProcesses[lane] {
                    Self.terminateIfRunning(active.process)
                    activeProcesses[lane] = nil
                }
            }
        }
    }

    // Foundation raises NSInvalidArgumentException (which Swift cannot catch) when
    // `terminate()` is sent before `run()`. A process enters `activeProcesses` just
    // before it is launched, so cancellation and lane replacement must tolerate that
    // short pre-launch interval instead of taking down the host application.
    static func terminateIfRunning(_ process: Process) {
        guard process.isRunning else {
            return
        }
        process.terminate()
    }

    private static func launch(_ process: Process) throws {
        // Foundation inherits the calling thread's signal mask when it starts a
        // process. Swift concurrency workers can block SIGTERM (and other signals),
        // which makes terminate() ineffective and can disrupt normal child handling.
        var childSignalMask = sigset_t()
        sigemptyset(&childSignalMask)

        var previousSignalMask = sigset_t()
        let maskError = pthread_sigmask(SIG_SETMASK, &childSignalMask, &previousSignalMask)
        guard maskError == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: Int32(maskError)) ?? .EINVAL)
        }

        defer {
            pthread_sigmask(SIG_SETMASK, &previousSignalMask, nil)
        }
        try process.run()
    }

    public static func preconditionLivePreviewArguments(
        _ arguments: [String],
        clipAuthorized: Bool
    ) {
        precondition(arguments.first == "capture", "live preview must invoke bob capture")
        precondition(arguments.contains("--dry-run"), "live preview must be a dry run")
        precondition(arguments.contains("--format"), "live preview must request JSON")
        precondition(
            arguments.contains("--no-clip") != clipAuthorized,
            "live preview reads the clipboard only with clip evidence"
        )
    }

    /// Shared JSON-envelope decode for `bob` subcommands that report a
    /// `schema_version`: runs `bob` on `lane`, maps transport failures, and
    /// rejects an unexpected schema. RefsCore reuses this instead of
    /// duplicating the error mapping.
    public func decode<T: Decodable & SchemaVersioned>(
        arguments: [String],
        expectedSchema: Int,
        environmentOverrides: [String: String] = [:],
        lane: String = "default",
        timeout: TimeInterval = BobProcessClient.defaultTimeout
    ) async throws -> T {
        try await decode(
            arguments: arguments,
            acceptedSchemas: expectedSchema...expectedSchema,
            environmentOverrides: environmentOverrides,
            lane: lane,
            timeout: timeout
        )
    }

    /// The same decode for an envelope whose newer schemas still carry
    /// every field the caller reads. A mismatch names the newest one.
    public func decode<T: Decodable & SchemaVersioned>(
        arguments: [String],
        acceptedSchemas: ClosedRange<Int>,
        environmentOverrides: [String: String] = [:],
        lane: String = "default",
        timeout: TimeInterval = BobProcessClient.defaultTimeout
    ) async throws -> T {
        let result = try await run(
            arguments: arguments,
            environmentOverrides: environmentOverrides,
            lane: lane,
            timeout: timeout
        )
        return try decodeResult(result, acceptedSchemas: acceptedSchemas)
    }

    private func decodeResult<T: Decodable & SchemaVersioned>(
        _ result: BobProcessResult, acceptedSchemas: ClosedRange<Int>
    ) throws -> T {
        let stderr = boundedProcessText(result.stderr)

        guard result.exitStatus == 0 else {
            throw BobClientError.processFailed(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let value = try decoder.decode(T.self, from: Data(trimmedStdout.utf8))
            guard acceptedSchemas.contains(value.schemaVersion) else {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: acceptedSchemas.upperBound,
                    actual: value.schemaVersion
                )
            }
            return value
        } catch let error as BobClientError {
            throw error
        } catch {
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    private func decodeTemplateCommand<T: Decodable>(
        arguments: [String],
        expectedSchema: Int? = nil,
        lane: String
    ) async throws -> T {
        let result = try await run(arguments: arguments, lane: lane)
        let stderr = boundedProcessText(result.stderr)
        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.exitStatus != 0 {
            if let command = arguments.first,
                Self.isUnsupportedCommandFailure(
                    command, exitStatus: result.exitStatus, stderr: stderr)
            {
                throw BobClientError.unsupportedCommand(command)
            }
            if !trimmedStdout.isEmpty,
                let value = try? decoder.decode(T.self, from: Data(trimmedStdout.utf8)),
                let failure = value as? CaptureTemplateProtocolResponse,
                !failure.ok,
                failure.error != nil
            {
                return value
            }
            throw BobClientError.processFailed(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        guard !trimmedStdout.isEmpty else {
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let value = try decoder.decode(T.self, from: Data(trimmedStdout.utf8))
            if let expectedSchema, let versioned = value as? SchemaVersioned,
                versioned.schemaVersion != expectedSchema
            {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: expectedSchema,
                    actual: versioned.schemaVersion
                )
            }
            return value
        } catch let error as BobClientError {
            throw error
        } catch {
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    private static func isUnsupportedCommandFailure(
        _ command: String, exitStatus: Int32, stderr: String
    ) -> Bool {
        guard exitStatus == 2 else { return false }
        let normalized = stderr.lowercased()
        return normalized.contains("unrecognized subcommand '\(command)'")
            || normalized.contains("unrecognized subcommand \"\(command)\"")
    }

    /// Report decode for `bob` subcommands whose stdout carries a valid
    /// envelope even on a non-zero exit (`bob ref scan -f json` reports
    /// per-PDF and hard failures that way). Unlike `decode`, the exit
    /// status is consulted only after stdout fails to decode:
    ///
    /// 1. Trimmed stdout decodes as `T`: the schema is checked
    ///    (`schemaMismatch` on a mismatch) and the value is returned
    ///    whatever the exit status.
    /// 2. Non-empty stdout does not decode: a non-zero exit throws
    ///    `processFailed` with bounded stderr; exit 0 throws
    ///    `malformedJSON`.
    /// 3. Empty stdout: a non-zero exit throws `processFailed`; exit 0
    ///    throws `emptyStdout`.
    ///
    /// Timeouts and launch errors propagate unchanged. Mutations pass
    /// `cancelsOnTaskCancellation: false` so cancelling the awaiting task
    /// never kills a write that may already have applied.
    public func decodeReport<T: Decodable & SchemaVersioned>(
        arguments: [String],
        expectedSchema: Int,
        environmentOverrides: [String: String] = [:],
        lane: String = "default",
        cancelsPreviousInLane: Bool = true,
        cancelsOnTaskCancellation: Bool = true,
        timeout: TimeInterval = BobProcessClient.defaultTimeout,
        allowsGuardFallback: Bool = false
    ) async throws -> T {
        let result = try await run(
            arguments: arguments,
            environmentOverrides: environmentOverrides,
            lane: lane,
            cancelsPreviousInLane: cancelsPreviousInLane,
            cancelsOnTaskCancellation: cancelsOnTaskCancellation,
            timeout: timeout
        )
        let stderr = boundedProcessText(result.stderr)
        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)

        if allowsGuardFallback,
            trimmedStdout.isEmpty,
            let unsupportedFlag = Self.unsupportedGuardFlag(
                exitStatus: result.exitStatus, stderr: stderr, arguments: arguments),
            let flagIndex = arguments.firstIndex(of: unsupportedFlag)
        {
            rememberGuardFlagUnsupported(unsupportedFlag)
            var retryArguments = arguments
            retryArguments.remove(at: flagIndex)
            return try await decodeReport(
                arguments: retryArguments,
                expectedSchema: expectedSchema,
                environmentOverrides: environmentOverrides,
                lane: lane,
                cancelsPreviousInLane: cancelsPreviousInLane,
                cancelsOnTaskCancellation: cancelsOnTaskCancellation,
                timeout: timeout,
                allowsGuardFallback: true
            )
        }

        do {
            let value = try decoder.decode(T.self, from: Data(trimmedStdout.utf8))
            guard value.schemaVersion == expectedSchema else {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: expectedSchema,
                    actual: value.schemaVersion
                )
            }
            return value
        } catch let error as BobClientError {
            throw error
        } catch {
            if !trimmedStdout.isEmpty {
                if result.exitStatus != 0 {
                    throw BobClientError.processFailed(
                        command: result.command,
                        exitStatus: result.exitStatus,
                        stderr: stderr
                    )
                }
                throw BobClientError.malformedJSON(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr,
                    reason: error.localizedDescription
                )
            }
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }
    }

    // `bob capture` has no schema_version and reports `ok: false` failures with a
    // non-zero exit but a fully valid JSON body, so it cannot use `decode(_:expectedSchema:)`:
    // that path treats any non-zero exit as a transport failure before looking at stdout,
    // which would discard the real, actionable `error` message bob already produced.
    private func decodeCaptureResult(
        arguments: [String],
        draft: String,
        environmentOverrides: [String: String] = [:],
        lane: String = "default",
        allowsGuardFallback: Bool = false,
        requiredTookIdentity: String? = nil
    ) async throws -> CaptureCommandResponse {
        let requestedIdentity = identityToken
        let result = try await runProcess(
            arguments: arguments,
            draft: draft,
            environmentOverrides: environmentOverrides,
            lane: lane,
            requiredExecutableIdentity: requiredTookIdentity
        )
        let stderr = boundedProcessText(result.stderr)
        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)

        if allowsGuardFallback,
            trimmedStdout.isEmpty,
            let unsupportedFlag = Self.unsupportedGuardFlag(
                exitStatus: result.exitStatus, stderr: stderr, arguments: arguments),
            let flagIndex = arguments.firstIndex(of: unsupportedFlag)
        {
            rememberGuardFlagUnsupported(unsupportedFlag)
            var retryArguments = arguments
            retryArguments.remove(at: flagIndex)
            return try await decodeCaptureResult(
                arguments: retryArguments,
                draft: draft,
                environmentOverrides: environmentOverrides,
                lane: lane,
                allowsGuardFallback: true,
                requiredTookIdentity: requiredTookIdentity
            )
        }

        guard !trimmedStdout.isEmpty else {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let response = try decoder.decode(
                CaptureCommandResponse.self,
                from: Data(trimmedStdout.utf8)
            )
            // Remember positive capabilities only if the executable that answered
            // is still the one whose process was requested.
            let inboxRouteAdvertised: Bool = {
                switch response {
                case .success(let success):
                    return success.inboxRoute?.supported == true
                case .failure(let failure):
                    return failure.inboxRoute?.supported == true
                }
            }()
            let requirementChoiceAdvertised: Bool = {
                switch response {
                case .success(let success):
                    return success.pullIn?.reqs?.supported == true
                case .failure(let failure):
                    return failure.pullIn?.reqs?.supported == true
                }
            }()
            let copyTextAdvertised: Bool = {
                guard case .success(let success) = response else {
                    return false
                }
                return success.copyText?.supported == true
            }()
            let tookAdvertised: Bool = {
                guard case .success(let success) = response else {
                    return false
                }
                if success.pastRecord?.supported == true {
                    return true
                }
                return success.normalizedCaptures.contains {
                    $0.pastRecord?.supported == true
                }
            }()
            if requestedIdentity == identityToken,
                inboxRouteAdvertised || requirementChoiceAdvertised || copyTextAdvertised
                    || tookAdvertised
            {
                stateQueue.sync {
                    if inboxRouteAdvertised {
                        _ = inboxRouteCapabilityIdentities.insert(requestedIdentity)
                    }
                    if requirementChoiceAdvertised {
                        _ = requirementChoiceCapabilityIdentities.insert(requestedIdentity)
                    }
                    if copyTextAdvertised {
                        _ = copyTextCapabilityIdentities.insert(requestedIdentity)
                    }
                    if tookAdvertised {
                        _ = tookCapabilityIdentities.insert(requestedIdentity)
                    }
                }
            }
            return response
        } catch {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    private func decodeCaptureTaskIDResult(
        arguments: [String],
        lane: String
    ) async throws -> CaptureTaskIDResponse {
        let result = try await run(arguments: arguments, lane: lane)
        let stderr = boundedProcessText(result.stderr)
        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedStdout.isEmpty else {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let response = try decoder.decode(CaptureTaskIDResponse.self, from: Data(trimmedStdout.utf8))
            if case .success(let success) = response, success.schemaVersion != 1 {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: 1,
                    actual: success.schemaVersion
                )
            }
            return response
        } catch let error as BobClientError {
            throw error
        } catch {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    private func decodeCapturePomodoroNameResult(
        arguments: [String],
        lane: String
    ) async throws -> CapturePomodoroNameResponse {
        let result = try await run(arguments: arguments, lane: lane)
        let stderr = boundedProcessText(result.stderr)
        let trimmedStdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedStdout.isEmpty else {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.emptyStdout(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr
            )
        }

        do {
            let response = try decoder.decode(
                CapturePomodoroNameResponse.self, from: Data(trimmedStdout.utf8))
            if case .success(let success) = response, success.schemaVersion != 1 {
                throw BobClientError.schemaMismatch(
                    command: result.command,
                    expected: 1,
                    actual: success.schemaVersion
                )
            }
            return response
        } catch let error as BobClientError {
            throw error
        } catch {
            if result.exitStatus != 0 {
                throw BobClientError.processFailed(
                    command: result.command,
                    exitStatus: result.exitStatus,
                    stderr: stderr
                )
            }
            throw BobClientError.malformedJSON(
                command: result.command,
                exitStatus: result.exitStatus,
                stderr: stderr,
                reason: error.localizedDescription
            )
        }
    }

    private func nextGeneration(
        replacingWith process: Process,
        lane: String,
        cancelsPreviousInLane: Bool
    ) -> UInt64 {
        stateQueue.sync {
            activeGeneration += 1
            // Latest-wins already waited for the previous cancelling-lane
            // request. Concurrent lanes overwrite the tracked process without
            // touching the previous child. Never SIGTERM merely because a
            // newer draft arrived.
            _ = cancelsPreviousInLane
            activeProcesses[lane] = ActiveProcess(
                generation: activeGeneration,
                process: process
            )
            return activeGeneration
        }
    }

    /// Latest-wins per cancelling lane: send at once when idle, keep only the
    /// newest waiter while a request is in flight, then run that waiter.
    ///
    /// Cancellation and enqueue share one resume-once box so an already-
    /// cancelled task cannot take the lane (or leak the continuation) when
    /// `onCancel` races the async enqueue.
    private func waitForLaneTurn(lane: String, requestID: UUID) async throws {
        let resume = LaneTurnResume()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                resume.attach(continuation)
                stateQueue.async {
                    self.enqueueLaneTurn(
                        lane: lane,
                        requestID: requestID,
                        resume: resume
                    )
                }
            }
        } onCancel: {
            stateQueue.async {
                self.cancelLaneTurn(lane: lane, requestID: requestID, resume: resume)
            }
        }
    }

    private func enqueueLaneTurn(
        lane: String,
        requestID: UUID,
        resume: LaneTurnResume
    ) {
        if resume.isResumed {
            return
        }
        var state = laneTurns[lane] ?? LaneTurnState()
        if state.inFlight == nil {
            state.inFlight = requestID
            state.inFlightStarted = Date()
            laneTurns[lane] = state
            resume.resumeSuccess()
            return
        }
        if let pending = state.pending {
            pending.resume.resumeCancelled()
        }
        state.pending = LaneTurnWaiter(id: requestID, resume: resume)
        laneTurns[lane] = state
        scheduleSupersededBoundCheck(lane: lane)
    }

    private func cancelLaneTurn(lane: String, requestID: UUID, resume: LaneTurnResume) {
        if var state = laneTurns[lane],
            let pending = state.pending,
            pending.id == requestID
        {
            state.pending = nil
            laneTurns[lane] = state
        }
        resume.resumeCancelled()
    }

    private func finishLaneTurn(lane: String, requestID: UUID) {
        stateQueue.sync {
            var state = laneTurns[lane] ?? LaneTurnState()
            guard state.inFlight == requestID else {
                return
            }
            if let pending = state.pending {
                state.pending = nil
                if pending.resume.isResumed {
                    laneTurns[lane] = nil
                } else {
                    state.inFlight = pending.id
                    state.inFlightStarted = Date()
                    laneTurns[lane] = state
                    pending.resume.resumeSuccess()
                }
            } else {
                laneTurns[lane] = nil
            }
        }
    }

    private func cancelLaneWaitersAlreadyOnStateQueue(_ lane: String) {
        guard let state = laneTurns.removeValue(forKey: lane) else {
            return
        }
        if let pending = state.pending {
            pending.resume.resumeCancelled()
        }
    }

    private func cancelAllLaneWaitersAlreadyOnStateQueue() {
        let turns = laneTurns
        laneTurns.removeAll()
        for state in turns.values {
            if let pending = state.pending {
                pending.resume.resumeCancelled()
            }
        }
    }

    private func scheduleSupersededBoundCheck(lane: String) {
        guard let state = laneTurns[lane],
              let started = state.inFlightStarted,
              state.pending != nil
        else {
            return
        }
        let remaining = Self.supersededLaneBound - Date().timeIntervalSince(started)
        if remaining <= 0 {
            if let active = activeProcesses[lane] {
                Self.terminateIfRunning(active.process)
            }
            return
        }
        stateQueue.asyncAfter(deadline: .now() + remaining) { [weak self] in
            self?.scheduleSupersededBoundCheck(lane: lane)
        }
    }

    private func clearActiveProcess(process: Process, generation: UInt64, lane: String) {
        stateQueue.sync {
            clearActiveProcessAlreadyOnStateQueue(process: process, generation: generation, lane: lane)
        }
    }

    // The timeout `DispatchWorkItem` below is itself scheduled on `stateQueue`, so it
    // must mutate `activeProcesses` directly instead of calling `clearActiveProcess`:
    // a `stateQueue.sync` from a block already running on `stateQueue` is a same-queue
    // reentrant deadlock, not a re-entrant no-op.
    private func clearActiveProcessAlreadyOnStateQueue(
        process: Process, generation: UInt64, lane: String
    ) {
        if let active = activeProcesses[lane],
            active.process === process,
            active.generation == generation
        {
            activeProcesses[lane] = nil
        }
    }
}

private struct ActiveProcess {
    let generation: UInt64
    let process: Process
}

/// One resume-once box for a lane waiter. `attach` and `onCancel` race on
/// `stateQueue`; only the first resume wins, so a cancelled task never
/// leaks the continuation or occupies `inFlight`.
private final class LaneTurnResume: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var resumed = false

    var isResumed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return resumed
    }

    func attach(_ continuation: CheckedContinuation<Void, Error>) {
        lock.lock()
        if resumed {
            lock.unlock()
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func resumeSuccess() {
        resume(with: .success(()))
    }

    func resumeCancelled() {
        resume(with: .failure(CancellationError()))
    }

    private func resume(with result: Result<Void, Error>) {
        lock.lock()
        guard !resumed else {
            lock.unlock()
            return
        }
        resumed = true
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}

private struct LaneTurnWaiter {
    let id: UUID
    let resume: LaneTurnResume
}

private struct LaneTurnState {
    var inFlight: UUID?
    var inFlightStarted: Date?
    var pending: LaneTurnWaiter?
}

/// Concurrent stdout/stderr drain for one child process.
///
/// A pipe holds at most 64 KiB: a child writing more blocks in `write(2)` until
/// someone reads. `task_link` responses are hundreds of KiB, so both pipes must
/// drain on background readers while the child runs — never only after exit.
private final class ProcessOutputDrain: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()
    private let group = DispatchGroup()
    private let stdoutHandle: FileHandle
    private let stderrHandle: FileHandle

    private let input: (pipe: Pipe, bytes: Data)?
    private var inputError: Error?

    init(input: (pipe: Pipe, bytes: Data)?, stdout: FileHandle, stderr: FileHandle) {
        self.input = input
        if input != nil { group.enter() }
        stdoutHandle = stdout
        stderrHandle = stderr
        // Enter before launch so an instant exit cannot race ahead of the readers.
        group.enter()
        group.enter()
    }

    func start() {
        if let input {
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                let handle = input.pipe.fileHandleForWriting
                do {
                    try handle.writeToPipe(input.bytes)
                } catch {
                    lock.lock()
                    inputError = error
                    lock.unlock()
                }
                try? handle.close()
                group.leave()
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let data = stdoutHandle.readDataToEndOfFile()
            lock.lock()
            stdoutData = data
            lock.unlock()
            group.leave()
        }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let data = stderrHandle.readDataToEndOfFile()
            lock.lock()
            stderrData = data
            lock.unlock()
            group.leave()
        }
    }

    func cancelForLaunchFailure() {
        if input != nil { group.leave() }
        group.leave()
        group.leave()
    }

    func notifyComplete(
        on queue: DispatchQueue, handler: @escaping @Sendable (String, String, Error?) -> Void
    ) {
        group.notify(queue: queue) { [self] in
            // Buffers are read only here, after both readers reached EOF.
            lock.lock()
            let stdout = stdoutData
            let stderr = stderrData
            let error = inputError
            lock.unlock()
            handler(
                String(data: stdout, encoding: .utf8) ?? "",
                String(data: stderr, encoding: .utf8) ?? "",
                error
            )
        }
    }
}

private final class ResumeGuard: @unchecked Sendable {
    private let lock = NSLock()
    private var hasResumed = false

    func markResumed() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !hasResumed else { return false }
        hasResumed = true
        return true
    }
}

public protocol SchemaVersioned {
    var schemaVersion: Int { get }
}

extension CaptureParseResponse: SchemaVersioned {}
extension CaptureRewriteResponse: SchemaVersioned {}
extension CaptureTargetsResponse: SchemaVersioned {}
extension CaptureCompletionResponse: SchemaVersioned {}
extension CaptureRelationLabelsResponse: SchemaVersioned {}
extension CapturePomodorosResponse: SchemaVersioned {}
extension CaptureAgendaSnapshot: SchemaVersioned {}
