import Foundation

/// One line about snippets that were just saved, for the capture panel's footer.
public struct CaptureSnippetReceipt: Sendable, Equatable {
    /// What the receipt's button does. The ones that publish more than the card showed say
    /// what they include, beside the names in the sentence.
    public enum Action: Sendable, Equatable {
        case commitAllEdits
        /// How many commits would be pushed.
        case pushAll(Int)
        case retry

        public var title: String {
            switch self {
            case .commitAllEdits: "Commit all edits"
            case .pushAll(let count): "Push all \(count)"
            case .retry: "Retry"
            }
        }
    }

    public let sentence: String
    public let action: Action?
    /// More about a failure, such as Git's own words.
    public let detail: String?
    /// Whether it goes away by itself. Anything that still needs the user stays.
    public let fades: Bool

    init(_ sentence: String, action: Action? = nil, detail: String? = nil, fades: Bool = false) {
        self.sentence = sentence
        self.action = action
        self.detail = detail
        self.fades = fades
    }
}

// MARK: - Sentences

extension CaptureSnippetReceipt {
    private static let notRefreshed = "but this list has not refreshed"

    /// The snippet is stored, and Git has not started.
    static func saved(_ trigger: String, isLive: Bool) -> Self {
        isLive
            ? Self("\(trigger) saved and ready to use", fades: true)
            : Self("\(trigger) saved, \(notRefreshed)")
    }

    /// The button was pressed, and its run has not answered.
    static func running(_ action: Action) -> Self {
        switch action {
        case .commitAllEdits: Self("Committing all edits to snippets.yml…")
        case .pushAll(let count): Self("Pushing \(count) commits…")
        case .retry: Self("Trying again…")
        }
    }

    static func published(
        _ triggers: [String], report: SnipstopPublishReport, isLive: Bool
    ) -> Self {
        let done = "\(list(triggers)) saved, committed, and pushed"
        if let error = report.applyError {
            return Self(
                "\(done). Newer snippets from \(place(report)) are not in use here yet",
                detail: error)
        }
        return isLive ? Self(done, fades: true) : Self("\(done), \(notRefreshed)")
    }

    static func held(_ triggers: [String], report: SnipstopPublishReport) -> Self {
        let place = place(report)
        let why: String
        var action = Action.retry
        switch report.reason {
        case .otherEdits:
            let names =
                report.otherTriggers.isEmpty
                ? "" : " (\(list(report.otherTriggers, limit: 6)))"
            why = "Not committed: snippets.yml has other edits\(names)"
            action = .commitAllEdits
        case .otherCommits:
            let repository = report.destination?.split(separator: "/").last.map { "\($0) " } ?? ""
            let count = report.otherCommitCount
            why =
                "Not pushed: \(count) other \(repository)"
                + (count == 1 ? "commit is waiting" : "commits are waiting")
            action = .pushAll(report.waitingCommitCount)
        case .unreachable:
            why = "Could not reach \(place)"
        case .commitFailed:
            why = "Not committed: git commit failed"
        case .hookAddedFiles:
            why = "Not pushed: a Git hook added other files to the commit"
        case .noUpstream:
            why = "Not pushed: this branch has no remote branch"
        case .pushRejected:
            why = "Not pushed: \(place) refused it"
        case .rebaseConflict:
            why = "Not pushed: newer commits on \(place) conflict with this one"
        case .remoteAhead:
            why = "Not pushed: \(place) has newer commits, and some files here are not committed"
        case .repoBusy:
            why = "Not published: another Git operation is unfinished"
        case .other, nil:
            why = "Not published: \(report.detail)"
        }
        let isCommitted = report.commit != nil
        return Self(
            "\(list(triggers)) saved\(isCommitted ? " and committed" : ""). \(why)",
            action: action, detail: report.gitOutput ?? report.detail)
    }

    /// There is no report, so whether anything was committed is not known.
    static func failed(_ triggers: [String], error: any Error) -> Self {
        var action: Action? = .retry
        let why: String
        var detail: String?
        if let refusal = error as? SnipstopRefusal {
            detail = refusal.message
            if refusal.kind == .notInRepo {
                why = "snippets.yml is not in a Git repository"
                action = nil
            } else {
                why = "snipstop could not use Git"
            }
        } else if case .timedOut? = error as? SnipstopProcessError {
            why = "snipstop took too long to answer"
        } else {
            why = "snipstop did not give a usable answer"
        }
        return Self(
            "\(list(triggers)) saved. Not published: \(why)", action: action, detail: detail)
    }

    /// `owner/name` is on GitHub. snipstop names every other place in full.
    private static func place(_ report: SnipstopPublishReport) -> String {
        guard let destination = report.destination else { return "the remote" }
        let parts = destination.split(separator: "/", omittingEmptySubsequences: false)
        let isOnGitHub = parts.count == 2 && !parts.contains("") && !parts[0].contains(".")
        return isOnGitHub ? "GitHub" : destination
    }

    /// `a`, `a and b`, or `a, b, and 2 more`.
    private static func list(_ names: [String], limit: Int = 3) -> String {
        guard names.count > limit else {
            return names.count < 3
                ? names.joined(separator: " and ")
                : names.dropLast().joined(separator: ", ") + ", and \(names[names.count - 1])"
        }
        let shown = names.prefix(limit - 1).joined(separator: ", ")
        return "\(shown), and \(names.count - limit + 1) more"
    }
}
