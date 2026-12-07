import CaptureCore
import Foundation

/// One line of the Change Parent consequence strip.
public struct RefsReparentConsequenceLine: Equatable, Sendable {
    public enum Tone: Equatable, Sendable {
        case primary
        case secondary
        case warning
        case problem
    }

    public let text: String
    public let tone: Tone

    public init(_ text: String, tone: Tone) {
        self.text = text
        self.tone = tone
    }
}

/// The consequence strip: Bob's dry-run report rendered as lines. It
/// reports what Bob said; it never predicts legality or promises an exact
/// undo.
public struct RefsReparentConsequence: Equatable, Sendable {
    public let lines: [RefsReparentConsequenceLine]
    /// The selection or query changed after this report; it is shown dimmed
    /// and does not authorize Return.
    public let isStale: Bool

    public init(lines: [RefsReparentConsequenceLine], isStale: Bool) {
        self.lines = lines
        self.isStale = isStale
    }
}

public enum RefsReparentPresentation {
    public static let menuTitle = "Change Parent…"
    public static let headerTitle = "Change parent"
    public static let filterPlaceholder = "Filter areas, projects, and inboxes"
    public static let emptyTargets = "No areas, projects, or inboxes to move under"
    public static let previewPending = "Asking Bob what would change…"
    public static let applying = "Moving…"
    public static let followUpsCaption = "Follow-ups stay behind"
    public static let cardHints = "Type to filter · ↑↓ move · Return applies · Esc cancels"

    /// Row title: the canonical route, with aliases after it.
    public static func rowTitle(for target: CaptureTarget) -> String {
        CaptureRefFileUnder.displayName(for: target)
    }

    /// Row detail: the kind, marking the reference's current parent.
    public static func rowDetail(for target: CaptureTarget, currentParent: String?) -> String {
        let kind = target.kind
        if let currentParent,
            target.route.lowercased()
                == currentParent.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        {
            return "\(kind) · current parent"
        }
        return kind
    }

    /// The strip for the card's current state.
    public static func consequence(for card: RefsReparentCard) -> RefsReparentConsequence? {
        switch card.previewState {
        case .failed(let problem):
            return RefsReparentConsequence(lines: problemLines(problem), isStale: false)
        case .refused(let problem):
            return RefsReparentConsequence(lines: problemLines(problem), isStale: false)
        case .idle, .pending, .settled:
            break
        }
        if case .failed(let problem) = card.phase {
            var lines = problemLines(problem)
            if let response = card.consequence, response.wroteFiles {
                lines.append(
                    RefsReparentConsequenceLine(
                        appliedSummary(response), tone: .warning))
            }
            return RefsReparentConsequence(lines: lines, isStale: false)
        }
        guard let response = card.consequence else { return nil }
        return RefsReparentConsequence(
            lines: lines(for: response), isStale: card.consequenceIsStale)
    }

    /// Lines for one report: refusal, or from/to plus Bob's behavior.
    public static func lines(for response: RefsReparentResponse) -> [RefsReparentConsequenceLine] {
        if let error = response.error {
            return problemLines(error)
        }
        guard let reference = response.reference else {
            return problemLines(RefsReparentProblemMapping.invalidResponse)
        }
        var lines: [RefsReparentConsequenceLine] = []
        let destination = reference.to?.route ?? "?"
        let origin = reference.from?.route ?? "no parent"
        lines.append(RefsReparentConsequenceLine("\(origin) → \(destination)", tone: .primary))
        if let behavior = behavior(for: reference) {
            lines.append(RefsReparentConsequenceLine(behavior, tone: .secondary))
        }
        if reference.marker == "follows_on_scan" {
            lines.append(
                RefsReparentConsequenceLine(
                    "The PDF marker follows on the next scan", tone: .secondary))
        }
        if let stayed = followUpCount(
            reference.followUps.stayed.count, verb: "stays", plural: "stay")
        {
            lines.append(RefsReparentConsequenceLine("\(stayed) behind", tone: .secondary))
        }
        if let moved = followUpCount(reference.followUps.moved.count, verb: "moves", plural: "move")
        {
            lines.append(RefsReparentConsequenceLine("\(moved) with it", tone: .secondary))
        }
        if reference.relocated {
            lines.append(
                RefsReparentConsequenceLine(
                    "Today's Pomodoro link is relocated", tone: .secondary))
        }
        if reference.needsReconcile {
            lines.append(
                RefsReparentConsequenceLine("Bob flags this for a reconcile", tone: .warning))
        }
        for warning in response.warnings where !warning.isEmpty {
            lines.append(RefsReparentConsequenceLine(warning, tone: .warning))
        }
        return lines
    }

    /// Bob's task/frontmatter behavior, repair, or no-op for one row.
    public static func behavior(for reference: RefsReparentReference) -> String? {
        let destination = reference.to?.route ?? "the new parent"
        switch reference.outcome {
        case "unchanged":
            return "Already lives under \(destination) — nothing to change"
        case "repaired":
            return "Already under \(destination) — repairs its parent link and embed"
        default:
            break
        }
        switch reference.ownership {
        case "live_task":
            let from = reference.task?.from ?? reference.from?.route ?? "its parent"
            let to = reference.task?.to ?? destination
            return "Moves the reading task from \(from) to \(to)"
        case "archived_task":
            let from = reference.task?.from ?? "the old archive"
            let to = reference.task?.to ?? "\(destination)'s archive"
            return "Moves the closed reading task from \(from) to \(to)"
        case "frontmatter_owned":
            return "Updates parent: only — no reading task moves"
        default:
            return nil
        }
    }

    public static func problemLines(_ problem: RefsReparentFailure) -> [RefsReparentConsequenceLine]
    {
        var lines = [RefsReparentConsequenceLine(problem.message, tone: .problem)]
        if let hint = problem.hint, !hint.isEmpty {
            lines.append(RefsReparentConsequenceLine(hint, tone: .secondary))
        }
        return lines
    }

    /// Truthful summary for a report that wrote files before failing.
    public static func appliedSummary(_ response: RefsReparentResponse) -> String {
        let count = response.appliedPaths.count
        let files = count == 1 ? "1 file" : "\(count) files"
        let committed = response.committed == true ? " and committed" : ""
        if response.deferredPaths.isEmpty {
            return "Bob applied \(files)\(committed); not retried automatically"
        }
        return
            "Bob applied \(files)\(committed), deferred \(response.deferredPaths.count); not retried automatically"
    }

    /// The completion banner. `⌘Z move back` appears only when Bob returned
    /// a valid reverse command for a successful move.
    public static func completionStatus(_ completion: RefsReparentCompletion) -> String {
        let reference = completion.response.reference
        let destination = reference?.to?.route ?? completion.route
        switch reference?.outcome {
        case "unchanged":
            return "Already lives under \(destination)"
        case "repaired":
            return "Already under \(destination) · repaired its parent link"
        default:
            let base = "Now lives under \(destination)"
            return completion.moveBack == nil ? base : "\(base) · ⌘Z move back"
        }
    }

    /// Bob's explanation when a move has no reverse command.
    public static func moveBackUnavailableHint(_ completion: RefsReparentCompletion) -> String? {
        guard completion.moveBack == nil else { return nil }
        return completion.response.reference?.undoHint
    }

    public static func moveBackStatus(_ offer: RefsReparentMoveBackOffer) -> String {
        switch offer.phase {
        case .offered:
            return "Now lives under \(offer.route) · ⌘Z \(offer.command.label)"
        case .running:
            return "Moving back…"
        case .failed(let problem):
            return "Move back failed: \(problem.message)"
        case .completed:
            return "Moved back"
        }
    }

    public static func movedBackStatus(_ response: RefsReparentResponse) -> String {
        guard let route = response.reference?.to?.route else { return "Moved back" }
        return "Moved back under \(route)"
    }

    private static func followUpCount(_ count: Int, verb: String, plural: String) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 follow-up \(verb)" : "\(count) follow-ups \(plural)"
    }
}
