import CaptureCore
import Foundation

public enum RefsReparentKeyCommand: Equatable, Sendable {
    case submit
    case move(Int)
    case cancel
    /// A recognized card key that must not reach the filter field.
    case ignore
}

/// Key handling for the Change Parent filter. A focused filter types a
/// literal q; q outside the field dismisses like Escape. IME composition
/// owns keys until it settles.
public enum RefsReparentKeyMap {
    public static func command(
        keyCode: UInt16, modifiers: RefsCopyKeyModifiers,
        isApplying: Bool, hasMarkedText: Bool = false,
        filterIsFocused: Bool = false
    ) -> RefsReparentKeyCommand? {
        // Applying consumes every key, including the close keys.
        if isApplying { return .ignore }
        let flags = modifiers.subtracting([.capsLock, .numericPad, .function, .help])
        if keyCode == 48, flags.isEmpty || flags == .shift { return .ignore }
        if hasMarkedText { return nil }
        if keyCode == 36 || keyCode == 76, flags.isEmpty { return .submit }
        if keyCode == 53, flags.isEmpty { return .cancel }
        if keyCode == 33, flags == .control { return .cancel }
        if keyCode == 12, flags.isEmpty { return filterIsFocused ? nil : .cancel }
        if keyCode == 125, flags.isEmpty { return .move(1) }
        if keyCode == 126, flags.isEmpty { return .move(-1) }
        if flags == .control {
            if keyCode == 45 || keyCode == 38 { return .move(1) }
            if keyCode == 35 || keyCode == 40 { return .move(-1) }
        }
        return nil
    }
}

public enum RefsReparentPhase: Equatable, Sendable {
    /// Waiting for the first target snapshot.
    case loading
    case ready
    /// One apply is in flight; every input is consumed.
    case applying
    /// The last apply failed or was refused. Return previews again; it
    /// never re-applies without a fresh matching dry run.
    case failed(RefsReparentFailure)
}

public enum RefsReparentPreviewState: Equatable, Sendable {
    /// No destination is selected.
    case idle
    /// A dry run for the current request is due or in flight.
    case pending
    /// The current request's dry run succeeded; Return may apply.
    case settled
    /// Bob refused this destination.
    case refused(RefsReparentFailure)
    /// The dry run failed in transport or returned an invalid report.
    case failed(RefsReparentFailure)
}

/// Snapshot this token when launching a dry run, before any debounce or
/// await. The revision changes on every selection or query edit, so an
/// A → B → A selection never accepts the first A's response.
public struct RefsReparentPreviewRequest: Equatable, Sendable {
    public let notePath: String
    public let route: String
    public let query: String
    public let revision: UInt64
    public let cardGeneration: UInt64
}

public struct RefsReparentApplyRequest: Equatable, Sendable {
    public let notePath: String
    public let route: String
    public let revision: UInt64
    public let cardGeneration: UInt64
}

public enum RefsReparentCardEffect: Equatable, Sendable {
    case none
    case preview(RefsReparentPreviewRequest)
    case apply(RefsReparentApplyRequest)
    case cancel
}

/// A finished apply, handed to the panel for refresh and the banner.
public struct RefsReparentCompletion: Equatable, Sendable {
    public let notePath: String
    public let title: String
    public let route: String
    public let response: RefsReparentResponse
    /// Bob's normalized reverse command, or nil for repairs, no-ops, and
    /// missing or malformed undo.
    public let moveBack: RefsReparentMoveBackCommand?
}

public enum RefsReparentApplyResolution: Equatable, Sendable {
    /// The result belongs to an older request and was dropped.
    case ignored
    case completed(RefsReparentCompletion)
    /// Bob refused, failed, or partly applied. `response` is nil for a
    /// transport failure. Callers refresh when `response?.wroteFiles` (or
    /// on any timeout) and never retry automatically.
    case failed(RefsReparentFailure, response: RefsReparentResponse?)
}

/// Pure state for Bob Refs' Change Parent card. It freezes the reference
/// from the list snapshot, ranks Bob's cached targets locally, and emits
/// preview/apply effects; Bob computes every consequence and performs
/// every write.
public struct RefsReparentCard: Equatable, Sendable {
    public let frozenItemID: String
    public let notePath: String
    public let title: String
    /// Bob's current parent route from the list snapshot (ordering only).
    public let currentParent: String?
    public let cardGeneration: UInt64

    public private(set) var query = ""
    public private(set) var phase: RefsReparentPhase = .loading
    public private(set) var previewState: RefsReparentPreviewState = .idle
    public private(set) var selectedRoute: String?
    public private(set) var revision: UInt64 = 0
    public private(set) var pendingRequest: RefsReparentPreviewRequest?
    /// The latest dry-run report. It stays visible after a selection or
    /// query change, marked stale, until the next report replaces it.
    public private(set) var consequence: RefsReparentResponse?
    public private(set) var consequenceRoute: String?
    public private(set) var consequenceIsStale = false
    public private(set) var inFlightApply: RefsReparentApplyRequest?
    public private(set) var visibleTargets: [CaptureTarget] = []
    public private(set) var isDismissed = false
    private var authorizedRequest: RefsReparentPreviewRequest?
    private var orderedTargets: [CaptureTarget] = []

    public init(item: RefItem, generation: UInt64) {
        self.init(
            notePath: item.id,
            title: item.rawTitle,
            currentParent: item.parentRoute,
            generation: generation
        )
    }

    public init(notePath: String, title: String, currentParent: String?, generation: UInt64) {
        frozenItemID = notePath
        self.notePath = notePath
        self.title = title
        self.currentParent = currentParent
        cardGeneration = generation
    }

    public var isApplying: Bool { phase == .applying }

    public var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    /// Whether Return would apply right now.
    public var canApply: Bool {
        guard phase == .ready, previewState == .settled, inFlightApply == nil,
            let selectedRoute, let authorizedRequest
        else {
            return false
        }
        return authorizedRequest.route == selectedRoute
            && authorizedRequest.revision == revision
            && authorizedRequest.cardGeneration == cardGeneration
            && visibleTargets.contains { $0.route == selectedRoute }
    }

    public var selectedIndex: Int? {
        guard let selectedRoute else { return nil }
        return visibleTargets.firstIndex { $0.route == selectedRoute }
    }

    /// Publishes a target snapshot (initial, refresh, or stale cache).
    /// The selected route survives when it is still offered; otherwise the
    /// first row is selected and previewed.
    @discardableResult
    public mutating func applyTargets(
        _ targets: [CaptureTarget], lastUsedRoute: String?
    ) -> RefsReparentCardEffect {
        guard !isDismissed else { return .none }
        orderedTargets = CaptureRefFileUnder.reparentOrderedTargets(
            targets, currentParent: currentParent, lastUsedRoute: lastUsedRoute)
        visibleTargets = CaptureRefFileUnder.rankedSuppliedTargets(orderedTargets, query: query)
        if phase == .applying {
            return .none
        }
        if phase == .loading {
            phase = .ready
        }
        if let selectedRoute, visibleTargets.contains(where: { $0.route == selectedRoute }) {
            if previewState == .idle, phase == .ready {
                return requestPreview()
            }
            return .none
        }
        return selectFirstVisible()
    }

    @discardableResult
    public mutating func editQuery(_ value: String) -> RefsReparentCardEffect {
        guard !isDismissed, phase != .applying else { return .none }
        query = value
        visibleTargets = CaptureRefFileUnder.rankedSuppliedTargets(orderedTargets, query: query)
        clearFailure()
        if phase == .loading {
            invalidate()
            return .none
        }
        return selectFirstVisible()
    }

    @discardableResult
    public mutating func select(route: String) -> RefsReparentCardEffect {
        guard !isDismissed, phase != .applying, phase != .loading,
            visibleTargets.contains(where: { $0.route == route })
        else {
            return .none
        }
        if route == selectedRoute, previewState == .pending || previewState == .settled {
            return .none
        }
        clearFailure()
        selectedRoute = route
        return requestPreview()
    }

    @discardableResult
    public mutating func handle(_ command: RefsReparentKeyCommand) -> RefsReparentCardEffect {
        guard !isDismissed, phase != .applying else { return .none }
        switch command {
        case .ignore:
            return .none
        case .cancel:
            return dismiss()
        case .move(let delta):
            guard phase != .loading, !visibleTargets.isEmpty else { return .none }
            let count = visibleTargets.count
            let origin = selectedIndex ?? (delta >= 0 ? -1 : 0)
            let index = ((origin + delta) % count + count) % count
            return select(route: visibleTargets[index].route)
        case .submit:
            if case .failed = phase {
                // Explicit retry path: preview again, never re-apply blind.
                clearFailure()
                return selectedRoute == nil ? .none : requestPreview()
            }
            if case .failed = previewState, selectedRoute != nil {
                // A dry run that failed in transport is retried, not applied.
                return requestPreview()
            }
            guard canApply, let selectedRoute else { return .none }
            let request = RefsReparentApplyRequest(
                notePath: notePath,
                route: selectedRoute,
                revision: revision,
                cardGeneration: cardGeneration
            )
            phase = .applying
            inFlightApply = request
            pendingRequest = nil
            return .apply(request)
        }
    }

    /// Accepts a dry run only for the current pending request.
    @discardableResult
    public mutating func applyPreview(
        _ response: RefsReparentResponse, for request: RefsReparentPreviewRequest
    ) -> Bool {
        guard acceptsPreview(for: request) else { return false }
        pendingRequest = nil
        if let issue = RefsReparentAuthorization.validatePreview(
            response, notePath: notePath, route: request.route)
        {
            authorizedRequest = nil
            if case .refused(let failure) = issue {
                consequence = response
                consequenceRoute = request.route
                consequenceIsStale = false
                previewState = .refused(failure)
            } else {
                consequence = nil
                consequenceRoute = nil
                consequenceIsStale = false
                previewState = .failed(RefsReparentProblemMapping.problem(for: issue))
            }
            return true
        }
        consequence = response
        consequenceRoute = request.route
        consequenceIsStale = false
        previewState = .settled
        authorizedRequest = request
        return true
    }

    /// Records a transport failure for the current pending request.
    @discardableResult
    public mutating func failPreview(
        _ problem: RefsReparentFailure, for request: RefsReparentPreviewRequest
    ) -> Bool {
        guard acceptsPreview(for: request) else { return false }
        pendingRequest = nil
        authorizedRequest = nil
        previewState = .failed(problem)
        if consequence != nil {
            consequenceIsStale = true
        }
        return true
    }

    /// Resolves the in-flight apply with Bob's report.
    public mutating func completeApply(
        _ response: RefsReparentResponse, for request: RefsReparentApplyRequest
    ) -> RefsReparentApplyResolution {
        guard inFlightApply == request, phase == .applying else { return .ignored }
        inFlightApply = nil
        invalidate()
        consequence = response
        consequenceRoute = request.route
        consequenceIsStale = false
        previewState = .idle
        if let issue = RefsReparentAuthorization.validateApplied(
            response, notePath: notePath, route: request.route)
        {
            let problem =
                RefsReparentProblemMapping.responseProblem(response)
                ?? RefsReparentProblemMapping.problem(for: issue)
            phase = .failed(problem)
            return .failed(problem, response: response)
        }
        phase = .ready
        return .completed(
            RefsReparentCompletion(
                notePath: notePath,
                title: response.reference?.title ?? title,
                route: response.reference?.to?.route ?? request.route,
                response: response,
                moveBack: RefsReparentMoveBackCommand(response: response, notePath: notePath)
            ))
    }

    /// Resolves the in-flight apply with a transport failure. Bob may still
    /// have written, so the caller refreshes after a timeout.
    public mutating func failApply(
        _ problem: RefsReparentFailure, for request: RefsReparentApplyRequest
    ) -> RefsReparentApplyResolution {
        guard inFlightApply == request, phase == .applying else { return .ignored }
        inFlightApply = nil
        invalidate()
        previewState = .idle
        phase = .failed(problem)
        return .failed(problem, response: nil)
    }

    /// Esc, q, or Ctrl+[ through the panel's layer ladder. Consumed while
    /// applying.
    @discardableResult
    public mutating func dismiss() -> RefsReparentCardEffect {
        guard !isDismissed, phase != .applying else { return .none }
        isDismissed = true
        invalidate()
        return .cancel
    }

    private func acceptsPreview(for request: RefsReparentPreviewRequest) -> Bool {
        !isDismissed && phase == .ready && pendingRequest == request
            && request.revision == revision && request.cardGeneration == cardGeneration
            && request.route == selectedRoute
    }

    private mutating func selectFirstVisible() -> RefsReparentCardEffect {
        guard let first = visibleTargets.first else {
            selectedRoute = nil
            invalidate()
            previewState = .idle
            return .none
        }
        selectedRoute = first.route
        return requestPreview()
    }

    private mutating func requestPreview() -> RefsReparentCardEffect {
        invalidate()
        guard let selectedRoute, phase == .ready else {
            previewState = .idle
            return .none
        }
        let request = RefsReparentPreviewRequest(
            notePath: notePath,
            route: selectedRoute,
            query: query,
            revision: revision,
            cardGeneration: cardGeneration
        )
        pendingRequest = request
        previewState = .pending
        return .preview(request)
    }

    /// Invalidates authorization at once and keeps the last consequence
    /// visible as stale.
    private mutating func invalidate() {
        revision &+= 1
        pendingRequest = nil
        authorizedRequest = nil
        if consequence != nil {
            consequenceIsStale = true
        }
    }

    private mutating func clearFailure() {
        if case .failed = phase {
            phase = .ready
        }
    }
}

// MARK: - Move back

/// Where a move-back offer is valid: the vault and Bob executable that
/// produced it.
public struct RefsReparentMoveBackScope: Equatable, Sendable {
    public let vaultIdentity: String
    public let executableIdentity: String

    public init(vaultIdentity: String, executableIdentity: String) {
        self.vaultIdentity = vaultIdentity
        self.executableIdentity = executableIdentity
    }
}

public enum RefsReparentMoveBackPhase: Equatable, Sendable {
    case offered
    case running
    /// Stays visible with Bob's error and hint; only an explicit user
    /// action runs it again.
    case failed(RefsReparentFailure)
    case completed
}

public enum RefsReparentMoveBackResolution: Equatable, Sendable {
    case ignored
    case completed(RefsReparentResponse)
    case failed(RefsReparentFailure, response: RefsReparentResponse?)
}

/// The in-memory ⌘Z move-back offer after a successful move. It exists
/// only when Bob returned a valid reverse command, runs that command at
/// most once per explicit trigger, and never persists.
public struct RefsReparentMoveBackOffer: Equatable, Sendable {
    public let notePath: String
    public let title: String
    /// The route the reference now lives under.
    public let route: String
    public let command: RefsReparentMoveBackCommand
    public let scope: RefsReparentMoveBackScope
    public private(set) var phase: RefsReparentMoveBackPhase = .offered

    public init?(completion: RefsReparentCompletion, scope: RefsReparentMoveBackScope) {
        guard let command = completion.moveBack else { return nil }
        notePath = completion.notePath
        title = completion.title
        route = completion.route
        self.command = command
        self.scope = scope
    }

    public var isRunning: Bool { phase == .running }

    /// Whether ⌘Z (or an explicit retry) may run the command now.
    public var canTrigger: Bool {
        switch phase {
        case .offered, .failed: return true
        case .running, .completed: return false
        }
    }

    /// Whether the offer still applies to this vault and executable.
    public func isValid(in scope: RefsReparentMoveBackScope) -> Bool {
        self.scope == scope
    }

    /// Returns the command once and marks the offer running; nil while
    /// running or after completion.
    public mutating func trigger() -> RefsReparentMoveBackCommand? {
        guard canTrigger else { return nil }
        phase = .running
        return command
    }

    public mutating func complete(_ response: RefsReparentResponse)
        -> RefsReparentMoveBackResolution
    {
        guard phase == .running else { return .ignored }
        if let issue = RefsReparentAuthorization.validateApplied(response, notePath: notePath) {
            let problem =
                RefsReparentProblemMapping.responseProblem(response)
                ?? RefsReparentProblemMapping.problem(for: issue)
            phase = .failed(problem)
            return .failed(problem, response: response)
        }
        phase = .completed
        return .completed(response)
    }

    public mutating func fail(_ problem: RefsReparentFailure) -> RefsReparentMoveBackResolution {
        guard phase == .running else { return .ignored }
        phase = .failed(problem)
        return .failed(problem, response: nil)
    }
}
