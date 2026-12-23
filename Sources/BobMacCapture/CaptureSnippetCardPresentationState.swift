import CaptureCore
import Combine
import Foundation

/// Observable owner of the New snippet card.
///
/// `CaptureSnippetCardState` decides everything the card shows and does. This object runs
/// the commands it asks for and hands the replies back. Only the card observes it, so typing
/// in the card never redraws the capture panel.
@MainActor
final class CaptureSnippetCardPresentationState: ObservableObject {
    @Published private(set) var card: CaptureSnippetCardState?
    /// Bumped when a field should take the keyboard. Each field watches its own number.
    @Published private(set) var triggerFocusSequence: UInt64 = 0
    @Published private(set) var textFocusSequence: UInt64 = 0
    /// The wanted field has not taken the keyboard yet, so its keys are held in `card`.
    private(set) var isFocusPending = false

    /// The card closed, and its origin should be restored.
    var didClose: ((CaptureSnippetCardState.Origin) -> Void)?
    /// A snippet was stored, and the card is closed. The flag tells whether it is live.
    var didSave: ((String, Bool) -> Void)?
    /// The snippets this session saved but has not published.
    var unpublished: () -> [String] = { [] }

    // Replaced by hosted tests.
    var makeClient: () throws -> any SnipstopAuthoringClient
    var refreshUntilLive: (SnipstopLiveExpectation) async -> Bool
    var checkSettleNanoseconds: UInt64 = 120_000_000

    private let store: SnipstopCatalogStore?
    private var session = 0
    private var inputCount = 0
    private var catalogCancellable: AnyCancellable?
    private var conversionTask: Task<Void, Never>?
    private var checkTask: Task<Void, Never>?
    private var destinationTask: Task<Void, Never>?

    init(store: SnipstopCatalogStore?) {
        self.store = store
        makeClient = { [weak store] in
            guard let store else { throw SnipstopResolverError.executableNotFound([]) }
            return try store.makeAuthoringClient()
        }
        refreshUntilLive = { [weak store] expectation in
            await store?.refreshUntilLive(expectation) ?? false
        }
    }

    var isVisible: Bool { card != nil }

    // MARK: - Opening and closing

    func open(
        origin: CaptureSnippetCardState.Origin, selection: String, trigger: String = "",
        isInRecipe: Bool
    ) {
        endSession()
        store?.requestSaseScope()
        card = CaptureSnippetCardState(
            origin: origin, selection: selection, trigger: trigger, isInRecipe: isInRecipe,
            catalog: catalog)
        // The store publishes each value before it changes. One turn later both catalogs
        // are the new ones.
        catalogCancellable = store?.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.catalogDidChange() }
        refocus()
        startConversion()
        refreshDestination()
        scheduleCheck()
    }

    private var catalog: CaptureSnippetCardCatalog {
        store?.cardCatalog
            ?? CaptureSnippetCardCatalog(capture: .fallback, sase: .emptySaseScope)
    }

    private func catalogDidChange() {
        let catalog = catalog
        update {
            $0.updateCatalog(catalog)
            return .none
        }
    }

    private func close() {
        guard let origin = card?.origin else { return }
        endSession()
        didClose?(origin)
    }

    private func endSession() {
        session += 1
        card = nil
        isFocusPending = false
        catalogCancellable = nil
        for task in [conversionTask, checkTask, destinationTask] {
            task?.cancel()
        }
        checkTask = nil
    }

    // MARK: - Input

    func setTrigger(_ trigger: String) {
        input { $0.setTrigger(trigger) }
    }

    func setText(_ text: String) {
        input { $0.setText(text) }
    }

    /// Keys pressed before a field could take them.
    func typeAhead(_ characters: String) {
        input { card in
            switch card.focus {
            case .trigger: card.setTrigger(card.trigger + characters)
            case .text: card.setText(card.text + characters)
            }
        }
    }

    func deleteAhead() {
        input { card in
            switch card.focus {
            case .trigger: card.setTrigger(String(card.trigger.dropLast()))
            case .text: card.setText(String(card.text.dropLast()))
            }
        }
    }

    func flipScope() {
        input { $0.flipScope() }
    }

    func pressTab() {
        update { $0.pressTab() }
    }

    func pressReturn() {
        update { $0.pressReturn() }
    }

    func pressEdit() {
        update { $0.pressEdit() }
    }

    func pressEscape() {
        update { $0.pressEscape() }
    }

    /// A field took the keyboard, whether it was asked to or clicked.
    func fieldDidTakeFocus(_ field: CaptureSnippetCardState.Field) {
        guard let card else { return }
        if card.focus != field {
            self.card?.setFocus(field)
        }
        isFocusPending = false
    }

    /// Gives the keyboard back to the field that had it.
    func refocus() {
        guard let card else { return }
        requestFocus(card.focus)
    }

    private func requestFocus(_ field: CaptureSnippetCardState.Field) {
        isFocusPending = true
        switch field {
        case .trigger: triggerFocusSequence &+= 1
        case .text: textFocusSequence &+= 1
        }
    }

    private func input(_ change: (inout CaptureSnippetCardState) -> Void) {
        inputCount += 1
        update {
            change(&$0)
            return .none
        }
    }

    // MARK: - Commands

    private func update(
        _ change: (inout CaptureSnippetCardState) -> CaptureSnippetCardState.Effect
    ) {
        guard var next = card else { return }
        let effect = change(&next)
        // Always published, even when the card refused the change: a field that already
        // shows the refused text takes the card's text back.
        card = next
        perform(effect)
        scheduleCheck()
    }

    private func perform(_ effect: CaptureSnippetCardState.Effect) {
        switch effect {
        case .none: break
        case .focus(let field): requestFocus(field)
        case .save(let request): save(request)
        case .saved, .close: close()
        }
    }

    private func result<Reply: Sendable>(
        _ command: (any SnipstopAuthoringClient) async throws -> Reply
    ) async -> Result<Reply, any Error> {
        do {
            return .success(try await command(makeClient()))
        } catch {
            return .failure(error)
        }
    }

    private func startConversion() {
        guard let text = card?.conversionRequest else { return }
        let session = session
        conversionTask = Task { [weak self] in
            guard let reply = await self?.result({ try await $0.escape(text) }),
                let self, self.session == session
            else { return }
            update { $0.finishConversion(reply) }
        }
    }

    /// Runs one check at a time, and always the newest one, once typing has settled.
    private func scheduleCheck() {
        guard checkTask == nil, card?.checkRequest != nil else { return }
        let session = session
        checkTask = Task { [weak self] in
            await self?.runChecks(session)
        }
    }

    private func runChecks(_ session: Int) async {
        while self.session == session, card?.checkRequest != nil {
            let count = inputCount
            try? await Task.sleep(nanoseconds: checkSettleNanoseconds)
            guard self.session == session else { return }
            guard count == inputCount, let request = card?.checkRequest else { continue }
            let reply = await CaptureSignpost.measure(CaptureSignpost.snippetCardCheck) {
                await result { try await $0.check(request) }
            }
            guard self.session == session else { return }
            // `checkTask` is still set, so this cannot start a second one.
            update { $0.finishCheck(request, reply) }
        }
        if self.session == session {
            checkTask = nil
        }
    }

    /// Asks where a save would end up. Safe to call again after something was published.
    func refreshDestination() {
        guard card != nil else { return }
        destinationTask?.cancel()
        let session = session
        let unpublished = unpublished()
        let request = SnipstopPublishRequest(expectedTriggers: unpublished, isDryRun: true)
        destinationTask = Task { [weak self] in
            guard let reply = await self?.result({ try await $0.publish(request) }),
                !Task.isCancelled, let self, self.session == session,
                case .success(let answer) = reply
            else { return }
            card?.destination = CaptureSnippetCardDestination(
                dryRun: answer, unpublished: unpublished)
        }
    }

    /// Stores the snippet, waits until the app's own catalog shows it, then closes the card.
    /// Nothing cancels this: a save that has started cannot be taken back.
    private func save(_ request: SnipstopSaveRequest) {
        let session = session
        let token = CaptureSignpost.begin(CaptureSignpost.snippetCardSave)
        Task {
            defer { CaptureSignpost.end(token) }
            let reply = await result { try await $0.save(request) }
            guard self.session == session, var next = card else { return }
            let effect = next.finishSave(reply)
            guard case .saved(let expectation) = effect else {
                card = next
                perform(effect)
                scheduleCheck()
                return
            }
            let isLive = await refreshUntilLive(expectation)
            guard self.session == session else { return }
            close()
            didSave?(expectation.trigger, isLive)
        }
    }
}
