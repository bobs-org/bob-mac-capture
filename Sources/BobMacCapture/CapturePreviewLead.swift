import CaptureCore
import Foundation
import os

/// The dry run that one reading of a draft asks for.
struct CaptureLivePreviewPlan: Equatable, Sendable {
    /// What Bob previews: the draft, less a separator that still dangles.
    let draft: String
    let pendingSeparator: String?
    let pendingAction: String?
    /// Only a live `%c` span on a compatible grammar reads the clipboard. A bare
    /// `%`, an escaped or literal `%c`, saved clips, and a missing or lower
    /// grammar all keep `--no-clip`.
    let readsClipboard: Bool

    /// Nil while a picker or a caret Go To owns the draft: the draft is
    /// unfinished, and its dry run could only fail.
    init?(parse: CaptureParseResponse, draft: String, need: CapturePickerNeed?) {
        guard need == nil || need == .mergeInSource,
            !(parse.mode == "task_goto" && parse.goto != nil)
        else { return nil }
        // A dangling `,`/`!` is an editing state, not a mistake: preview the
        // trimmed draft instead of the doomed real one.
        let pending =
            need == nil ? CapturePanelModel.closePendingTrim(in: parse, draft: draft) : nil
        self.draft = pending?.trimmed ?? draft
        pendingSeparator = pending?.separator
        pendingAction = pending?.action
        readsClipboard = CaptureGrammarGate.isCompatible(parse.grammar) && parse.readsLiveClipboard
    }
}

/// One key's live preview, asked for as soon as Bob has read the draft, while
/// the main thread still draws the key. The coordinator uses the answer only
/// where it would have sent this same request, so its own checks still decide
/// what reaches the screen.
final class CapturePreviewLead: Sendable {
    private let client: BobProcessClient
    private let seed: String
    private let state = OSAllocatedUnfairLock(initialState: State())

    private struct State {
        var isCancelled = false
        var plan: CaptureLivePreviewPlan?
        var task: Task<CaptureCommandResponse, Error>?
        var answer: CaptureCommandResponse?
    }

    init(client: BobProcessClient, seed: String) {
        self.client = client
        self.seed = seed
    }

    /// Runs off the main thread, right behind the parse. A clipboard read waits
    /// until the coordinator has accepted that parse.
    func start(_ plan: CaptureLivePreviewPlan) {
        guard !plan.readsClipboard else { return }
        state.withLock { state in
            guard !state.isCancelled, state.task == nil else { return }
            state.plan = plan
            state.task = Task.detached(priority: .userInitiated) { [self] in
                let answer = try await Self.ask(client, plan: plan, seed: seed)
                self.state.withLock { $0.answer = answer }
                return answer
            }
        }
    }

    /// Nothing on screen waits for this draft any more.
    func cancel() {
        state.withLock { state in
            state.isCancelled = true
            state.task?.cancel()
        }
    }

    /// The request if it is this same one. Nil once canceled.
    func task(
        for plan: CaptureLivePreviewPlan, seed: String, client: BobProcessClient
    ) -> Task<CaptureCommandResponse, Error>? {
        started(plan, seed: seed, client: client)?.task
    }

    /// Bob's answer to this same request, if it is here already.
    func answer(
        for plan: CaptureLivePreviewPlan, seed: String, client: BobProcessClient
    ) -> CaptureCommandResponse? {
        started(plan, seed: seed, client: client)?.answer
    }

    private func started(
        _ plan: CaptureLivePreviewPlan, seed: String, client: BobProcessClient
    ) -> State? {
        guard client === self.client, seed == self.seed, !plan.readsClipboard else { return nil }
        return state.withLock { state in
            guard !state.isCancelled, let asked = state.plan,
                asked.draft.utf8.elementsEqual(plan.draft.utf8)
            else { return nil }
            return state
        }
    }

    static func ask(
        _ client: BobProcessClient, plan: CaptureLivePreviewPlan, seed: String
    ) async throws -> CaptureCommandResponse {
        try await CaptureSignpost.measure("preview") {
            try await client.captureLivePreview(
                plan.draft,
                priorityRollSeed: seed,
                readClipboard: plan.readsClipboard,
                requirementCapabilityProof: client.requirementChoiceCapabilityProof
            )
        }
    }
}
