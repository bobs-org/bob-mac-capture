import CaptureCore
import Foundation

/// Result of the pure picker preparation step. The built index is retained
/// for subsequent local filter requests; the presentation is published only
/// after the coordinator revalidates its captured revisions.
struct PreparedCapturePicker: Sendable {
    let index: CapturePickerIndex
    let presentation: CapturePickerPresentation
}

struct CaptureParsePresentationInput: Sendable {
    let needs: [String]
    let itemNeeds: [[String]]
    let hasTransferSource: Bool
    let scopes: [IncompleteParseScope]
    var grammar: Int?

    var pickerNeed: CapturePickerNeed? {
        CapturePickerNeedRules.resolve(
            needs: needs,
            itemNeeds: itemNeeds,
            hasTransferSource: hasTransferSource,
            scopes: scopes,
            grammar: grammar
        )
    }
}

struct IncompleteParseScope: Sendable {
    let mode: String
    let needs: [String]
    let hasStart: Bool
    let hasPast: Bool
}

struct CaptureParsePresentationResult: Sendable {
    let pickerNeed: CapturePickerNeed?
}

struct PlaceMenuScope: Equatable, Sendable {
    let context: String?
    let kind: String
    let destination: String
    let fieldStart: Int
}

struct PlaceMenuCandidateKey: Equatable, Sendable {
    let group: String?
    let title: String
    let kind: String?
}

struct InlineCompletionPreparationInput: Sendable {
    let response: CaptureCompletionResponse
    let query: String
    let retainedKey: PlaceMenuCandidateKey?
    let oldScope: PlaceMenuScope?
    let placeMenuSelectionWasExplicit: Bool
    let temporarilyHiddenThemeKey: String?
    let today: String
    /// Set for Bob's `sase_machine` menu only.
    var machineContext: SaseMachineMenuContext? = nil
}

struct PreparedInlineCompletion: Sendable {
    let selectedIndex: Int?
    let placeMenuSelectionWasExplicit: Bool
    let placeMenu: CapturePlaceMenuPresentation?
    let taskTypeMenu: CaptureTaskTypeMenuPresentation?
    let directiveHeaderCount: Int
    let placeMenuRowCount: Int
    let placeMenuGroupHeaderCount: Int
    let placeMenuShowsEmptyHint: Bool
}

/// A single CPU worker with one active request and at most one replaceable
/// pending request for each lane. Replaced waiters complete with `nil`, so
/// callers never hang when newer work supersedes their request.
actor CapturePresentationWorker {
    enum Lane: Hashable, Sendable {
        case analysis
        case picker
        case completion
    }

    private struct Job: Sendable {
        let lane: Lane
        let revision: UInt64
        let run: @Sendable () async -> Void
        let cancel: @Sendable () -> Void
    }

    private var pending: [Lane: Job] = [:]
    private var order: [Lane] = []
    private var active: Lane?
    private var testPreparationHook: (@Sendable () async -> Void)?
    private var submittedCount = 0

    func preparePicker(
        request: CapturePickerIndexRequest,
        filter: String,
        revision: UInt64 = 0
    ) async -> PreparedCapturePicker? {
        await preparePicker(
            makeIndex: { request.makeIndex() },
            filter: filter,
            revision: revision
        )
    }

    func preparePicker(
        makeIndex: @escaping @Sendable () -> CapturePickerIndex,
        filter: String,
        revision: UInt64 = 0
    ) async -> PreparedCapturePicker? {
        await submit(lane: .picker, revision: revision) {
            let token = CaptureSignpost.begin(CaptureSignpost.pickerIndex)
            defer { CaptureSignpost.end(token) }
            let index = makeIndex()
            return PreparedCapturePicker(
                index: index,
                presentation: index.presentation(filter: filter)
            )
        }
    }

    func preparePicker(
        index: CapturePickerIndex,
        filter: String,
        revision: UInt64 = 0
    ) async -> PreparedCapturePicker? {
        await submit(lane: .picker, revision: revision) {
            let token = CaptureSignpost.begin(CaptureSignpost.pickerIndex)
            defer { CaptureSignpost.end(token) }
            return PreparedCapturePicker(
                index: index,
                presentation: index.presentation(filter: filter)
            )
        }
    }

    func prepareParse(
        input: CaptureParsePresentationInput,
        revision: UInt64 = 0
    ) async -> CaptureParsePresentationResult? {
        await submit(lane: .analysis, revision: revision) {
            CaptureParsePresentationResult(pickerNeed: input.pickerNeed)
        }
    }

    func prepareInlineCompletion(
        input: InlineCompletionPreparationInput,
        revision: UInt64 = 0
    ) async -> PreparedInlineCompletion? {
        await submit(lane: .completion, revision: revision) {
            let token = CaptureSignpost.begin(CaptureSignpost.completionPrepare)
            defer { CaptureSignpost.end(token) }
            return CaptureInlineCompletionRules.prepare(input)
        }
    }

    func cancelPending(_ lane: Lane, before revision: UInt64) {
        guard let job = pending[lane], job.revision < revision else {
            return
        }
        pending.removeValue(forKey: lane)
        order.removeAll { $0 == lane }
        job.cancel()
    }

    func cancelPendingWork(before revision: UInt64) {
        cancelPending(.analysis, before: revision)
        cancelPending(.picker, before: revision)
        cancelPending(.completion, before: revision)
    }

    /// Test seam for a bounded async barrier. Production leaves it nil.
    func setTestPreparationHook(_ hook: (@Sendable () async -> Void)?) {
        testPreparationHook = hook
    }

    var pendingLanesForTests: Set<Lane> {
        Set(pending.keys)
    }

    var submittedCountForTests: Int {
        submittedCount
    }

    var isIdleForTests: Bool {
        active == nil && pending.isEmpty
    }

    private func submit<Value: Sendable>(
        lane: Lane,
        revision: UInt64,
        operation: @escaping @Sendable () -> Value
    ) async -> Value? {
        await withCheckedContinuation { continuation in
            submittedCount += 1
            let hook = testPreparationHook
            let job = Job(
                lane: lane,
                revision: revision,
                run: {
                    await hook?()
                    continuation.resume(returning: operation())
                },
                cancel: {
                    continuation.resume(returning: nil)
                }
            )
            if let old = pending.updateValue(job, forKey: lane) {
                old.cancel()
            } else {
                order.append(lane)
            }
            startNextIfIdle()
        }
    }

    private func startNextIfIdle() {
        guard active == nil, !order.isEmpty else {
            return
        }
        let lane = order.removeFirst()
        guard let job = pending.removeValue(forKey: lane) else {
            startNextIfIdle()
            return
        }
        active = lane
        Task.detached { [weak self] in
            await job.run()
            await self?.finished(lane)
        }
    }

    private func finished(_ lane: Lane) {
        guard active == lane else {
            return
        }
        active = nil
        startNextIfIdle()
    }
}

/// Pure priority selection extracted from the main-actor coordinator. The
/// response snapshot is deliberately limited to the need arrays Bob supplied.
enum CapturePickerNeedRules {
    static func resolve(
        needs: [String],
        itemNeeds: [[String]],
        hasTransferSource: Bool,
        scopes: [IncompleteParseScope],
        grammar: Int? = nil
    ) -> CapturePickerNeed? {
        let allNeeds = Set(needs).union(itemNeeds.joined())
        func hasNeed(_ need: String) -> Bool {
            allNeeds.contains(need)
        }

        if hasNeed("active_task") { return .activeTask }
        if hasNeed("task_link") { return .taskLink }
        if hasNeed("task_goto") { return .taskGoto }
        if hasNeed("note_goto") { return .noteGoto }
        if hasNeed("merge_in_source") { return .mergeInSource }
        if hasNeed("task_parent") { return .taskParent }
        if hasNeed("task_dependency") { return .dependency }
        if hasNeed("blocked_task") { return .blockedTask }
        if hasNeed("relation_target") || hasNeed("relation_to") || hasNeed("relation_from") {
            return .relationTarget
        }
        if hasNeed("relation_label") { return .relationLabel }
        if hasNeed("task_complete") { return .taskComplete }
        if hasNeed("wikilink_task") { return .wikilinkTask }
        if hasNeed("dependency_target") { return .dependencyTarget }
        if hasNeed("pomodoro_id") { return .pomodoroID }
        if hasNeed("pomodoro_split_type") { return .pomodoroSplitType }
        if hasNeed("pomodoro_merge_dest") { return .pomodoroMergeDestination }
        if hasNeed("block_id"), !hasTransferSource { return .blockID }
        if hasNeed("project_task_move") { return .projectTaskMove }
        if hasNeed("template_row") { return .templateRow }
        if hasNeed("list_item") { return .listItem }
        if hasNeed("section"), !hasTransferSource { return .section }
        if scopes.contains(where: {
            $0.mode == "incomplete" && $0.needs.contains("pomodoro_name")
                && ($0.hasStart || $0.hasPast)
        }) {
            return .pomodoroStart
        }
        if CaptureGrammarGate.supportsSaseBlocks(grammar) {
            if hasNeed("sase_payload") { return .sasePayload }
            if hasNeed("sase_block_close") { return .saseBlockClose }
        }
        if hasNeed("notebook_note") { return .notebookNote }
        return nil
    }
}

/// Pure candidate grouping, place/type-menu construction, and initial
/// selection. The coordinator publishes the result after revalidating
/// generation, draft, caret, and Bob identity.
enum CaptureInlineCompletionRules {
    static func prepare(_ input: InlineCompletionPreparationInput) -> PreparedInlineCompletion {
        let response = input.response
        let newScope = placeMenuScope(response)
        let selectedIndex: Int?
        let explicit: Bool
        if let retainedKey = input.retainedKey,
           input.oldScope == newScope,
           newScope != nil,
           let preserved = response.candidates.firstIndex(where: { candidate in
               !CaptureCompletionMenu.isDisabled(candidate)
                   && placeMenuCandidateKey(candidate) == retainedKey
           })
        {
            selectedIndex = preserved
            explicit = true
        } else if response.placeMenu?.kind == "notebook_section" {
            selectedIndex = notebookPlaceMenuInitialIndex(response)
            explicit = false
        } else if let machine = input.machineContext, machine.storedRecipe != .absent,
            input.query.isEmpty
        {
            // Return on a preselected default would move a stored recipe to
            // that machine. Naming one here takes an explicit choice.
            selectedIndex = nil
            explicit = false
        } else {
            selectedIndex = CaptureCompletionMenu.initialSelectedIndex(
                for: response,
                queryIsEmpty: input.query.isEmpty
            )
            explicit = false
        }

        let placeMenu: CapturePlaceMenuPresentation?
        if response.placeMenu != nil || response.context == "drawer" {
            placeMenu = CapturePlaceMenuPresentation(
                response: response,
                selectedIndex: selectedIndex,
                query: input.query,
                machineContext: input.machineContext
            )
        } else {
            placeMenu = nil
        }

        let taskTypeMenu: CaptureTaskTypeMenuPresentation?
        if response.context == "task_type" {
            taskTypeMenu = CaptureTaskTypeMenuPresentation(
                response: response,
                selectedIndex: selectedIndex,
                temporarilyHiddenThemeKey: input.temporarilyHiddenThemeKey,
                today: input.today
            )
        } else {
            taskTypeMenu = nil
        }

        return PreparedInlineCompletion(
            selectedIndex: selectedIndex,
            placeMenuSelectionWasExplicit: explicit,
            placeMenu: placeMenu,
            taskTypeMenu: taskTypeMenu,
            directiveHeaderCount: directiveHeaderCount(response),
            placeMenuRowCount: placeMenu?.rows.count ?? 0,
            placeMenuGroupHeaderCount: placeMenu?.groups.filter { $0.title != nil }.count ?? 0,
            placeMenuShowsEmptyHint: placeMenu?.emptyHint?.isEmpty == false
        )
    }

    static func placeMenuScope(_ response: CaptureCompletionResponse) -> PlaceMenuScope? {
        guard response.placeMenu != nil || response.context == "drawer" else {
            return nil
        }
        let destination: String
        if let menu = response.placeMenu {
            destination = [menu.caption, menu.title, response.target?.route ?? ""]
                .joined(separator: "\u{1f}")
        } else {
            destination = [
                response.target?.route ?? "",
                response.target?.blockID ?? "",
            ].joined(separator: "\u{1f}")
        }
        return PlaceMenuScope(
            context: response.context,
            kind: response.placeMenu?.kind ?? "drawer",
            destination: destination,
            fieldStart: response.replacement.start
        )
    }

    static func placeMenuCandidateKey(
        _ candidate: CaptureCompletionCandidate
    ) -> PlaceMenuCandidateKey {
        PlaceMenuCandidateKey(
            group: candidate.group,
            title: candidate.title ?? candidate.replacement,
            kind: candidate.kind
        )
    }

    static func notebookPlaceMenuInitialIndex(
        _ response: CaptureCompletionResponse
    ) -> Int? {
        guard !response.opensWithoutSelection else {
            return nil
        }
        let enabled = response.candidates.enumerated().filter {
            !CaptureCompletionMenu.isDisabled($0.element)
        }
        if let ordinary = enabled.first(where: {
            $0.element.group != "new" && $0.element.kind != "create" && !$0.element.creates
        }) {
            return ordinary.offset
        }
        return enabled.first(where: {
            $0.element.group == "new" || $0.element.kind == "create" || $0.element.creates
        })?.offset
    }

    static func directiveHeaderCount(_ response: CaptureCompletionResponse) -> Int {
        guard response.context == "directive" else {
            return 0
        }
        var count = 0
        var previous: String?
        for candidate in response.candidates {
            if CaptureDirectiveMenuPresentation.sectionTitle(
                group: candidate.group,
                previousGroup: previous
            ) != nil {
                count += 1
            }
            previous = candidate.group
        }
        return count
    }
}
