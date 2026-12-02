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

/// A single CPU worker with one active request and at most one replaceable
/// pending request for each lane. Replaced waiters complete with `nil`, so
/// callers never hang when newer work supersedes their request.
actor CapturePresentationWorker {
    enum Lane: Hashable, Sendable {
        case analysis
        case picker
    }

    static let shared = CapturePresentationWorker()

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
            CaptureParsePresentationResult(
                pickerNeed: CapturePickerNeedRules.resolve(
                    needs: input.needs,
                    itemNeeds: input.itemNeeds,
                    hasTransferSource: input.hasTransferSource,
                    scopes: input.scopes
                )
            )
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
        scopes: [IncompleteParseScope]
    ) -> CapturePickerNeed? {
        let allNeeds = Set(needs).union(itemNeeds.joined())
        func needs(_ need: String) -> Bool {
            allNeeds.contains(need)
        }

        if needs("active_task") { return .activeTask }
        if needs("task_link") { return .taskLink }
        if needs("task_goto") { return .taskGoto }
        if needs("note_goto") { return .noteGoto }
        if needs("merge_in_source") { return .mergeInSource }
        if needs("task_parent") { return .taskParent }
        if needs("task_dependency") { return .dependency }
        if needs("blocked_task") { return .blockedTask }
        if needs("relation_target") || needs("relation_to") || needs("relation_from") {
            return .relationTarget
        }
        if needs("relation_label") { return .relationLabel }
        if needs("task_complete") { return .taskComplete }
        if needs("wikilink_task") { return .wikilinkTask }
        if needs("dependency_target") { return .dependencyTarget }
        if needs("pomodoro_id") { return .pomodoroID }
        if needs("pomodoro_split_type") { return .pomodoroSplitType }
        if needs("pomodoro_merge_dest") { return .pomodoroMergeDestination }
        if needs("block_id"), !hasTransferSource { return .blockID }
        if needs("project_task_move") { return .projectTaskMove }
        if needs("template_row") { return .templateRow }
        if needs("list_item") { return .listItem }
        if needs("section"), !hasTransferSource { return .section }
        if scopes.contains(where: {
            $0.mode == "incomplete" && $0.needs.contains("pomodoro_name")
                && ($0.hasStart || $0.hasPast)
        }) {
            return .pomodoroStart
        }
        return nil
    }
}
