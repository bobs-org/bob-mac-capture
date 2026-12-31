import Foundation

/// One relationship row in Bob's `dependency_updates[]` order. The app
/// presents Bob's resolved text, note, status, and direction without parsing
/// the managed Depends-On/Blocks Markdown rows.
public struct CaptureRelationshipRow: Equatable, Sendable {
    public let text: String
    public let accessibilityLabel: String
    /// True for `relation_cancels[]` rows that render Bob's ⊘ message.
    public let usesCancelledTint: Bool
    /// True for `relation_completes[]` rows that render Bob's ✓ message.
    public let usesCompletedTint: Bool
    /// True for stayed dependent rows: muted, never "unblocked".
    public let usesMutedTint: Bool
    /// True when Bob's `target_verdict` is not `accepts`.
    public let usesAmberTint: Bool
    /// True when Bob says this same capture creates the other task: `in_draft`
    /// on a `⛓` or `🪢` edge, `dependent_in_draft` on a `🧱` one. The row then
    /// shows the `draftPillText` pill.
    public let isInDraft: Bool
    /// What the row's relation label means, shown on hover. Nil on every row
    /// without a described label.
    public let labelDescription: String?
    /// Resolved drawable task-title marks in draw order (`relation_completes`).
    public let marks: [CaptureTaskMark]

    public static let draftPillText = "this capture"

    public init(
        text: String,
        accessibilityLabel: String? = nil,
        usesCancelledTint: Bool = false,
        usesCompletedTint: Bool = false,
        usesMutedTint: Bool = false,
        usesAmberTint: Bool = false,
        isInDraft: Bool = false,
        labelDescription: String? = nil,
        marks: [CaptureTaskMark] = []
    ) {
        self.text = text
        let baseLabel =
            accessibilityLabel
            ?? [text, isInDraft ? Self.draftPillText : nil, labelDescription]
            .compactMap { $0 }.joined(separator: ", ")
        self.accessibilityLabel = CaptureTaskMark.spoken(baseLabel, marks: marks, legacyTodo: nil)
        self.labelDescription = labelDescription
        self.usesCancelledTint = usesCancelledTint
        self.usesCompletedTint = usesCompletedTint
        self.usesMutedTint = usesMutedTint
        self.usesAmberTint = usesAmberTint
        self.isInDraft = isInDraft
        self.marks = marks
    }
}

/// The owner summary for an existing-task relationship capture.
public struct CaptureTaskDependencyOwnerHeader: Equatable, Sendable {
    public let text: String
    public let locationText: String
    public let statusText: String

    public var accessibilitySummary: String {
        ["Owner \(text)", locationText, statusText]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}

/// Mac preview and notification copy for the ordered relationship effects
/// returned by Bob. It handles new tasks, sub-bullets, and existing owners
/// with one set of rows; only a `task_dependency` item gets an owner header
/// and relationship-specific notification.
public struct CaptureRelationshipPresentation: Equatable, Sendable {
    public let rows: [CaptureRelationshipRow]
    public let ownerHeader: CaptureTaskDependencyOwnerHeader?
    public let notification: Notification?

    public struct Notification: Equatable, Sendable {
        public let title: String
        public let subtitle: String
        public let body: String

        public init(title: String, subtitle: String, body: String) {
            self.title = title
            self.subtitle = subtitle
            self.body = body
        }
    }

    public init(capture: CaptureCommandSuccess, now: Date? = nil) {
        let owners = ProjectRowOwners(capture: capture)
        let dependencyRows = capture.dependencyUpdates.flatMap {
            Self.rows(for: $0, owners: owners)
        }
        let absorbedRows = capture.absorbedPlainLinks.map { Self.row(for: $0, owners: owners) }
        let relationRows = capture.relationUpdates.flatMap { update -> [CaptureRelationshipRow] in
            let row = Self.row(for: update, capture: capture, owners: owners)
            guard let message = update.closeAfterMessage, !message.isEmpty else {
                return [row]
            }
            return [row, CaptureRelationshipRow(text: message, usesMutedTint: true)]
        }
        let cancelRows = capture.relationCancels.flatMap { Self.rows(for: $0) }
        let completeRows = capture.relationCompletes.flatMap {
            Self.rows(
                for: $0,
                dryRun: capture.dryRun,
                enclosingPullIn: capture.pullIn,
                now: now
            )
        }
        rows = dependencyRows + absorbedRows + relationRows + cancelRows + completeRows
        if Self.isTaskDependency(capture) {
            ownerHeader = Self.ownerHeader(for: capture)
            notification = Self.notification(for: capture)
        } else if !Self.liveRelationUpdates(for: capture).isEmpty {
            ownerHeader = nil
            notification = Self.relationOnlyNotification(for: capture)
        } else {
            ownerHeader = nil
            notification = nil
        }
    }

    /// True when this capture carries any relation writes.
    public static func hasRelations(_ capture: CaptureCommandSuccess) -> Bool {
        !capture.relationUpdates.isEmpty
    }

    /// `· hid "x" from relation suggestions` suffix for captures whose `||`
    /// labels hid vocabulary on commit. One clause per label the capture
    /// actually hid; already-hidden labels write no event and get no clause.
    public static func hideSuffix(for capture: CaptureCommandSuccess) -> String {
        let hides = capture.relationLabelHides.filter {
            $0.action == "hide" && !$0.wasHidden
        }
        guard !hides.isEmpty else {
            return ""
        }
        return " · "
            + hides.map { "hid “\($0.label)” from relation suggestions" }
            .joined(separator: " · ")
    }

    public static func isTaskDependency(_ capture: CaptureCommandSuccess) -> Bool {
        capture.kind.lowercased().replacingOccurrences(of: "-", with: "_") == "task_dependency"
    }

    /// Put the item owner ahead of its relationship targets in the preview
    /// cards. Bob's first-touch order is retained for every other block.
    public static func ownerFirstTaskBlocks(
        for capture: CaptureCommandSuccess,
        blocks: [CaptureTaskBlock]
    ) -> [CaptureTaskBlock] {
        guard !blocks.contains(where: \.hasTransferRole),
            Self.isTaskDependency(capture),
            let blockID = capture.blockID,
            let index = blocks.firstIndex(where: {
                $0.relativeTarget == capture.relativeTarget && $0.blockID == blockID
            }),
            index > 0
        else {
            return blocks
        }
        var ordered = blocks
        let owner = ordered.remove(at: index)
        ordered.insert(owner, at: 0)
        return ordered
    }

    /// Names the task that owns each row of a new project, whose rows can
    /// belong to several tasks, in the wording of Bob's terminal preview.
    /// Every other capture has one owner, so its rows leave the owner out.
    private struct ProjectRowOwners {
        private let blockIDsByTitle: [String: Set<String>]

        init?(capture: CaptureCommandSuccess) {
            guard capture.projectNote != nil else {
                return nil
            }
            let owners =
                capture.dependencyUpdates.compactMap(Self.owner)
                + capture.relationUpdates.map(Self.owner)
            blockIDsByTitle = owners.reduce(into: [:]) { ids, owner in
                ids[owner.title, default: []].insert(owner.blockID)
            }
        }

        /// The quoted title, with the block ID when two owners share the title.
        func name(title: String, blockID: String) -> String {
            let isShared = (blockIDsByTitle[title]?.count ?? 0) > 1
            return isShared ? "“\(title)” ^\(blockID)" : "“\(title)”"
        }

        func name(_ update: DependencyUpdateSummary) -> String? {
            Self.owner(update).map { name(title: $0.title, blockID: $0.blockID) }
        }

        func name(_ update: CaptureRelationUpdate) -> String {
            let owner = Self.owner(update)
            return name(title: owner.title, blockID: owner.blockID)
        }

        /// The task whose `&` or `*` wrote this update.
        private static func owner(
            _ update: DependencyUpdateSummary
        ) -> (title: String, blockID: String)? {
            if update.role == "blocked_task" {
                return update.prerequisites.first.map { ($0.text, $0.blockID) }
            }
            return (update.dependentText, update.dependentBlockID ?? "")
        }

        /// The task whose `~` or `~~` wrote this update.
        private static func owner(
            _ update: CaptureRelationUpdate
        ) -> (title: String, blockID: String) {
            let owner = update.direction == "from" ? update.target : update.source
            return (owner.text, owner.blockID)
        }
    }

    private static func rows(
        for update: DependencyUpdateSummary,
        owners: ProjectRowOwners?
    ) -> [CaptureRelationshipRow] {
        let subject = owners?.name(update).map { "\($0) " } ?? ""
        if update.role == "blocked_task" {
            guard !update.dependentText.isEmpty else {
                return []
            }
            let verb = update.added == 0 ? "already blocks" : "blocks"
            let previous = statusName(update.previousStatus, name: update.previousStatusName)
            let current = statusName(update.dependentStatus, name: update.dependentStatusName)
            let transition = update.statusChanged && !previous.isEmpty && !current.isEmpty
                ? "\(previous) → \(current)"
                : current
            var parts = ["🧱 \(subject)\(verb)", update.dependentText]
            let location = locationText(note: update.dependentNote, blockID: update.dependentBlockID)
            if !location.isEmpty {
                parts.append(location)
            }
            if !transition.isEmpty {
                parts.append(transition)
            }
            if update.blockedResidents > 0 {
                let noun = update.blockedResidents == 1 ? "task" : "tasks"
                parts.append("blocks \(update.blockedResidents) project \(noun)")
            }
            // `in_draft` on the prerequisite describes this item, not the
            // blocked task that the row names.
            return [
                CaptureRelationshipRow(
                    text: parts.joined(separator: " · "),
                    isInDraft: update.dependentInDraft
                )
            ]
        }

        return update.prerequisites.map { prerequisite in
            let already = prerequisite.alreadyPresent ?? (update.added == 0)
            let verb = already ? "already depends on" : "depends on"
            var parts = ["⛓ \(subject)\(verb)", prerequisite.text]
            let location = locationText(note: prerequisite.note, blockID: prerequisite.blockID)
            if !location.isEmpty {
                parts.append(location)
            }
            let current = statusName(prerequisite.statusSymbol, name: prerequisite.statusName)
            let previous = statusName(
                prerequisite.previousStatus,
                name: prerequisite.previousStatusName
            )
            let transition =
                prerequisite.previousStatus != nil && !previous.isEmpty && !current.isEmpty
                ? "\(previous) → \(current)"
                : current
            if !transition.isEmpty {
                parts.append(transition)
            }
            return CaptureRelationshipRow(
                text: parts.joined(separator: " · "),
                isInDraft: prerequisite.inDraft
            )
        }
    }

    /// One 🪢 preview row for a relation edge. Relations never render red,
    /// consumption, or status arrows: only the quoted text, the label, the
    /// locator, and the archived live-only suffix. A subsumed plain link
    /// renders the dependency tie instead of an already-linked row.
    private static func row(
        for update: CaptureRelationUpdate,
        capture: CaptureCommandSuccess,
        owners: ProjectRowOwners?
    ) -> CaptureRelationshipRow {
        let isFrom = update.direction == "from"
        let endpoint = isFrom ? update.source : update.target
        let quoted = "“\(endpoint.text)”"
        let label = (update.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let labelSuffix = label.isEmpty ? "" : " · \(label)"
        let locator = locationText(note: endpoint.path, blockID: endpoint.blockID.isEmpty ? nil : endpoint.blockID)
        let locatorSuffix = locator.isEmpty ? "" : "   \(locator)"
        let archived = isArchived(update: update, capture: capture)
        let archivedSuffix = archived ? " · archived: LINKED FROM shows live only" : ""
        // With an owner, the source comes first: it is the task that holds the
        // link. `alone` is the phrase without one.
        let owner = owners?.name(update)
        func phrase(_ verb: String, alone: String) -> String {
            guard let owner else {
                return alone
            }
            return isFrom ? "\(quoted) \(verb) \(owner)" : "\(owner) \(verb) \(quoted)"
        }
        if update.subsumedBy != nil {
            let tie = phrase(
                "already tied by a dependency", alone: "Already tied by a dependency \(quoted)")
            return CaptureRelationshipRow(
                text: "🪢 \(tie)\(locatorSuffix)\(archivedSuffix)",
                isInDraft: update.inDraft
            )
        }
        let link: String
        switch update.action {
        case "relabeled":
            link = phrase("relabeled", alone: "relabeled \(quoted)")
        case "unchanged":
            link = phrase("already linked", alone: "already linked \(quoted)")
        default:
            link =
                isFrom
                ? phrase("now links to", alone: "\(quoted) now links here")
                : phrase("links to", alone: "links to \(quoted)")
        }
        return CaptureRelationshipRow(
            text: "🪢 \(link)\(labelSuffix)\(locatorSuffix)\(archivedSuffix)",
            isInDraft: update.inDraft,
            labelDescription: label.isEmpty ? nil : update.labelDescription
        )
    }

    /// One 🪢 preview row for a plain link a dependency absorbed, rendered
    /// under its ⛓ / 🧱 row. Bob reports the removed pair's target side.
    private static func row(
        for absorbed: CaptureAbsorbedPlainLink,
        owners: ProjectRowOwners?
    ) -> CaptureRelationshipRow {
        let quoted = "“\(absorbed.target.text)”"
        let locator = locationText(
            note: absorbed.target.path,
            blockID: absorbed.target.blockID.isEmpty ? nil : absorbed.target.blockID
        )
        let locatorSuffix = locator.isEmpty ? "" : "   \(locator)"
        let source = absorbed.source
        let verb =
            owners.map { "\($0.name(title: source.text, blockID: source.blockID)) replaced" }
            ?? "Replaced"
        return CaptureRelationshipRow(text: "🪢 \(verb) the link to \(quoted)\(locatorSuffix)")
    }

    /// One ⊘ preview row per cancelled (or already-closed) source, using
    /// Bob's authored `message`, then Bob's dependents summary, moved, and
    /// stayed rows. Swift never restates the verdict.
    private static func rows(for cancel: CaptureRelationCancel) -> [CaptureRelationshipRow] {
        let text = cancel.message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return dependentRows(for: cancel.dependents, parentMessage: "", tint: .cancel)
        }
        return [CaptureRelationshipRow(text: text, usesCancelledTint: true)]
            + dependentRows(for: cancel.dependents, parentMessage: text, tint: .cancel)
    }

    /// One ✓ preview row per completed source, using Bob's authored
    /// `message`, followed by the same transition, ledger, and unblocked
    /// rows `!` would print for that source. Swift never restates the
    /// verdict. Already-closed sources serialize away, so every row here
    /// completed.
    private static func rows(
        for complete: CaptureRelationComplete,
        dryRun: Bool,
        enclosingPullIn: CapturePullIn? = nil,
        now: Date? = nil
    ) -> [CaptureRelationshipRow] {
        let text = complete.message.trimmingCharacters(in: .whitespacesAndNewlines)
        var rows: [CaptureRelationshipRow] = []
        if !text.isEmpty {
            rows.append(CaptureRelationshipRow(text: text, usesCompletedTint: true))
        }
        rows.append(
            contentsOf: dependentRows(
                for: complete.dependents,
                parentMessage: text,
                tint: .complete
            )
        )
        guard !text.isEmpty else {
            return rows
        }
        guard
            let detail = CaptureRelationCompletePresentation.detailPresentation(
                complete: complete,
                dryRun: dryRun,
                enclosingPullIn: enclosingPullIn,
                now: now
            )
        else {
            return rows
        }
        rows.append(
            CaptureRelationshipRow(
                text: detail.transitionText,
                usesCompletedTint: true,
                marks: detail.marks
            )
        )
        for row in detail.subtaskRows {
            rows.append(
                CaptureRelationshipRow(
                    text: "closes \(row.transitionText) \(row.locatorText)",
                    usesCompletedTint: true,
                    marks: row.marks
                )
            )
        }
        for row in detail.leftOpenRows {
            rows.append(
                CaptureRelationshipRow(
                    text: "\(row.displayText) \(row.locatorText)",
                    usesCompletedTint: true,
                    marks: row.marks
                )
            )
        }
        if let ledgerText = detail.ledgerText {
            rows.append(CaptureRelationshipRow(text: ledgerText, usesCompletedTint: true))
        }
        for row in detail.unblockedRows {
            var detailText = "unblocks \(row.transitionText) \(row.locatorText)"
            if let destination = row.destinationText {
                detailText += " \(destination)"
            }
            if let caption = row.captionText {
                detailText += " · \(caption)"
            }
            rows.append(
                CaptureRelationshipRow(
                    text: detailText,
                    usesCompletedTint: true,
                    marks: row.marks
                )
            )
        }
        for row in detail.stillBlockedRows {
            rows.append(
                CaptureRelationshipRow(
                    text: "still blocked \(row.text) \(row.locatorText) · \(row.captionText)",
                    usesCompletedTint: true,
                    marks: row.marks
                )
            )
        }
        return rows
    }

    private enum DependentRowTint {
        case cancel
        case complete
    }

    /// Bob-authored dependents copy: summary, then each moved and stayed
    /// message. Stayed rows are muted; a non-`accepts` target verdict is amber.
    /// Skip a summary that Bob already appended to the ⊘/✓ message.
    private static func dependentRows(
        for dependents: CaptureRelationDependents?,
        parentMessage: String,
        tint: DependentRowTint
    ) -> [CaptureRelationshipRow] {
        guard let dependents else {
            return []
        }
        var rows: [CaptureRelationshipRow] = []
        let summary = dependents.message.trimmingCharacters(in: .whitespacesAndNewlines)
        let alreadyShown = !summary.isEmpty && parentMessage.contains(summary)
        if !summary.isEmpty, !alreadyShown {
            let amber = !dependents.targetVerdict.isEmpty && dependents.targetVerdict != "accepts"
            rows.append(
                CaptureRelationshipRow(
                    text: summary,
                    usesCancelledTint: !amber && tint == .cancel,
                    usesCompletedTint: !amber && tint == .complete,
                    usesAmberTint: amber
                )
            )
        }
        for moved in dependents.moved {
            let text = moved.message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                continue
            }
            rows.append(
                CaptureRelationshipRow(
                    text: text,
                    usesCancelledTint: tint == .cancel,
                    usesCompletedTint: tint == .complete
                )
            )
        }
        for stayed in dependents.stayed {
            let text = stayed.message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                continue
            }
            rows.append(CaptureRelationshipRow(text: text, usesMutedTint: true))
        }
        return rows
    }

    private static func isArchived(
        update: CaptureRelationUpdate,
        capture: CaptureCommandSuccess
    ) -> Bool {
        if update.target.archived == true || update.source.archived == true {
            return true
        }
        let ids = [update.target.blockID, update.source.blockID].filter { !$0.isEmpty }
        return capture.mirrorSkipped.contains { skipped in
            skipped.reason == "archived_target" && ids.contains(skipped.blockID)
        }
    }

    private static func ownerHeader(
        for capture: CaptureCommandSuccess
    ) -> CaptureTaskDependencyOwnerHeader {
        let ownerBlock = capture.taskBlocks.first(where: {
            $0.relativeTarget == capture.relativeTarget && $0.blockID == capture.blockID
        })
        let text = nonempty(capture.text) ?? nonempty(ownerBlock?.text) ?? "Task"
        let blockID = capture.blockID ?? ownerBlock?.blockID
        let location = locationText(note: capture.relativeTarget, blockID: blockID)
        let current = statusName(capture.statusSymbol, name: capture.statusName)
        let previous = statusName(capture.previousStatusSymbol, name: capture.previousStatusName)
        let status = (capture.statusChanged ?? false) && !previous.isEmpty && !current.isEmpty
            ? "\(previous) → \(current)"
            : current
        return CaptureTaskDependencyOwnerHeader(
            text: text,
            locationText: location,
            statusText: status
        )
    }

    /// Relation edges that wrote something: a subsumed plain `~` / `~~`
    /// added nothing because a dependency already ties the pair, so it
    /// renders a tie row but counts as no link in notifications.
    private static func liveRelationUpdates(
        for capture: CaptureCommandSuccess
    ) -> [CaptureRelationUpdate] {
        capture.relationUpdates.filter { $0.subsumedBy == nil }
    }

    private static func notification(for capture: CaptureCommandSuccess) -> Notification? {
        let dependentUpdates = capture.dependencyUpdates.filter { $0.role != "blocked_task" }
        let blockedUpdates = capture.dependencyUpdates.filter { $0.role == "blocked_task" }
        let dependencyCount = dependentUpdates.reduce(0) { $0 + $1.prerequisites.count }
        let blockedCount = blockedUpdates.count
        let relationCount = liveRelationUpdates(for: capture).count
        guard dependencyCount + blockedCount + relationCount > 0 else {
            return nil
        }

        let owner = nonempty(capture.text)
            ?? capture.taskBlocks.first(where: {
                $0.relativeTarget == capture.relativeTarget && $0.blockID == capture.blockID
            }).flatMap { nonempty($0.text) }
            ?? "Task"
        let title: String
        if dependencyCount == 0 && blockedCount == 0 {
            title = relationTitle(owner: owner, capture: capture)
        } else if relationCount == 0 {
            if dependencyCount > 0 && blockedCount > 0 {
                title = "\(owner) · depends on \(dependencyCount) · blocks \(blockedCount)"
            } else if dependencyCount > 0 {
                if dependencyCount == 1,
                    let target = dependentUpdates.flatMap(\.prerequisites).first?.text,
                    !target.isEmpty
                {
                    title = "⛓ \(owner) now depends on \(target)"
                } else {
                    title = "\(owner) now depends on \(dependencyCount) tasks"
                }
            } else if blockedCount == 1,
                let target = blockedUpdates.first?.dependentText,
                !target.isEmpty
            {
                title = "🧱 \(owner) now blocks \(target)"
            } else {
                title = "\(owner) now blocks \(blockedCount) tasks"
            }
        } else {
            var parts: [String] = []
            if dependencyCount > 0 {
                parts.append("depends on \(dependencyCount)")
            }
            if blockedCount > 0 {
                parts.append("blocks \(blockedCount)")
            }
            parts.append("links \(relationCount)")
            title = "\(owner) · \(parts.joined(separator: " · "))"
        }

        let body = capture.consumedLinks
            .map { $0.previewText(dryRun: capture.dryRun) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return Notification(
            title: title + Self.hideSuffix(for: capture),
            subtitle: capture.routeLabel.isEmpty ? capture.relativeTarget : capture.routeLabel,
            body: body
        )
    }

    /// Notification for a new-task relation capture (`kind == "task"` with
    /// `relation_updates[]` and no `task_dependency` owner). Relations count
    /// separately from dependencies and blocks; a mixed `&` + `~` new task
    /// names both counts.
    private static func relationOnlyNotification(for capture: CaptureCommandSuccess) -> Notification? {
        let liveUpdates = liveRelationUpdates(for: capture)
        guard !liveUpdates.isEmpty else {
            return nil
        }
        let owner = nonempty(capture.text) ?? "Task"
        let dependencyCount = capture.dependencyUpdates.reduce(0) { $0 + $1.prerequisites.count }
        let title: String
        if dependencyCount > 0 {
            title = "\(owner) · depends on \(dependencyCount) · links \(liveUpdates.count)"
        } else {
            title = relationTitle(owner: owner, capture: capture)
        }
        return Notification(
            title: title + Self.hideSuffix(for: capture),
            subtitle: capture.routeLabel.isEmpty ? capture.relativeTarget : capture.routeLabel,
            body: ""
        )
    }

    private static func relationTitle(owner: String, capture: CaptureCommandSuccess) -> String {
        let updates = liveRelationUpdates(for: capture)
        if updates.count == 1, let update = updates.first {
            let isFrom = update.direction == "from"
            let other = isFrom ? update.source.text : update.target.text
            if other.isEmpty {
                return "🪢 \(owner) · links 1"
            }
            if isFrom {
                return "🪢 “\(other)” now links here"
            }
            return "🪢 \(owner) now links to “\(other)”"
        }
        return "🪢 \(owner) · links \(updates.count)"
    }

    private static func statusName(_ symbol: String?, name: String?) -> String {
        let resolvedName = name ?? ""
        if !resolvedName.isEmpty, resolvedName != "Unknown" {
            return resolvedName
        }
        if let symbol, !symbol.isEmpty {
            return symbol == " " ? "Todo" : symbol
        }
        return resolvedName == "Unknown" ? "" : resolvedName
    }

    private static func locationText(note: String, blockID: String?) -> String {
        guard !note.isEmpty else {
            return ""
        }
        guard let blockID, !blockID.isEmpty else {
            return note
        }
        return "\(note) ^\(blockID)"
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else {
            return nil
        }
        return value
    }
}
