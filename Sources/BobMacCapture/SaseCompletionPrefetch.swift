import CaptureCore
import Foundation
import os

/// The document and rows of one key, fetched while the main thread still draws
/// it. Bob's own spans decide whether there is anything to ask, and the store
/// uses the answer only where it would have sent this same request.
final class SaseCompletionPrefetch: Sendable {
    let draft: String
    let session: SaseLspSession
    /// The document this key edits. The server must still hold it.
    let base: SaseLspDocument
    /// The label the store would sync now.
    let project: String?
    private let caretUTF16: Int
    private let reason: SaseCompletionRequest
    private let state = OSAllocatedUnfairLock(initialState: State())

    private struct State {
        var isCancelled = false
        var task: Task<[SaseLspCompletionItem], Error>?
        var document: SaseLspDocument?
        var position: SasePayload.Position?
        var items: [SaseLspCompletionItem]?
    }

    init(
        draft: String, session: SaseLspSession, base: SaseLspDocument, project: String?,
        caretUTF16: Int, reason: SaseCompletionRequest
    ) {
        self.draft = draft
        self.session = session
        self.base = base
        self.project = project
        self.caretUTF16 = caretUTF16
        self.reason = reason
    }

    /// The synced document, once the server has it.
    var document: SaseLspDocument? { state.withLock(\.document) }

    /// Runs as soon as Bob has read `draft`.
    func start(after parse: CaptureParseResponse) {
        guard
            let payload = SasePayload.all(in: parse).first(where: { $0.itemIndex == base.item }),
            let position = payload.position(atDraftUTF16: caretUTF16)
        else { return }
        state.withLock { state in
            guard !state.isCancelled, state.task == nil else { return }
            state.position = position
            state.task = Task.detached(priority: .userInitiated) { [self] in
                let document = try await session.sync(
                    payload.text, project: project, replacing: base)
                self.state.withLock { $0.document = document }
                let interval = CaptureSignpost.begin(CaptureSignpost.saseLspCompletion)
                defer { CaptureSignpost.end(interval) }
                let items = try await session.completion(
                    for: document,
                    at: .init(line: position.line, character: position.character), reason: reason)
                self.state.withLock { $0.items = items }
                return items
            }
        }
    }

    func cancel() {
        state.withLock { state in
            state.isCancelled = true
            state.task?.cancel()
        }
    }

    /// This request's rows if they have arrived, or the call that is getting
    /// them. Both are nil for any other request.
    func answer(
        to request: SaseCompletionMachine.Request
    ) -> (items: [SaseLspCompletionItem]?, task: Task<[SaseLspCompletionItem], Error>?) {
        state.withLock { state in
            guard state.document == request.snapshot.document, request.reason == reason,
                state.position == request.snapshot.input.position
            else { return (nil, nil) }
            return (state.items, state.task)
        }
    }
}
