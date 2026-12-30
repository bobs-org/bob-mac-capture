import Foundation

/// One Closed snapshot per picker session. Build its ordinary deduplicated
/// picker index only on the first count, away from the presentation worker.
public actor CaptureClosedTaskMatchCounter {
    private let source: CaptureClosedTaskScopeState.SourceKind
    private let candidates: [CaptureCompletionCandidate]
    private var countMatches: ((String) -> Int)?

    public init(
        source: CaptureClosedTaskScopeState.SourceKind,
        candidates: [CaptureCompletionCandidate]
    ) {
        self.source = source
        self.candidates = candidates
    }

    public func count(filter: String) -> Int {
        guard !Task.isCancelled, !candidates.isEmpty else { return 0 }
        if let countMatches { return countMatches(filter) }
        let count: (String) -> Int
        switch source {
        case .taskGoto:
            count =
                TaskLinkPickerIndex(
                    candidates: candidates, mode: .taskGoto, includesClosedTasks: true
                ).closedMatchCount
        case .wikilinkTask:
            count =
                WikilinkTaskPickerIndex(
                    candidates: candidates, includesClosedTasks: true
                ).closedMatchCount
        case .linksTo, .linkedFrom:
            count =
                DependencyPickerIndex(
                    candidates: candidates,
                    direction: source == .linksTo ? .linksTo : .linkedFrom,
                    includesClosedTasks: true
                ).closedMatchCount
        }
        countMatches = count
        return count(filter)
    }
}

/// For a count, the matcher's subsequence test is exact. Skip scoring,
/// sorting, highlights, and row construction, particularly for broad terms.
protocol ClosedTaskMatchEntry {
    var title: TaskPickerTitle { get }
    var combinedField: FuzzyField? { get }
    var blockField: FuzzyField? { get }
    var routeField: FuzzyField? { get }
    var sectionField: FuzzyField? { get }
    var combinedCaretField: FuzzyField? { get }
    var pomodoroField: FuzzyField? { get }
}

extension ClosedTaskMatchEntry {
    // Only Go To searches these two fields.
    var combinedCaretField: FuzzyField? { nil }
    var pomodoroField: FuzzyField? { nil }
}

extension Array where Element: ClosedTaskMatchEntry {
    func closedMatchCount(_ query: FuzzyQuery) -> Int {
        let terms = AgentIDMatcher.terms(query.tokens).map(Array<Character>.init)
        return count { entry in
            terms.allSatisfy { term in
                func matches(_ field: FuzzyField?) -> Bool {
                    guard let field else { return false }
                    return FuzzyMatcher.isSubsequence(term, of: field.folded)
                }
                return entry.title.agentIDs.fields.contains { $0.match(term) != nil }
                    || matches(entry.title.field) || matches(entry.combinedField)
                    || matches(entry.blockField) || matches(entry.routeField)
                    || matches(entry.sectionField) || matches(entry.combinedCaretField)
                    || matches(entry.pomodoroField) || matches(entry.title.agentLabelField)
            }
        }
    }
}
