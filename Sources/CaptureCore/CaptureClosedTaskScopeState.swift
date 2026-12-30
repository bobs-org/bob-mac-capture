import Foundation

/// Open/closed scope and candidate provenance for one Go To Tasks, `((`,
/// `~`, or `~~` picker session.
///
/// The requested scope can move ahead of the displayed rows while Bob is
/// fetching. `appliedIncludesClosedTasks` always describes `candidates`; a
/// failed request returns the desired scope to that applied snapshot. `true`
/// requests and describes Bob's closed-only list.
///
/// `cachedOpenSnapshot` / `cachedClosedSnapshot` are keyed by draft,
/// replacement range, source, direction, and bob identity. A return toggle
/// that hits the cache swaps rows with no subprocess. Any key change
/// invalidates both slots.
public struct CaptureClosedTaskScopeState: Equatable {
    public enum SourceKind: String, Equatable, Sendable {
        case taskGoto
        case wikilinkTask
        case linksTo
        case linkedFrom
    }

    public struct SessionKey: Equatable, Sendable {
        public let draftSnapshot: String
        public let replacementStart: Int
        public let replacementEnd: Int
        public let sourceKind: SourceKind
        public let bobIdentity: String

        public init(
            draftSnapshot: String,
            replacementRange: CaptureRange,
            sourceKind: SourceKind,
            bobIdentity: String
        ) {
            self.draftSnapshot = draftSnapshot
            self.replacementStart = replacementRange.start
            self.replacementEnd = replacementRange.end
            self.sourceKind = sourceKind
            self.bobIdentity = bobIdentity
        }
    }

    public struct CachedSnapshot: Equatable, Sendable {
        public let candidates: [CaptureCompletionCandidate]
        public let omittedClosedTasks: Int?
        public let warnings: [String]

        public init(
            candidates: [CaptureCompletionCandidate],
            omittedClosedTasks: Int? = nil,
            warnings: [String] = []
        ) {
            self.candidates = candidates
            self.omittedClosedTasks = omittedClosedTasks
            self.warnings = warnings
        }
    }

    public enum ToggleOutcome: Equatable, Sendable {
        case cached(CachedSnapshot)
        case join
        case fetch(Request)
    }

    public struct Snapshot: Equatable {
        public let candidates: [CaptureCompletionCandidate]
        public let appliedIncludesClosedTasks: Bool
        public let desiredIncludesClosedTasks: Bool

        fileprivate init(
            candidates: [CaptureCompletionCandidate],
            appliedIncludesClosedTasks: Bool,
            desiredIncludesClosedTasks: Bool
        ) {
            self.candidates = candidates
            self.appliedIncludesClosedTasks = appliedIncludesClosedTasks
            self.desiredIncludesClosedTasks = desiredIncludesClosedTasks
        }
    }

    public struct Request: Equatable, Sendable {
        fileprivate let sessionID: UUID
        public let generation: UInt64
        public let includesClosedTasks: Bool
    }

    public private(set) var sessionID: UUID?
    public private(set) var generation: UInt64 = 0
    public private(set) var candidates: [CaptureCompletionCandidate] = []
    public private(set) var appliedIncludesClosedTasks = false
    public private(set) var desiredIncludesClosedTasks = false
    public private(set) var pendingRequest: Request?
    public private(set) var cacheKey: SessionKey?
    public private(set) var cachedOpenSnapshot: CachedSnapshot?
    public private(set) var cachedClosedSnapshot: CachedSnapshot?
    private var attemptedClosedCache = false

    public var hasPendingRequest: Bool { pendingRequest != nil }
    /// Only an explicit toggle can promote a background read to a scope change.
    public var isCachingClosed: Bool {
        pendingRequest?.includesClosedTasks == true && !desiredIncludesClosedTasks
    }

    public init() {}

    /// Starts a distinct picker session from a Bob response or a chip snapshot.
    public mutating func beginSession(
        candidates: [CaptureCompletionCandidate],
        appliedIncludesClosedTasks: Bool,
        desiredIncludesClosedTasks: Bool? = nil
    ) {
        sessionID = UUID()
        generation = 0
        self.candidates = candidates
        self.appliedIncludesClosedTasks = appliedIncludesClosedTasks
        self.desiredIncludesClosedTasks = desiredIncludesClosedTasks ?? appliedIncludesClosedTasks
        pendingRequest = nil
        cacheKey = nil
        cachedOpenSnapshot = nil
        cachedClosedSnapshot = nil
        attemptedClosedCache = false
    }

    public mutating func beginSession(from snapshot: Snapshot) {
        beginSession(
            candidates: snapshot.candidates,
            appliedIncludesClosedTasks: snapshot.appliedIncludesClosedTasks,
            desiredIncludesClosedTasks: snapshot.desiredIncludesClosedTasks
        )
    }

    /// Keeps the in-flight generation and both cache slots when `key`
    /// matches the live session; otherwise starts a new session.
    public mutating func retainOrBeginSession(
        key: SessionKey,
        candidates: [CaptureCompletionCandidate],
        appliedIncludesClosedTasks: Bool,
        desiredIncludesClosedTasks: Bool? = nil,
        omittedClosedTasks: Int? = nil,
        warnings: [String] = []
    ) {
        if cacheKey != key || sessionID == nil {
            beginSession(
                candidates: candidates,
                appliedIncludesClosedTasks: appliedIncludesClosedTasks,
                desiredIncludesClosedTasks: desiredIncludesClosedTasks
            )
            cacheKey = key
            rememberCurrentSnapshot(
                omittedClosedTasks: omittedClosedTasks,
                warnings: warnings
            )
            return
        }
        guard pendingRequest == nil || isCachingClosed else {
            return
        }
        self.candidates = candidates
        self.appliedIncludesClosedTasks = appliedIncludesClosedTasks
        self.desiredIncludesClosedTasks = desiredIncludesClosedTasks ?? appliedIncludesClosedTasks
        rememberCurrentSnapshot(
            omittedClosedTasks: omittedClosedTasks,
            warnings: warnings
        )
    }

    /// Reserve at most one speculative read per session, including failures.
    /// A missing omission count (Go To or an older Bob) means unknown.
    public mutating func requestClosedCache() -> Request? {
        guard let sessionID, !attemptedClosedCache, pendingRequest == nil,
            !appliedIncludesClosedTasks, !desiredIncludesClosedTasks,
            cachedClosedSnapshot == nil, cachedOpenSnapshot?.omittedClosedTasks != 0
        else { return nil }
        attemptedClosedCache = true
        generation &+= 1
        pendingRequest = Request(
            sessionID: sessionID, generation: generation, includesClosedTasks: true)
        return pendingRequest
    }

    /// Requests a full replacement snapshot for the requested scope.
    @discardableResult
    public mutating func request(includesClosedTasks: Bool) -> Request? {
        guard let sessionID else {
            return nil
        }
        generation &+= 1
        desiredIncludesClosedTasks = includesClosedTasks
        pendingRequest = nil
        let request = Request(
            sessionID: sessionID,
            generation: generation,
            includesClosedTasks: includesClosedTasks
        )
        pendingRequest = request
        return request
    }

    /// Flips the latest requested choice, including while an earlier fetch is pending.
    @discardableResult
    public mutating func toggle() -> Request? {
        switch toggleScope() {
        case .fetch(let request):
            return request
        case .cached, .join, .none:
            return nil
        }
    }

    /// Flips scope: a cache hit applies rows immediately and supersedes any
    /// in-flight fetch; a miss starts one latest-wins request.
    public mutating func toggleScope() -> ToggleOutcome? {
        if isCachingClosed {
            desiredIncludesClosedTasks = true
            return .join
        }
        let target = !desiredIncludesClosedTasks
        if let cached = cachedSnapshot(includesClosedTasks: target) {
            guard sessionID != nil else {
                return nil
            }
            generation &+= 1
            pendingRequest = nil
            desiredIncludesClosedTasks = target
            appliedIncludesClosedTasks = target
            candidates = cached.candidates
            return .cached(cached)
        }
        guard let request = request(includesClosedTasks: target) else {
            return nil
        }
        return .fetch(request)
    }

    public func cachedSnapshot(includesClosedTasks: Bool) -> CachedSnapshot? {
        includesClosedTasks ? cachedClosedSnapshot : cachedOpenSnapshot
    }

    /// Replaces the hidden open rows a return toggle shows, after a background
    /// refresh landed while the closed list was on screen.
    public mutating func refreshOpenSnapshot(
        candidates: [CaptureCompletionCandidate],
        omittedClosedTasks: Int?,
        warnings: [String]
    ) {
        guard sessionID != nil, appliedIncludesClosedTasks || desiredIncludesClosedTasks else {
            return
        }
        cachedOpenSnapshot = CachedSnapshot(
            candidates: candidates,
            omittedClosedTasks: omittedClosedTasks,
            warnings: warnings
        )
    }

    /// Invalidates in-flight responses while preserving the chip's desired scope
    /// and the applied candidate snapshot.
    public mutating func invalidatePendingRequest() {
        generation &+= 1
        pendingRequest = nil
    }

    public func isCurrent(_ request: Request) -> Bool {
        pendingRequest == request
            && sessionID == request.sessionID
            && generation == request.generation
    }

    /// A speculative read fills only the hidden slot unless Command-X joined it.
    @discardableResult
    public mutating func apply(
        candidates: [CaptureCompletionCandidate],
        for request: Request,
        omittedClosedTasks: Int? = nil,
        warnings: [String] = []
    ) -> Bool {
        guard isCurrent(request) else {
            return false
        }
        if isCachingClosed {
            cachedClosedSnapshot = CachedSnapshot(candidates: candidates, warnings: warnings)
            pendingRequest = nil
            return true
        }
        self.candidates = candidates
        appliedIncludesClosedTasks = request.includesClosedTasks
        desiredIncludesClosedTasks = request.includesClosedTasks
        pendingRequest = nil
        rememberCurrentSnapshot(
            omittedClosedTasks: omittedClosedTasks,
            warnings: warnings
        )
        return true
    }

    /// Settles a failed latest request back to the scope of its usable rows.
    @discardableResult
    public mutating func fail(_ request: Request) -> Bool {
        guard isCurrent(request) else {
            return false
        }
        desiredIncludesClosedTasks = appliedIncludesClosedTasks
        pendingRequest = nil
        return true
    }

    public var snapshot: Snapshot {
        Snapshot(
            candidates: candidates,
            appliedIncludesClosedTasks: appliedIncludesClosedTasks,
            desiredIncludesClosedTasks: desiredIncludesClosedTasks
        )
    }

    private mutating func rememberCurrentSnapshot(
        omittedClosedTasks: Int?,
        warnings: [String]
    ) {
        let cached = CachedSnapshot(
            candidates: candidates,
            omittedClosedTasks: appliedIncludesClosedTasks ? nil : omittedClosedTasks,
            warnings: warnings
        )
        if appliedIncludesClosedTasks {
            cachedClosedSnapshot = cached
        } else {
            cachedOpenSnapshot = cached
        }
    }
}
