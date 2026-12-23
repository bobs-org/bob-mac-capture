import Foundation

/// The completion session of one draft, without timers, requests or views.
/// The panel reports what the user did. The store carries requests and
/// replies. Both read the menu from here.
public struct SaseCompletionMachine {
    public struct Request: Sendable {
        public let snapshot: SaseCompletionSnapshot
        public let reason: SaseCompletionRequest
    }

    /// The selected row still needs its documentation.
    public struct Resolve: Sendable {
        public let item: SaseLspCompletionItem
        fileprivate let server: UInt64
        fileprivate let uri: String
    }

    public enum Accept: Sendable {
        /// No row owns this key.
        case none
        case edit(SaseCompletionEdit)
        /// Consumed. `received` returns the edit, or nothing ever lands.
        case waiting
    }

    /// The latest eligible input, kept until something retires it.
    private struct Ask {
        let cause: SaseCompletionRules.Cause
        /// Nil on an empty token, or while only Bob knows where the caret is.
        let place: SaseCompletionTokenPlace?
        /// Nil until the server has named its triggers.
        var decision: SaseCompletionRules.Decision?
    }

    public private(set) var draft = ""
    public private(set) var caretUTF16: Int?
    public private(set) var rows: [SaseCompletionRow] = []
    public private(set) var selectedIndex = 0

    private var session: UInt64 = 0
    private var revision: UInt64 = 0
    private var server: UInt64 = 0
    private var triggers: [String]?
    private var documents: [Int: SaseLspDocument] = [:]
    /// Bob's spans, or the last ones carried across the edits since.
    private var payloads: [SasePayload] = []
    /// Nil from an edit until Bob has read it.
    private var parse: CaptureParseResponse?
    private var spot: (payload: SasePayload, position: SasePayload.Position)?
    private var isMachineSlot = false
    private var ask: Ask?
    private var silenced: SaseCompletionTokenPlace?
    private var requested: SaseCompletionSnapshot?
    private var reply: SaseCompletionReply?
    private var contents: [CompletionRowContent] = []
    private var choice: (row: SaseCompletionIdentity, isExplicit: Bool)?
    private var documentation: [SaseCompletionIdentity: String] = [:]
    private var pending: (accept: SasePendingAccept, started: ContinuousClock.Instant)?
    /// How long an accept waits for its reply. Tests on slow machines set it.
    public var acceptLimit = SasePendingAccept.limit

    public init() {}

    // MARK: What the user did

    /// The live text changed. Only `typed` and `deleted` continue a session.
    /// The same text and caret again is an echo and changes nothing.
    public mutating func edited(
        to next: String, caretUTF16 caret: Int?, cause: SaseCompletionRules.Cause
    ) {
        guard !next.utf8.elementsEqual(draft.utf8) else { return moved(to: caret) }
        revision &+= 1
        pending = nil
        let carried =
            isMachineSlot
            ? nil
            : caret.flatMap {
                SasePayload.projected(payloads, from: draft, to: next, caretUTF16: $0)
            }
        payloads = carried ?? []
        parse = nil
        draft = next
        caretUTF16 = caret
        locate()
        if cause == .other || caret == nil { end() } else { consider(cause) }
    }

    /// The user moved the caret or selected text. `caret` is nil for a range.
    public mutating func moved(to caret: Int?) {
        guard caret != caretUTF16 else { return }
        revision &+= 1
        caretUTF16 = caret
        end()
        locate()
    }

    /// Ctrl+Space. The new revision asks again even for an answered input.
    public mutating func requestExplicitly() {
        guard caretUTF16 != nil, !isMachineSlot, spot != nil || parse == nil else { return }
        revision &+= 1
        pending = nil
        silenced = nil
        consider(.explicit)
    }

    /// Escape on visible rows: quiet until the caret leaves this token.
    public mutating func dismiss() {
        silenced = place
        end()
    }

    /// Submit, blur, hide, or Escape without rows. Drops any request too.
    public mutating func end() {
        session &+= 1
        ask = nil
        choice = nil
        dropReply()
    }

    /// A row the user chose outlives an exact match and a refresh.
    public mutating func select(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        pending = nil
        selectedIndex = index
        choice = (rows[index].identity, true)
    }

    public mutating func moveSelection(by step: Int) {
        guard !rows.isEmpty else { return }
        select((selectedIndex + step + rows.count) % rows.count)
    }

    // MARK: Keys

    /// Decided at keydown, against rows the user can see.
    public func action(for key: SaseCompletionRules.Key) -> SaseCompletionRules.KeyAction {
        SaseCompletionRules.action(
            for: key, selection: selectedRow?.selection, pending: !isCurrent)
    }

    /// Accepts the selected row, or waits for the reply to this exact input.
    public mutating func accept(at now: ContinuousClock.Instant = .now) -> Accept {
        guard pending == nil else { return .waiting }
        guard let row = selectedRow, let input, let reply else { return .none }
        if isCurrent { return edit(for: row.item).map(Accept.edit) ?? .none }
        pending = (
            SasePendingAccept(
                row: row.identity, input: input, server: server,
                uri: reply.snapshot.document.uri, limit: acceptLimit), now
        )
        return .waiting
    }

    public var isAcceptWaiting: Bool { pending != nil }

    /// The wait ran out. The rows stay, and the key does nothing.
    public mutating func releaseAccept() { pending = nil }

    // MARK: What Bob and the server said

    /// Bob read the draft. This confirms the carried spans and never starts
    /// a session on its own.
    public mutating func parsed(_ parse: CaptureParseResponse, caretUTF16 caret: Int?) {
        if !parse.input.utf8.elementsEqual(draft.utf8) {
            edited(to: parse.input, caretUTF16: caret, cause: .other)
        }
        self.parse = parse
        payloads = SasePayload.all(in: parse)
        locate()
        if let ask { consider(ask.cause, again: true) }
    }

    public mutating func serverReady(triggers: [String]) {
        self.triggers = triggers
        if let ask { consider(ask.cause, again: true) }
    }

    /// The peer is gone. A restart answers the same input again, with the
    /// same chosen row.
    public mutating func serverLost(isRestarting: Bool) {
        server &+= 1
        triggers = nil
        documents = [:]
        guard isRestarting else { return end() }
        ask?.decision = nil
        dropReply()
    }

    /// The documents the server has open for the current parse. Rows never
    /// outlive their project.
    public mutating func bound(_ documents: [Int: SaseLspDocument]) {
        self.documents = documents
        guard let reply, let document = documents[reply.snapshot.document.item],
            document.uri != reply.snapshot.document.uri
        else { return }
        dropReply()
    }

    /// The request to send now. Each input asks once.
    public mutating func nextRequest() -> Request? {
        guard let reason = ask?.decision?.request, let live, live != requested else { return nil }
        requested = live
        return Request(snapshot: live, reason: reason)
    }

    public func isLive(_ snapshot: SaseCompletionSnapshot) -> Bool { snapshot == live }

    /// What the last edit will ask if Bob reads the recipe where the last spans
    /// put it. The document is the one that edit replaces.
    public var expectedRequest:
        (document: SaseLspDocument, caretUTF16: Int, reason: SaseCompletionRequest)?
    {
        guard parse == nil, let reason = ask?.decision?.request, let spot, let caretUTF16,
            let document = documents[spot.payload.itemIndex]
        else { return nil }
        return (document, caretUTF16, reason)
    }

    /// `items` is nil when the request failed. Returns the edit of an accept
    /// that waited for exactly this reply.
    public mutating func received(
        _ items: [SaseLspCompletionItem]?, for snapshot: SaseCompletionSnapshot,
        at now: ContinuousClock.Instant = .now
    ) -> SaseCompletionEdit? {
        guard ask != nil, let spot, let live, snapshot == live else { return nil }
        guard let items else {
            dropReply()
            return nil
        }
        let answer = SaseCompletionReply(snapshot: snapshot, payload: spot.payload, items: items)
        reply = answer
        showRows()
        guard let pending else { return nil }
        self.pending = nil
        guard
            case .apply(let index) = pending.accept.outcome(
                reply: snapshot, items: answer.items, live: live,
                elapsed: pending.started.duration(to: now))
        else { return nil }
        return edit(for: answer.items[index])
    }

    public func nextResolve() -> Resolve? {
        guard let row = selectedRow, let reply, documentation[row.identity] == nil,
            row.item.documentation?.isEmpty != false
        else { return nil }
        return Resolve(item: row.item, server: server, uri: reply.snapshot.document.uri)
    }

    /// Text is empty when the server had nothing to add, so it is not asked twice.
    public mutating func resolved(_ resolve: Resolve, documentation text: String) {
        guard let reply, resolve.server == server, resolve.uri == reply.snapshot.document.uri
        else { return }
        documentation[SaseCompletionIdentity(resolve.item)] = text
    }

    // MARK: What the panel shows

    /// Nil without selectable rows, so an empty list owns no keys.
    public var menu: SaseCompletionMenuPresentation? {
        guard let row = selectedRow else { return nil }
        let text = documentation[row.identity] ?? row.item.documentation
        return SaseCompletionMenuPresentation(
            rows: contents, selectedIndex: selectedIndex,
            documentation: text?.isEmpty == false ? text : nil)
    }

    public var hasSession: Bool { ask != nil }

    /// Bob's last word on where the caret is, carried across the edits since.
    public var isCaretInRecipe: Bool { spot != nil }

    /// Whether a slow start is worth a word: Ctrl+Space, `%`, or `#` and a letter.
    public var awaitsStart: Bool {
        guard triggers == nil, let ask else { return false }
        if ask.cause == .explicit { return true }
        guard let token = before.map(SaseCompletionRules.token(in:)) else { return false }
        return token.contains("%")
            || zip(token, token.dropFirst()).contains { $0 == "#" && $1.isLetter }
    }

    // MARK: Private

    private var selectedRow: SaseCompletionRow? {
        rows.indices.contains(selectedIndex) ? rows[selectedIndex] : nil
    }

    /// The payload line up to the caret.
    private var before: String? { spot.flatMap { $0.payload.lineText(before: $0.position) } }

    private var place: SaseCompletionTokenPlace? {
        spot.flatMap { SaseCompletionTokenPlace(in: $0.payload, at: $0.position) }
    }

    private var input: SaseCompletionInput? {
        spot.map {
            .init(
                session: session, revision: revision, item: $0.payload.itemIndex,
                position: $0.position)
        }
    }

    /// Nil until Bob has read this exact draft and the server holds its text.
    private var live: SaseCompletionSnapshot? {
        guard parse != nil, triggers != nil, let input, let document = documents[input.item],
            spot?.payload.text.utf8.elementsEqual(document.text.utf8) == true
        else { return nil }
        return .init(input: input, server: server, document: document)
    }

    private var isCurrent: Bool { reply.map { $0.snapshot == live } ?? false }

    private mutating func locate() {
        isMachineSlot = false
        spot = nil
        if let caret = caretUTF16 {
            isMachineSlot =
                parse.map { SaseMachineSlot.contains(caretUTF16: caret, in: $0) } ?? false
            if !isMachineSlot {
                let spots = payloads.lazy.compactMap { payload in
                    payload.position(atDraftUTF16: caret).map { (payload, $0) }
                }
                spot = spots.first
            }
        }
        // Between an edit and its parse the caret may be nowhere yet.
        if spot != nil || parse != nil, silenced != place { silenced = nil }
    }

    /// Runs the shared rules for one input. A token the last ask did not see
    /// starts a new session. `again` repeats a remembered input.
    private mutating func consider(_ cause: SaseCompletionRules.Cause, again: Bool = false) {
        guard let before else {
            end()
            // Bob may still say that this landed in a recipe.
            if parse == nil, cause == .typed || cause == .explicit {
                ask = Ask(cause: cause, place: nil)
            }
            return
        }
        let place = place
        let continues = place != nil && ask?.place == place
        if !continues, !(again && ask?.place == nil) { end() }
        var decision: SaseCompletionRules.Decision?
        if let triggers {
            decision = SaseCompletionRules.decide(
                before: before, cause: cause, active: again || continues,
                silenced: silenced != nil, triggers: triggers)
        } else if cause != .explicit,
            place == nil || silenced != nil || (cause == .deleted && !again && !continues)
        {
            decision = .quiet
        }
        guard decision != .quiet else { return end() }
        ask = Ask(cause: cause, place: place, decision: decision)
        showRows()
    }

    private mutating func dropReply() {
        reply = nil
        pending = nil
        documentation = [:]
        showRows()
    }

    /// Rows from the last reply that still fit the live text.
    private mutating func showRows() {
        guard let reply, let spot, ask?.decision?.shows == true else {
            rows = []
            contents = []
            selectedIndex = 0
            return
        }
        rows = reply.rows(in: spot.payload, at: spot.position)
        contents = rows.map(\.content)
        selectedIndex =
            SaseCompletion.selectedIndex(
                in: rows, previous: choice?.row, wasExplicit: choice?.isExplicit ?? false) ?? 0
        guard let row = selectedRow?.identity, row != choice?.row else { return }
        choice = (row, false)
    }

    private func edit(for item: SaseLspCompletionItem) -> SaseCompletionEdit? {
        guard let spot, let caretUTF16 else { return nil }
        return SaseCompletion.edit(
            item: item, payload: spot.payload, caretUTF16: caretUTF16, draft: draft)
    }
}
