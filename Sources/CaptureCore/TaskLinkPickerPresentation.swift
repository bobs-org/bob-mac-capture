import Foundation

/// Presentation contract for the shared open-task catalog: `:` links the
/// selected task, Go To opens its note without creating a link, and Duplicate
/// copies it into the draft.
public enum TaskLinkPickerMode: Equatable, Sendable {
    case taskLink
    case taskGoto
    case taskDuplicate

    /// True for the two verbs of the Go To card. They show the same rows.
    var isGoto: Bool { self != .taskLink }
}

/// One fetched `task_link` or `task_goto` snapshot in Bob order, with display text and
/// weighted search fields precomputed so every keystroke filters locally.
/// Presents `CapturePickerPresentation` values for the source-agnostic card.
/// Rows are keyed by `"route|ref"` for links and `"note_path|ref"` for Go To
/// and Duplicate (never by `replacement`, which Bob sends as `""` for ID-less
/// tasks). The
/// grouped view follows Bob's order and `group` instead of the `^` buckets.
public struct TaskLinkPickerIndex: Sendable {
    private let entries: [TaskLinkPickerIndexEntry]
    public let mode: TaskLinkPickerMode
    /// True when this Go To snapshot is Bob's closed-only list.
    public let includesClosedTasks: Bool
    /// Bob's `--open-first` omission count for an open snapshot.
    public let omittedClosedTasks: Int?
    /// Cached candidates from the other scope, used only for exact miss counts.
    private let otherScopeCandidates: [CaptureCompletionCandidate]?
    /// Pomodoro line to its 1-based section ordinal (first-appearance order).
    private let pomodoroOrdinals: [Int: Int]

    public init(
        candidates: [CaptureCompletionCandidate],
        mode: TaskLinkPickerMode = .taskLink,
        includesClosedTasks: Bool = false,
        omittedClosedTasks: Int? = nil,
        otherScopeCandidates: [CaptureCompletionCandidate]? = nil
    ) {
        self.mode = mode
        self.includesClosedTasks = includesClosedTasks
        self.omittedClosedTasks = omittedClosedTasks
        self.otherScopeCandidates = otherScopeCandidates
        var seen: Set<String> = []
        var entries: [TaskLinkPickerIndexEntry] = []
        for candidate in candidates {
            let key = Self.key(for: candidate, mode: mode)
            if seen.contains(key) {
                continue
            }
            seen.insert(key)
            entries.append(
                TaskLinkPickerIndexEntry(
                    candidate: candidate,
                    bobIndex: entries.count,
                    mode: mode
                )
            )
        }
        self.entries = entries
        var ordinals: [Int: Int] = [:]
        for entry in entries {
            guard let line = entry.pomodoroLine, ordinals[line] == nil else {
                continue
            }
            ordinals[line] = ordinals.count + 1
        }
        self.pomodoroOrdinals = ordinals
    }

    /// Deduped row key: route plus the stale-safe task ref. ID-less rows
    /// share Bob's empty replacement, so keying on it would collapse them.
    static func key(for candidate: CaptureCompletionCandidate, mode: TaskLinkPickerMode) -> String {
        let locator =
            mode.isGoto
            ? candidate.notePath ?? candidate.route ?? ""
            : candidate.route ?? ""
        return "\(locator)|\(candidate.taskRef ?? "")"
    }

    public var count: Int {
        entries.count
    }

    /// Presents the snapshot for `filter`: grouped sections for an empty
    /// query, one ranked flat section otherwise. The filter may carry the
    /// `:` seed from the draft, which is stripped before matching; a Go To
    /// filter is typed text only, so `/` stays searchable.
    public func presentation(filter: String, at now: Date? = nil) -> CapturePickerPresentation {
        let leadingSigil = mode.isGoto ? "" : ":"
        let query = FuzzyQuery(filter, leadingSigil: leadingSigil)
        let groupedSections = groupedRows(at: query.isEmpty ? now : nil)
        let groupedRowCount = groupedSections.reduce(0) { $0 + $1.rows.count }
        let budget: Int
        if entries.isEmpty {
            budget = 4
        } else {
            budget = min(max(groupedRowCount + groupedSections.count, 4), 11)
        }

        if query.isEmpty {
            let ids = groupedSections.flatMap { $0.rows.map { $0.id } }
            let byID = Dictionary(uniqueKeysWithValues: groupedSections.flatMap { $0.rows }.map { ($0.id, $0) })
            let countText = entries.count == 1 ? "1 task" : "\(entries.count) tasks"
            return CapturePickerPresentation(
                mode: .grouped,
                sections: groupedSections,
                orderedRowIDs: ids,
                rowsByID: byID,
                totalCount: entries.count,
                matchCount: entries.count,
                countText: countText,
                emptyState: entries.isEmpty ? emptyState : nil,
                visibleRowBudget: budget
            )
        }

        let ranked = rank(tokens: query.tokens)
        let rows = ranked.map { scored in
            self.filteredRow(
                for: scored.entry,
                highlights: scored.highlights,
                agent: scored.agent,
                at: now
            )
        }
        let section = CapturePickerSection(
            id: "matches",
            kind: .matches,
            title: "",
            rows: rows
        )
        let ids = rows.map { $0.id }
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        return CapturePickerPresentation(
            mode: .filtered,
            sections: [section],
            orderedRowIDs: ids,
            rowsByID: byID,
            totalCount: entries.count,
            matchCount: rows.count,
            countText: "\(rows.count) of \(entries.count)",
            emptyState: rows.isEmpty ? missEmptyState(query: filter) : nil,
            visibleRowBudget: budget
        )
    }

    private var emptyState: CapturePickerEmptyState {
        if mode.isGoto, includesClosedTasks {
            return .noClosedTasks
        }
        switch mode {
        case .taskLink: return .noOpenTasks
        case .taskGoto: return .noTasksToOpen
        case .taskDuplicate: return .noTasksToDuplicate
        }
    }

    private var emptyNoun: String {
        if mode.isGoto, includesClosedTasks {
            return "closed tasks"
        }
        switch mode {
        case .taskLink: return "open tasks"
        case .taskGoto: return CapturePickerSource.taskGoto.openTaskNoun
        case .taskDuplicate: return CapturePickerSource.taskDuplicate.openTaskNoun
        }
    }

    private func missEmptyState(query filter: String) -> CapturePickerEmptyState {
        guard mode.isGoto else {
            return .noMatches(query: filter, noun: emptyNoun)
        }
        return .closedScopeFilterMiss(
            query: filter,
            includesClosedTasks: includesClosedTasks,
            omittedClosedTasks: omittedClosedTasks,
            otherScopeMatchCount: otherScopeMatchCount(filter: filter),
            openNoun: emptyNoun
        )
    }

    func closedMatchCount(filter: String) -> Int {
        entries.closedMatchCount(FuzzyQuery(filter, leadingSigil: ""))
    }

    private func otherScopeMatchCount(filter: String) -> Int? {
        guard let otherScopeCandidates else {
            return nil
        }
        return TaskLinkPickerIndex(
            candidates: otherScopeCandidates,
            mode: mode,
            includesClosedTasks: !includesClosedTasks
        ).presentation(filter: filter).matchCount
    }

    // MARK: - Grouped view

    private func groupedRows(at now: Date?) -> [CapturePickerSection] {
        if includesClosedTasks {
            return [
                CapturePickerSection(
                    id: "closed",
                    kind: .matches,
                    title: "",
                    rows: entries.map { groupedRow(for: $0, at: now) }
                )
            ]
        }
        var pomodoroOrder: [Int] = []
        var pomodoroRows: [Int: [CapturePickerRow]] = [:]
        var inProgress: [CapturePickerRow] = []
        var next: [CapturePickerRow] = []
        var completed: [CapturePickerRow] = []
        var noteOrder: [String] = []
        var noteRows: [String: [CapturePickerRow]] = [:]
        var noteKinds: [String: String?] = [:]
        for entry in entries {
            switch entry.group {
            case .queued where entry.pomodoroLine != nil:
                let line = entry.pomodoroLine!
                if pomodoroRows[line] == nil {
                    pomodoroOrder.append(line)
                    pomodoroRows[line] = []
                }
                pomodoroRows[line]!.append(groupedRow(for: entry, at: now))
            case .inProgress:
                inProgress.append(groupedRow(for: entry, at: now))
            case .next:
                next.append(groupedRow(for: entry, at: now))
            case .completed where mode.isGoto:
                completed.append(groupedRow(for: entry, at: now))
            case .completed:
                let route = entry.route ?? "Unknown"
                if noteRows[route] == nil {
                    noteOrder.append(route)
                    noteRows[route] = []
                    noteKinds[route] = entry.candidate.noteKind
                }
                noteRows[route]!.append(groupedNoteRow(for: entry, at: now))
            case .queued, .note:
                // A queued row without a Pomodoro line cannot happen per the
                // contract; bucket it with its note rather than dropping it.
                let route = entry.route ?? "Unknown"
                if noteRows[route] == nil {
                    noteOrder.append(route)
                    noteRows[route] = []
                    noteKinds[route] = entry.candidate.noteKind
                }
                noteRows[route]!.append(groupedNoteRow(for: entry, at: now))
            }
        }
        var sections: [CapturePickerSection] = []
        for line in pomodoroOrder {
            let ordinal = pomodoroOrdinals[line] ?? 0
            let pomodoro = entries.first { $0.pomodoroLine == line }?.pomodoro
            let name = pomodoro?.name.flatMap { $0.isEmpty ? nil : $0 }
            sections.append(CapturePickerSection(
                id: "pomodoro-\(line)",
                kind: .pomodoro,
                title: name ?? "Unnamed Pomodoro",
                timeRangeText: pomodoro?.timeRange.map { ActiveTaskPickerIndex.formattedTimeRange($0) },
                ordinal: ordinal,
                isCurrent: pomodoro?.isCurrent ?? false,
                rows: pomodoroRows[line] ?? []
            ))
        }
        if !inProgress.isEmpty {
            sections.append(CapturePickerSection(
                id: "unqueued-in-progress",
                kind: .unqueuedInProgress,
                title: "In Progress",
                rows: inProgress
            ))
        }
        if !next.isEmpty {
            sections.append(CapturePickerSection(
                id: "unqueued-next",
                kind: .unqueuedNext,
                title: "Next",
                rows: next
            ))
        }
        for route in noteOrder {
            sections.append(CapturePickerSection(
                id: "note-\(route)",
                kind: .note,
                title: "\(route).md",
                subtitle: Self.noteKindSubtitle(noteKinds[route] ?? nil),
                rows: noteRows[route] ?? []
            ))
        }
        if !completed.isEmpty {
            sections.append(
                CapturePickerSection(
                    id: "completed",
                    kind: .other,
                    title: "Completed",
                    rows: completed
                ))
        }
        return sections
    }

    private static func noteKindSubtitle(_ noteKind: String?) -> String? {
        switch noteKind {
        case "inbox":
            return "Inbox"
        case "area":
            return "Area"
        case "project":
            return "Project"
        default:
            return nil
        }
    }

    // MARK: - Filtered view

    private struct RankedEntry {
        let entry: TaskLinkPickerIndexEntry
        let score: Int
        let highlights: TaskLinkMatchHighlights
        let agent: AgentMatchTally
    }

    private func rank(tokens: [String]) -> [RankedEntry] {
        let tokens = AgentIDMatcher.terms(tokens)
        var ranked: [RankedEntry] = []
        for entry in entries {
            var total = 0
            var highlights = TaskLinkMatchHighlights()
            var matchesAll = true
            var agent = AgentMatchTally()
            for token in tokens {
                let fieldMatch = entry.bestFieldMatch(for: token)
                if let score = agent.take(
                    token, from: entry.title.agentIDs, against: fieldMatch?.weightedScore)
                {
                    total += score
                } else if let fieldMatch {
                    total += fieldMatch.weightedScore
                    highlights.add(fieldMatch)
                } else {
                    matchesAll = false
                    break
                }
            }
            if matchesAll {
                ranked.append(
                    RankedEntry(entry: entry, score: total, highlights: highlights, agent: agent))
            }
        }
        return ranked.sorted {
            if mode.isGoto, $0.entry.group != $1.entry.group {
                if $0.entry.group == .completed {
                    return false
                }
                if $1.entry.group == .completed {
                    return true
                }
            }
            if $0.agent.strongest != $1.agent.strongest {
                return $0.agent.strongest > $1.agent.strongest
            }
            if $0.score != $1.score {
                return $0.score > $1.score
            }
            return $0.entry.bobIndex < $1.entry.bobIndex
        }
    }

    // MARK: - Rows

    private func groupedRow(
        for entry: TaskLinkPickerIndexEntry,
        at now: Date?
    ) -> CapturePickerRow {
        baseRow(for: entry, depth: 0, chipText: closedChipText(for: entry), at: now)
    }

    private func groupedNoteRow(
        for entry: TaskLinkPickerIndexEntry,
        at now: Date?
    ) -> CapturePickerRow {
        baseRow(
            for: entry,
            depth: entry.candidate.depth ?? 0,
            chipText: closedChipText(for: entry),
            at: now
        )
    }

    private func filteredRow(
        for entry: TaskLinkPickerIndexEntry,
        highlights: TaskLinkMatchHighlights,
        agent: AgentMatchTally,
        at now: Date?
    ) -> CapturePickerRow {
        baseRow(
            for: entry,
            depth: 0,
            chipText: closedChipText(for: entry) ?? chipText(for: entry),
            textMatchRanges: highlights.textRanges,
            routeMatchRanges: highlights.routeRanges,
            blockIDMatchRanges: highlights.blockRanges,
            agent: agent,
            at: now
        )
    }

    private func baseRow(
        for entry: TaskLinkPickerIndexEntry,
        depth: Int,
        chipText: String?,
        textMatchRanges: [Range<Int>] = [],
        routeMatchRanges: [Range<Int>] = [],
        blockIDMatchRanges: [Range<Int>] = [],
        agent tally: AgentMatchTally = AgentMatchTally(),
        at now: Date? = nil
    ) -> CapturePickerRow {
        let marks = entry.title.displayMarks(at: now)
        let agent = entry.title.rowAgent(tally, marks: marks)
        let candidate = entry.candidate
        let pending: CapturePickerPendingBlockID?
        let insertion: String?
        if mode.isGoto {
            pending = nil
            insertion = nil
        } else if candidate.requiresBlockID {
            pending = CapturePickerPendingBlockID(
                route: candidate.route ?? "",
                taskRef: candidate.taskRef ?? "",
                suggestions: candidate.blockIDSuggestions
            )
            insertion = nil
        } else {
            pending = nil
            insertion = candidate.replacement
        }
        return CapturePickerRow(
            id: Self.key(for: candidate, mode: mode),
            bobIndex: entry.bobIndex,
            glyph: .task(entry.status),
            displayText: entry.display.text,
            textSegments: entry.display.segments,
            textMatchRanges: textMatchRanges,
            agent: agent,
            marks: marks,
            route: candidate.route,
            blockID: entry.effectiveBlockID,
            routeMatchRanges: routeMatchRanges,
            blockIDMatchRanges: blockIDMatchRanges,
            chipText: chipText,
            badgeText: nil,
            depth: depth,
            insertion: insertion,
            pendingBlockID: pending,
            scheduledText: candidate.closed == nil
                ? candidate.scheduled.map { Self.formattedScheduledDate($0) }
                : nil,
            pullsForward: mode == .taskLink && candidate.pullsForward,
            taskGotoDestination: destination(for: candidate),
            detail: CapturePickerRowDetail(
                statusText: entry.status.displayName,
                route: candidate.route,
                section: candidate.section,
                summary: pomodoroSummary(for: entry),
                insertionPrefix: "@"
            ),
            accessibilityLabel: accessibilityLabel(for: entry, agent: agent, marks: marks)
        )
    }

    // MARK: - Detail lines

    /// The detail-strip action line for `row`: a Go To destination, a link
    /// insertion, or the Add block ID outcome for an ID-less link row.
    public func actionLine(for row: CapturePickerRow) -> String {
        if mode.isGoto {
            guard let destination = row.taskGotoDestination else {
                return "Task location unavailable"
            }
            return mode == .taskDuplicate
                ? CaptureTaskDuplicate.actionLine : destination.actionLine
        }
        if let insertion = row.insertion {
            return "↩ inserts \(insertion) · ⇧↩ adds = to start it"
        }
        if let pending = row.pendingBlockID {
            if let first = pending.suggestions.first {
                return "↩ adds ^\(first) to \(pending.route).md, then inserts @\(pending.route):\(first)"
            }
            return "↩ names this task, then inserts its link"
        }
        return "↩ names this task, then inserts its link"
    }

    /// The pull-forward line for `row`, or nil when linking retires no
    /// future schedule.
    public func pullForwardLine(for row: CapturePickerRow) -> String? {
        guard row.pullsForward, let scheduled = row.scheduledText else {
            return nil
        }
        return "Scheduled \(scheduled) — linking pulls it forward"
    }

    private func destination(
        for candidate: CaptureCompletionCandidate
    ) -> CaptureTaskGotoDestination? {
        guard mode.isGoto,
              let target = candidate.target, !target.isEmpty,
              let notePath = candidate.notePath, !notePath.isEmpty,
              let line = candidate.line, line > 0,
              let ref = candidate.taskRef
        else {
            return nil
        }
        return CaptureTaskGotoDestination(
            target: target,
            notePath: notePath,
            line: line,
            ref: ref,
            blockID: candidate.blockID
        )
    }

    /// `YYYY-MM-DD` renders as `Oct 3`, with the year appended outside
    /// `currentYear`. Unparseable input is shown raw.
    static func formattedScheduledDate(
        _ raw: String,
        currentYear: Int = Calendar.current.component(.year, from: Date())
    ) -> String {
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let parts = raw.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3,
              parts[0].count == 4,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...12).contains(month),
              (1...31).contains(day)
        else {
            return raw
        }
        let rendered = "\(months[month - 1]) \(day)"
        if year == currentYear {
            return rendered
        }
        return "\(rendered), \(year)"
    }

    private func closedChipText(for entry: TaskLinkPickerIndexEntry) -> String? {
        CaptureClosedTaskBadge.chipText(
            hidden: entry.candidate.hidden,
            archived: CaptureClosedTaskBadge.isArchived(
                notePath: entry.candidate.notePath ?? entry.candidate.route
            ),
            groupIsCompleted: entry.group == .completed,
            status: entry.status,
            closed: entry.candidate.closed
        )
    }

    private func chipText(for entry: TaskLinkPickerIndexEntry) -> String? {
        guard let pomodoro = entry.pomodoro else {
            return nil
        }
        let name = pomodoro.name.flatMap { $0.isEmpty ? nil : $0 }
        if pomodoro.isCurrent {
            let label = "Now · \(name ?? "Unnamed Pomodoro")"
            if let raw = pomodoro.timeRange, !raw.isEmpty {
                return "\(label) \(ActiveTaskPickerIndex.formattedTimeRange(raw))"
            }
            return label
        }
        return name ?? "Planned"
    }

    private func pomodoroSummary(for entry: TaskLinkPickerIndexEntry) -> String {
        guard let pomodoro = entry.pomodoro else {
            return "Not in a Pomodoro"
        }
        let name = pomodoro.name.flatMap { $0.isEmpty ? nil : $0 }
        if pomodoro.isCurrent {
            let label = "Now · \(name ?? "Unnamed Pomodoro")"
            if let raw = pomodoro.timeRange, !raw.isEmpty {
                return "\(label) \(ActiveTaskPickerIndex.formattedTimeRange(raw))"
            }
            return label
        }
        guard let name else {
            return "Queued in an unnamed Pomodoro"
        }
        let ordinal = entry.pomodoroLine.flatMap { pomodoroOrdinals[$0] } ?? 0
        return "Queued in \(name) (#\(ordinal))"
    }

    private func accessibilityLabel(
        for entry: TaskLinkPickerIndexEntry,
        agent: CapturePickerRowAgent?,
        marks: [CaptureTaskMark]
    ) -> String {
        let name = entry.candidate.statusName.flatMap { $0.isEmpty ? nil : $0 }
        let statusText = name ?? entry.status.displayName
        var parts = [statusText] + entry.title.spokenParts(agent, marks: marks)
        if let route = entry.candidate.route, let blockID = entry.effectiveBlockID {
            if entry.candidate.requiresBlockID {
                parts.append("Note \(route), suggested block \(blockID)")
            } else {
                parts.append("Note \(route), block \(blockID)")
            }
        } else if let route = entry.candidate.route {
            parts.append("Note \(route)")
        }
        if let chip = closedChipText(for: entry) {
            parts.append(chip)
        } else if let closed = entry.candidate.closed {
            parts.append("Closed \(Self.formattedScheduledDate(closed))")
        }
        parts.append(pomodoroSummary(for: entry))
        return parts.joined(separator: ". ") + "."
    }
}

// MARK: - Index entries

/// Bob's `group` wire value, in precedence order. A missing or unknown group
/// (including the retired `now` group) falls back to `note` so the row
/// still appears under its note.
private enum TaskLinkGroup: Equatable, Sendable {
    case queued
    case inProgress
    case next
    case note
    case completed

    init(wireValue: String?) {
        switch wireValue {
        case "queued":
            self = .queued
        case "in_progress":
            self = .inProgress
        case "next":
            self = .next
        case "completed":
            self = .completed
        default:
            self = .note
        }
    }
}

/// One deduped candidate with its display text and weighted search fields.
/// Weights: display text 100%, agent ID 90%, `route:block-id` 90%, `route^block-id` 90%,
/// block ID 90%, route 80%, Pomodoro name 70%, section 40%. For ID-less rows
/// the block-ID and combined fields use the first suggestion, so the locator
/// stays searchable.
private final class TaskLinkPickerIndexEntry: Sendable, ClosedTaskMatchEntry {
    let candidate: CaptureCompletionCandidate
    let bobIndex: Int
    let title: TaskPickerTitle
    let display: TaskDisplayText
    let status: CapturePickerTaskStatus
    let group: TaskLinkGroup
    let pomodoro: ActiveTaskPomodoro?
    let pomodoroLine: Int?
    let route: String?
    /// The locator's block ID: Bob's ID, or the first suggestion on ID-less
    /// rows so `route plus suggestion` renders and matches.
    let effectiveBlockID: String?
    let textField: FuzzyField
    let blockField: FuzzyField?
    let combinedField: FuzzyField?
    let combinedCaretField: FuzzyField?
    let combinedRouteLength: Int
    let pomodoroField: FuzzyField?
    let routeField: FuzzyField?
    let sectionField: FuzzyField?

    init(candidate: CaptureCompletionCandidate, bobIndex: Int, mode: TaskLinkPickerMode) {
        self.candidate = candidate
        self.bobIndex = bobIndex
        let title = TaskPickerTitle(
            text: candidate.text ?? candidate.replacement,
            agentIDs: candidate.agentIDs,
            marks: candidate.marks
        )
        self.title = title
        self.display = title.display
        self.status = CapturePickerTaskStatus(
            symbol: candidate.statusSymbol,
            name: candidate.statusName
        )
        self.group = TaskLinkGroup(wireValue: candidate.group)
        self.pomodoro = candidate.pomodoro
        self.pomodoroLine = candidate.pomodoro?.line
        self.route = candidate.route
        if let blockID = candidate.blockID, !blockID.isEmpty {
            self.effectiveBlockID = blockID
        } else if mode.isGoto {
            self.effectiveBlockID = nil
        } else {
            self.effectiveBlockID = candidate.blockIDSuggestions.first
        }
        self.textField = title.field
        if let effectiveBlockID, !effectiveBlockID.isEmpty {
            self.blockField = FuzzyField(effectiveBlockID)
        } else {
            self.blockField = nil
        }
        if let route = candidate.route, !route.isEmpty,
           let effectiveBlockID, !effectiveBlockID.isEmpty
        {
            self.combinedField = FuzzyField("\(route):\(effectiveBlockID)")
            self.combinedCaretField = FuzzyField("\(route)^\(effectiveBlockID)")
            self.combinedRouteLength = route.count
        } else {
            self.combinedField = nil
            self.combinedCaretField = nil
            self.combinedRouteLength = 0
        }
        if let name = candidate.pomodoro?.name, !name.isEmpty {
            self.pomodoroField = FuzzyField(name)
        } else {
            self.pomodoroField = nil
        }
        if let route = candidate.route, !route.isEmpty {
            self.routeField = FuzzyField(route)
        } else {
            self.routeField = nil
        }
        if let section = candidate.section, !section.isEmpty {
            self.sectionField = FuzzyField(section)
        } else {
            self.sectionField = nil
        }
    }

    /// The token's best weighted field match (`score * weight / 100`), or nil
    /// when the token matches no field. Preference order breaks weighted ties
    /// toward highlightable fields (display text first).
    func bestFieldMatch(for token: String) -> TaskLinkFieldMatch? {
        var best: TaskLinkFieldMatch?
        func consider(weight: Int, field: FuzzyField?, target: TaskLinkMatchTarget) {
            guard let field,
                  let match = FuzzyMatcher.matchPreFolded(token: token, in: field)
            else {
                return
            }
            let weighted = match.score * weight / 100
            if best == nil || weighted > best!.weightedScore {
                best = TaskLinkFieldMatch(
                    weightedScore: weighted,
                    target: target,
                    positions: match.positions,
                    combinedRouteLength: combinedRouteLength
                )
            }
        }
        consider(weight: 100, field: textField, target: .text)
        consider(weight: 90, field: combinedField, target: .combined)
        consider(weight: 90, field: combinedCaretField, target: .combinedCaret)
        consider(weight: 90, field: blockField, target: .blockID)
        consider(weight: 80, field: routeField, target: .route)
        consider(weight: 70, field: pomodoroField, target: .pomodoroName)
        consider(weight: 40, field: sectionField, target: .section)
        consider(
            weight: TaskPickerTitle.agentLabelWeight,
            field: title.agentLabelField,
            target: .agentLabel
        )
        return best
    }
}

private enum TaskLinkMatchTarget: Sendable {
    case text
    case combined
    case combinedCaret
    case blockID
    case route
    case pomodoroName
    case section
    case agentLabel
}

private struct TaskLinkFieldMatch: Sendable {
    let weightedScore: Int
    let target: TaskLinkMatchTarget
    let positions: [Int]
    let combinedRouteLength: Int
}

/// Coalesced highlight positions gathered from every token's best field.
/// Section and Pomodoro-name matches raise the rank without highlighting.
private struct TaskLinkMatchHighlights: Sendable {
    var textPositions: [Int] = []
    var routePositions: [Int] = []
    var blockPositions: [Int] = []

    mutating func add(_ match: TaskLinkFieldMatch) {
        switch match.target {
        case .text:
            textPositions += match.positions
        case .combined, .combinedCaret:
            // Both separators occupy one character at the route length, so
            // `route:block-id` and `route^block-id` share the mapping.
            for position in match.positions {
                if position < match.combinedRouteLength {
                    routePositions.append(position)
                } else if position > match.combinedRouteLength {
                    blockPositions.append(position - match.combinedRouteLength - 1)
                }
            }
        case .blockID:
            blockPositions += match.positions
        case .route:
            routePositions += match.positions
        case .pomodoroName, .section, .agentLabel:
            break
        }
    }

    var textRanges: [Range<Int>] {
        Self.coalesced(textPositions)
    }

    var routeRanges: [Range<Int>] {
        Self.coalesced(routePositions)
    }

    var blockRanges: [Range<Int>] {
        Self.coalesced(blockPositions)
    }

    /// Merges sorted unique positions into ranges of consecutive offsets.
    static func coalesced(_ positions: [Int]) -> [Range<Int>] {
        let sorted = Array(Set(positions)).sorted()
        var ranges: [Range<Int>] = []
        var start = 0
        while start < sorted.count {
            var end = start
            while end + 1 < sorted.count, sorted[end + 1] == sorted[end] + 1 {
                end += 1
            }
            ranges.append(sorted[start]..<sorted[end] + 1)
            start = end + 1
        }
        return ranges
    }
}
