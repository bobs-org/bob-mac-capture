import Foundation

/// Decides what `snipstop publish` runs next, and what the receipt says about it.
///
/// This is a pure value. Its owner starts the request it returns, one at a time, and hands
/// the reply to `finish`. Running the same request again is always safe, so nothing here
/// has to survive the app quitting.
public struct CaptureSnippetPublishQueue: Sendable {
    private enum Step: Sendable {
        /// Publishes the named snippets, and nothing else.
        case named
        /// Looks again before a button takes more than the named snippets along, because
        /// the repository can have changed since the receipt was written.
        case confirming(CaptureSnippetReceipt.Action, SnipstopPublishReport)
        case committingEverything
        case pushingEverything
    }

    /// The snippets saved in this session that are not known to be published, oldest first.
    public private(set) var unpublished: [String] = []
    public private(set) var receipt: CaptureSnippetReceipt?
    /// How the last publish ended, for Settings. Unlike the receipt, it stays after it was
    /// dismissed, and so does its button.
    public private(set) var lastResult: CaptureSnippetReceipt?
    private var step: Step?
    /// The snippets the running step named.
    private var named: [String] = []
    /// A snippet was saved while a step was running, so its reply is already out of date.
    private var hasNewSave = false
    /// The report behind the button of `lastResult`.
    private var held: SnipstopPublishReport?
    /// Saved snippets that the app's own catalog did not show.
    private var notLive: Set<String> = []

    public init() {}

    public var isRunning: Bool { step != nil }

    /// A snippet was stored. `isLive` is whether the app's catalog shows it.
    public mutating func saved(_ trigger: String, isLive: Bool) -> SnipstopPublishRequest? {
        unpublished.removeAll { $0 == trigger }
        unpublished.append(trigger)
        if isLive {
            notLive.remove(trigger)
        } else {
            notLive.insert(trigger)
        }
        receipt = .saved(trigger, isLive: isLive)
        guard !isRunning else {
            hasNewSave = true
            return nil
        }
        return publishNamed()
    }

    /// The button of the last result, in the receipt or in Settings.
    public mutating func pressAction() -> SnipstopPublishRequest? {
        guard !isRunning, let action = lastResult?.action else { return nil }
        receipt = .running(action)
        guard action != .retry, let held else { return publishNamed() }
        named = unpublished
        step = .confirming(action, held)
        return SnipstopPublishRequest(expectedTriggers: named, isDryRun: true)
    }

    public mutating func dismissReceipt() {
        receipt = nil
    }

    /// Takes the reply to the last request, and returns the next one.
    public mutating func finish(
        _ result: Result<SnipstopPublishReply, any Error>
    ) -> SnipstopPublishRequest? {
        guard let step else { return nil }
        self.step = nil
        let isOutdated = hasNewSave
        hasNewSave = false

        let report: SnipstopPublishReport
        switch result {
        case .success(.report(let answer)):
            report = answer
        case .success(.refused(let refusal)):
            return isOutdated ? publishNamed() : stop(.failed(named, error: refusal))
        case .failure(let error):
            return isOutdated ? publishNamed() : stop(.failed(named, error: error))
        }

        switch step {
        case .confirming(let action, let shown):
            guard !isOutdated, report.isHeld(like: shown) else { return publishNamed() }
            return takeEverything(for: action)
        case .committingEverything where report.status != .held:
            return publishNamed()
        case .pushingEverything where report.status != .held,
            .named where report.status != .held:
            let isLive = notLive.isDisjoint(with: named)
            unpublished.removeAll(where: named.contains)
            notLive.subtract(named)
            return isOutdated
                ? publishNamed() : stop(.published(named, report: report, isLive: isLive))
        case .named, .committingEverything, .pushingEverything:
            return isOutdated
                ? publishNamed() : stop(.held(named, report: report), held: report)
        }
    }

    private mutating func publishNamed() -> SnipstopPublishRequest {
        step = .named
        named = unpublished
        return SnipstopPublishRequest(expectedTriggers: named)
    }

    private mutating func takeEverything(
        for action: CaptureSnippetReceipt.Action
    ) -> SnipstopPublishRequest {
        guard case .commitAllEdits = action else {
            step = .pushingEverything
            return SnipstopPublishRequest(expectedTriggers: named, includesEverything: true)
        }
        // `--all` would push every waiting commit too, which this button does not say. The
        // push that follows names the snippets again.
        step = .committingEverything
        return SnipstopPublishRequest(
            expectedTriggers: named, includesEverything: true, pushes: false)
    }

    private mutating func stop(
        _ result: CaptureSnippetReceipt, held report: SnipstopPublishReport? = nil
    ) -> SnipstopPublishRequest? {
        receipt = result
        lastResult = result
        held = report
        return nil
    }
}

extension SnipstopPublishReport {
    /// Whether a button written for `shown` still includes what it says.
    fileprivate func isHeld(like shown: Self) -> Bool {
        status == .held && reason == shown.reason && otherTriggers == shown.otherTriggers
            && waitingCommitCount == shown.waitingCommitCount
            && otherCommitCount == shown.otherCommitCount
    }
}
