import Foundation

/// Everything the New snippet card knows: its fields, scope, and mode, the sentence it
/// shows, and what each key does.
///
/// This is a pure value. Its owner forwards input, runs the commands it asks for, and
/// hands back the replies:
///
/// - `conversionRequest`: run `escape` once and pass the result to `finishConversion`.
/// - `checkRequest`: once typing settles, run `check` and pass the result to `finishCheck`.
/// - `Effect.save`: run `save` and pass the result to `finishSave`.
///
/// snipstop decides what every text means and whether it can be saved. Until it answers,
/// this uses only warm catalogs, and a save never relies on what the card guessed.
public struct CaptureSnippetCardState: Sendable {
    public enum Field: Sendable, Equatable {
        case trigger
        case text
    }

    /// What closing the card restores.
    public enum Origin: Sendable, Equatable {
        case editor(selection: NSRange)
        case picker(selection: NSRange, query: String, row: Int)

        /// The draft's selection under the card or the picker.
        public var selection: NSRange {
            switch self {
            case .editor(let selection), .picker(let selection, _, _): selection
            }
        }
    }

    /// What the owner must do after a key or a reply.
    public enum Effect: Sendable, Equatable {
        case none
        case focus(Field)
        case save(SnipstopSaveRequest)
        /// The snippet is stored. The card stays locked while the owner waits for it to be
        /// live, then closes.
        case saved(SnipstopLiveExpectation)
        case close
    }

    /// The snippet being edited.
    private struct Target: Sendable {
        /// Its text when it was loaded, to notice a change made elsewhere since.
        let loadedText: String
        /// The newest catalog that still held that text.
        var digest: String
        var isChangedElsewhere = false
    }

    /// Where a selection stands on its way to being template text.
    private enum Conversion: Sendable {
        case none
        /// The field shows the plain text until the template arrives.
        case pending(String)
        case refused(String)
        /// The text was edited first, so its plain `$` now means a field. Return stays
        /// blocked until the card has shown what the text does.
        case overtaken
    }

    private struct Form: Sendable {
        var trigger: String
        var text: String
        var scope: SnipstopSaveScope
        var focus: Field
        var conversion = Conversion.none
        /// Set while a stored snippet is edited.
        var target: Target?
    }

    private enum Phase: Sendable {
        case editing
        /// Return was pressed before the selection was converted.
        case waiting
        case saving
    }

    private struct Checked: Sendable {
        let request: SnipstopSaveRequest
        let reply: SnipstopSaveReply
    }

    private struct Failure: Sendable {
        let sentence: String
        let returnKey: CaptureSnippetCardStatus.ReturnKey
    }

    public let origin: Origin
    public var destination = CaptureSnippetCardDestination.unknown
    private var catalog: CaptureSnippetCardCatalog
    private var form: Form
    /// The new-snippet form, set aside while a stored snippet is edited.
    private var newForm: Form?
    private var phase = Phase.editing
    private var checked: Checked?
    private var unansweredCheck: SnipstopSaveRequest?
    private var failure: Failure?
    /// The variable that kept `flipScope` from going to Global.
    private var refusedFlip: String?
    /// `⌘E` was pressed before the stored text was known.
    private var wantsEdit = false

    /// Opens the card. `selection` is plain text from the draft; `trigger` comes from the
    /// picker. This is the only place the scope is chosen for the user.
    public init(
        origin: Origin,
        selection: String = "",
        trigger: String = "",
        isInRecipe: Bool = false,
        catalog: CaptureSnippetCardCatalog
    ) {
        self.origin = origin
        self.catalog = catalog
        let trimmed = CaptureSnippetCardText.droppingTrailingNewlines(selection)
        let text = CaptureSnippetCardText.isBlank(trimmed) ? "" : trimmed
        form = Form(
            trigger: trigger,
            text: text,
            scope: isInRecipe || CaptureSnippetCardText.startsInSase(text) ? .sase : .global,
            focus: trigger.isEmpty ? .trigger : .text,
            conversion: CaptureSnippetCardText.needsConversion(text) ? .pending(text) : .none
        )
    }

    // MARK: - What the card shows

    public var trigger: String { form.trigger }
    public var text: String { form.text }
    public var scope: SnipstopSaveScope { form.scope }
    public var focus: Field { form.focus }
    public var isEditingStored: Bool { form.target != nil }
    public var title: String { isEditingStored ? "Edit snippet" : "New snippet" }
    public var scopeLabel: String { form.scope == .global ? "Global" : "SASE" }
    /// Both fields are locked from Return until the save fails or the card closes.
    public var isLocked: Bool { phase != .editing }
    public var isTriggerLocked: Bool { isLocked || isEditingStored }

    /// The capital form that comes with the trigger, for the `also Cpan` chip.
    public var capitalForm: String? {
        guard CaptureSnippetCardCatalog.isLegalTrigger(form.trigger), collision == nil else {
            return nil
        }
        return catalog.capitalForm(of: form.trigger)
    }

    /// Only the keys that do something now.
    public var footerKeys: [CaptureSnippetCardKey] {
        guard phase == .editing else { return [] }
        var keys: [CaptureSnippetCardKey] = []
        switch status.returnKey {
        case .save:
            keys.append(CaptureSnippetCardKey(key: "↩", label: "save"))
        case .retry:
            keys.append(CaptureSnippetCardKey(key: "↩", label: "try again"))
        case .moveToText where form.focus == .trigger:
            keys.append(CaptureSnippetCardKey(key: "↩", label: "text"))
        case .blocked, .consumed, .moveToText:
            break
        }
        if catalog.support == .supported, !isEditingStored {
            if let collision {
                keys.append(CaptureSnippetCardKey(key: "⌘E", label: "edit \(collision.canonical)"))
            }
            keys.append(CaptureSnippetCardKey(key: "⌃S", label: "scope"))
        }
        keys.append(
            CaptureSnippetCardKey(key: "esc", label: isEditingStored ? "back" : "cancel"))
        return keys
    }

    /// One sentence; the first that applies wins.
    public var status: CaptureSnippetCardStatus {
        switch catalog.support {
        case .unsupported:
            return attention("Update snipstop to save snippets", .blocked)
        case .loading:
            return CaptureSnippetCardStatus(.working, "Checking snipstop…", .blocked)
        case .supported:
            break
        }
        guard phase == .editing else {
            return CaptureSnippetCardStatus(.working, "Saving…", .consumed)
        }
        if let refusedFlip {
            return attention(
                "\(refusedFlip) works only in SASE recipes", settledStatus.returnKey)
        }
        return settledStatus
    }

    private var settledStatus: CaptureSnippetCardStatus {
        if let failure {
            return attention(failure.sentence, failure.returnKey)
        }
        return triggerProblem ?? textProblem ?? note
            ?? CaptureSnippetCardStatus(
                .ready, [.text("\(form.trigger) ⇥ ")] + preview, .save)
    }

    private var triggerProblem: CaptureSnippetCardStatus? {
        if form.trigger.isEmpty {
            return CaptureSnippetCardStatus(.prompt, "Type a trigger", .blocked)
        }
        guard CaptureSnippetCardCatalog.isLegalTrigger(form.trigger) else {
            return attention("Use letters, digits, and _", .blocked)
        }
        if form.target?.isChangedElsewhere == true {
            return attention(
                "\(form.trigger) was changed outside this card. Go back to load it again",
                .blocked)
        }
        guard let collision else { return nil }
        switch collision.via {
        case .trigger:
            let text = CaptureSnippetCardText.quoted(collision.text)
            return attention("\(collision.trigger) already expands to \(text)", .blocked)
        case .alias:
            return attention(
                "\(collision.trigger) is the capital form of \(collision.canonical)", .blocked)
        case .capital:
            return attention(
                "\(collision.trigger), the capital form of \(form.trigger), is already taken",
                .blocked)
        }
    }

    private var textProblem: CaptureSnippetCardStatus? {
        if CaptureSnippetCardText.isBlank(form.text) {
            return CaptureSnippetCardStatus(.prompt, "Type or paste the text", .moveToText)
        }
        switch form.conversion {
        case .none, .pending:
            break
        case .refused(let sentence):
            return attention(sentence, .blocked)
        case .overtaken:
            return unansweredCheck == currentRequest
                ? attention("Could not check the text. Edit it to try again", .blocked)
                : CaptureSnippetCardStatus(.working, "Checking the text…", .blocked)
        }
        if let reply = checkedText, let refusal = reply.refusal {
            return attention(
                sentence(for: refusal, facts: reply.facts),
                Self.isAboutInput(refusal) ? .blocked : .retry)
        }
        if form.text.utf8.count > CaptureSnippetCardText.maximumBytes {
            return attention("Too long for a snippet", .blocked)
        }
        return nil
    }

    /// Something worth knowing about a snippet that can be saved.
    private var note: CaptureSnippetCardStatus? {
        if !isEditingStored, let other = otherScope {
            return ready(otherScopeSentence(other))
        }
        let check = checkedText?.facts?.check
        if let missing = check?.warnings.first(where: {
            $0.code == SnipstopEntryCheck.Warning.missingTarget
        }) {
            // Obsidian loads only a catalog without errors, so it keeps its old snippets.
            let stopped = form.scope == .sase ? "Obsidian recipes stop" : "Obsidian stops"
            return attention(
                "There is no snippet called \(missing.detail). \(stopped) updating until there is",
                .save)
        }
        if let capture = check?.capture, form.trigger.count == 1, !capture.directTab,
            capture.isEligible || capture.reason == "scoped"
        {
            return ready("Saves, but Tab skips one-letter triggers here")
        }
        if form.scope == .global,
            check.map({ $0.capture.reason == "multiline" })
                ?? form.text.contains(where: \.isNewline)
        {
            return ready("Saves, but Tab works only in recipes and Obsidian")
        }
        if form.text.utf8.count > CaptureSnippetCardText.longBytes {
            return ready("Saves, but this is long for a snippet")
        }
        return nil
    }

    private var preview: [CaptureSnippetCardStatus.Segment] {
        checkedText?.facts.map { CaptureSnippetCardText.preview(of: $0.check) }
            ?? CaptureSnippetCardText.preview(of: form.text)
    }

    private func attention(
        _ sentence: String, _ returnKey: CaptureSnippetCardStatus.ReturnKey
    ) -> CaptureSnippetCardStatus {
        CaptureSnippetCardStatus(.attention, sentence, returnKey)
    }

    private func ready(_ sentence: String) -> CaptureSnippetCardStatus {
        CaptureSnippetCardStatus(.ready, sentence, .save)
    }

    // MARK: - What the trigger meets

    /// The stored snippet that keeps this trigger from being saved.
    public var collision: CaptureSnippetCollision? {
        guard !isEditingStored else { return nil }
        guard let facts = checkedTrigger?.facts else {
            guard case .taken(let collision) = localMatch else { return nil }
            return collision
        }
        // A save that chezmoi stopped halfway: saving again finishes it.
        if let reply = checkedText, reply.isUnchanged, !facts.isDeployed {
            return nil
        }
        guard let entry = Self.takenEntry(in: facts, scope: form.scope) else { return nil }
        let via: CaptureSnippetCollision.Via =
            switch entry.via {
            case .alias: .alias
            case .capital: .capital
            case .trigger, .other: .trigger
            }
        return CaptureSnippetCollision(
            trigger: entry.trigger, canonical: entry.canonical, via: via, text: entry.text)
    }

    private var otherScope: String? {
        guard let facts = checkedTrigger?.facts else {
            guard case .otherScope(let scope) = localMatch else { return nil }
            return scope
        }
        return facts.check.existing
            .first { $0.scope != form.scope.rawValue && $0.via == .trigger }?.scope
    }

    private func otherScopeSentence(_ other: String) -> String {
        switch (form.scope, other) {
        case (_, "sase"):
            "\(form.trigger) also exists for SASE recipes, which keep their own"
        case (.sase, "global"):
            "\(form.trigger) also exists in Global. SASE recipes will use this one"
        default:
            "\(form.trigger) also exists in the \(other) scope, which keeps its own"
        }
    }

    private var localMatch: CaptureSnippetCardCatalog.Match {
        catalog.match(trigger: form.trigger, scope: form.scope)
    }

    private static func takenEntry(
        in facts: SnipstopSaveReply.Facts, scope: SnipstopSaveScope
    ) -> SnipstopEntryCheck.Existing? {
        facts.check.existing.first { $0.scope == scope.rawValue }
    }

    // MARK: - Checks

    private var currentRequest: SnipstopSaveRequest {
        SnipstopSaveRequest(
            verb: isEditingStored ? .edit : .add,
            trigger: form.trigger, scope: form.scope, text: form.text)
    }

    /// The last reply about this trigger in this scope, whatever the text was.
    private var checkedTrigger: SnipstopSaveReply? {
        guard let checked, checked.request.trigger == form.trigger,
            checked.request.scope == form.scope, checked.request.verb == currentRequest.verb
        else { return nil }
        return checked.reply
    }

    /// The last reply, if it was about exactly what the card holds now.
    private var checkedText: SnipstopSaveReply? {
        checked?.request == currentRequest ? checked?.reply : nil
    }

    /// The selection to run through `escape`.
    public var conversionRequest: String? {
        guard case .pending(let text) = (newForm ?? form).conversion else { return nil }
        return text
    }

    /// The check to run once typing settles, or `nil` when there is nothing new to learn.
    public var checkRequest: SnipstopSaveRequest? {
        guard catalog.support == .supported, phase == .editing,
            CaptureSnippetCardCatalog.isLegalTrigger(form.trigger),
            form.text.utf8.count <= CaptureSnippetCardText.maximumBytes
        else { return nil }
        if case .pending = form.conversion { return nil }
        let request = currentRequest
        return checked?.request == request || unansweredCheck == request ? nil : request
    }

    /// Takes the answer to `checkRequest`. A late one, about something the card no longer
    /// holds, is dropped.
    public mutating func finishCheck(
        _ request: SnipstopSaveRequest, _ result: Result<SnipstopSaveReply, any Error>
    ) -> Effect {
        guard phase == .editing, request == currentRequest else { return .none }
        switch result {
        case .success(let reply):
            settle(request, reply)
            return wantsEdit ? editStored() : .none
        case .failure(let error):
            guard !(error is CancellationError) else { return .none }
            unansweredCheck = request
            if wantsEdit {
                wantsEdit = false
                failure = Failure(sentence: Self.sentence(for: error), returnKey: .blocked)
            }
            return .none
        }
    }

    private mutating func settle(_ request: SnipstopSaveRequest, _ reply: SnipstopSaveReply) {
        if case .overtaken = form.conversion {
            // Without facts, the card still cannot show what the text does.
            guard reply.facts != nil else {
                unansweredCheck = request
                return
            }
            form.conversion = .none
        }
        checked = Checked(request: request, reply: reply)
        unansweredCheck = nil
        if let target = form.target, let facts = reply.facts,
            let stored = Self.takenEntry(in: facts, scope: form.scope)
        {
            // The new text is there already when chezmoi stopped the save halfway.
            let isKnown = stored.body == target.loadedText || stored.body == form.text
            form.target?.isChangedElsewhere = !isKnown
            if isKnown {
                form.target?.digest = facts.beforeDigest
            }
        }
    }

    /// Takes the newest catalogs, and asks snipstop again if they changed.
    public mutating func updateCatalog(_ catalog: CaptureSnippetCardCatalog) {
        if catalog.revision != self.catalog.revision {
            checked = nil
            unansweredCheck = nil
        }
        self.catalog = catalog
    }

    // MARK: - Typing

    public mutating func setTrigger(_ trigger: String) {
        guard !isTriggerLocked, trigger != form.trigger else { return }
        form.trigger = trigger
        inputChanged()
        wantsEdit = false
    }

    public mutating func setText(_ text: String) {
        guard !isLocked, text != form.text else { return }
        form.text = text
        switch form.conversion {
        case .none, .overtaken: break
        case .pending: form.conversion = .overtaken
        case .refused: form.conversion = .none
        }
        inputChanged()
    }

    private mutating func inputChanged() {
        failure = nil
        refusedFlip = nil
    }

    public mutating func setFocus(_ field: Field) {
        guard field == .text || !isEditingStored else { return }
        form.focus = field
    }

    // MARK: - Keys

    /// Tab and Shift-Tab.
    public mutating func pressTab() -> Effect {
        guard !isTriggerLocked else { return .none }
        form.focus = form.focus == .trigger ? .text : .trigger
        return .focus(form.focus)
    }

    /// `⌃S`. Refused with a reason while the text can work only in SASE recipes.
    public mutating func flipScope() {
        guard !isTriggerLocked else { return }
        if form.scope == .sase, let variable = CaptureSnippetCardText.firstVariable(in: form.text) {
            refusedFlip = variable
            return
        }
        form.scope = form.scope == .global ? .sase : .global
        inputChanged()
        wantsEdit = false
    }

    public mutating func pressReturn() -> Effect {
        switch status.returnKey {
        case .blocked, .consumed:
            return .none
        case .moveToText:
            form.focus = .text
            return .focus(.text)
        case .save, .retry:
            return startSave()
        }
    }

    private mutating func startSave() -> Effect {
        inputChanged()
        wantsEdit = false
        if case .pending = form.conversion {
            phase = .waiting
            return .none
        }
        phase = .saving
        return .save(
            SnipstopSaveRequest(
                verb: currentRequest.verb, trigger: form.trigger, scope: form.scope,
                text: form.text, expectedDigest: form.target?.digest))
    }

    /// `⌘E`: edits the snippet that is in the way. The stored text comes with a check, so
    /// before the first one this takes effect when it arrives.
    public mutating func pressEdit() -> Effect {
        guard catalog.support == .supported, phase == .editing, collision != nil else {
            return .none
        }
        return editStored()
    }

    private mutating func editStored() -> Effect {
        guard collision != nil else {
            wantsEdit = false
            return .none
        }
        guard let facts = checkedTrigger?.facts,
            let stored = Self.takenEntry(in: facts, scope: form.scope)
        else {
            wantsEdit = true
            unansweredCheck = nil
            failure = nil
            return .none
        }
        newForm = form
        form = Form(
            trigger: stored.canonical, text: stored.body, scope: form.scope, focus: .text,
            target: Target(loadedText: stored.body, digest: facts.beforeDigest))
        resetReplies()
        return .focus(.text)
    }

    /// Esc and `⌃[`: leaves edit mode, then closes. A save that has started cannot be taken
    /// back, so it keeps the card until it answers.
    public mutating func pressEscape() -> Effect {
        switch phase {
        case .saving:
            return .none
        case .waiting:
            phase = .editing
            return .none
        case .editing:
            guard let newForm else { return .close }
            form = newForm
            self.newForm = nil
            resetReplies()
            return .focus(form.focus)
        }
    }

    private mutating func resetReplies() {
        checked = nil
        unansweredCheck = nil
        wantsEdit = false
        inputChanged()
    }

    // MARK: - Replies to a selection and a save

    /// Takes the answer to `conversionRequest`, and starts the save that was waiting for it.
    public mutating func finishConversion(
        _ result: Result<SnipstopEscapeReply, any Error>
    ) -> Effect {
        // The selection belongs to the new-snippet form, even while another is edited.
        if newForm != nil {
            Self.convert(&newForm!, result)
        } else {
            Self.convert(&form, result)
        }
        guard phase == .waiting else { return .none }
        phase = .editing
        return status.returnKey == .save ? startSave() : .none
    }

    private static func convert(
        _ form: inout Form, _ result: Result<SnipstopEscapeReply, any Error>
    ) {
        guard case .pending = form.conversion else { return }
        switch result {
        case .success(.template(let template)):
            form.text = template
            form.conversion = .none
        case .success(.refused(let refusal)):
            form.conversion = .refused(literalSentence(for: refusal))
        case .failure:
            form.conversion = .refused("Could not check the selection. Edit the text to continue.")
        }
    }

    /// Takes the answer to `Effect.save`. Every typed character survives a failure.
    public mutating func finishSave(_ result: Result<SnipstopSaveReply, any Error>) -> Effect {
        guard phase == .saving else { return .none }
        switch result {
        case .success(let reply):
            if let revision = reply.savedRevision, let facts = reply.facts {
                return .saved(
                    SnipstopLiveExpectation(
                        trigger: form.trigger, revision: revision,
                        isInCaptureCatalog: facts.check.capture.isEligible))
            }
            phase = .editing
            if reply.facts != nil {
                settle(currentRequest, reply)
            }
            if let refusal = reply.refusal, !Self.isAboutInput(refusal),
                form.target?.isChangedElsewhere != true
            {
                failure = Failure(
                    sentence: sentence(for: refusal, facts: reply.facts), returnKey: .retry)
            }
        case .failure(let error):
            phase = .editing
            failure = Failure(sentence: Self.sentence(for: error), returnKey: .retry)
        }
        return .none
    }

    // MARK: - snipstop's reasons in plain words

    /// Whether changing the fields is the way past this refusal. Trying again is the way
    /// past the others.
    private static func isAboutInput(_ refusal: SnipstopRefusal) -> Bool {
        switch refusal.kind {
        case .alreadyExists, .aliasConflict, .emptyBody, .invalidTrigger, .literalCall,
            .literalUnrepresentable, .literalVariable, .needsVariable, .notFound, .validation:
            true
        case .applyFailed, .chezmoiMissing, .conflict, .notInRepo, .targetEdited, .other:
            false
        }
    }

    private func sentence(
        for refusal: SnipstopRefusal, facts: SnipstopSaveReply.Facts?
    ) -> String {
        switch refusal.kind {
        case .needsVariable:
            let name = refusal.detail?.prefix { $0 != "," }
            return name.map { "#{\($0)} works only in SASE recipes · ⌃S" } ?? refusal.message
        case .validation:
            if form.scope == .global, let call = saseCall(in: facts) {
                return "#[\(call)] works only in SASE recipes · ⌃S"
            }
            let reason = refusal.message.components(separatedBy: "failed validation: ").last ?? ""
            return "snipstop cannot save this: \(reason)"
        case .targetEdited:
            return "snippets.yml was edited by hand. Nothing was saved."
        case .chezmoiMissing:
            return "chezmoi was not found. Nothing was saved."
        case .applyFailed:
            return "Saved to the chezmoi source, but not in use yet. Try again to finish."
        case .conflict:
            return "snippets.yml changed just now. Nothing was saved."
        case .notFound:
            return "\(form.trigger) is no longer stored"
        case .alreadyExists, .aliasConflict, .emptyBody, .invalidTrigger, .literalCall,
            .literalUnrepresentable, .literalVariable:
            return refusal.message
        case .notInRepo, .other:
            return facts == nil
                ? "snipstop could not read snippets.yml. Nothing was saved."
                : "snipstop could not save this. Nothing was saved."
        }
    }

    /// A snippet the text calls that Global cannot see, because it is stored for recipes.
    private func saseCall(in facts: SnipstopSaveReply.Facts?) -> String? {
        facts?.check.warnings.first {
            $0.code == SnipstopEntryCheck.Warning.missingTarget && catalog.lists($0.detail)
        }?.detail
    }

    private static func literalSentence(for refusal: SnipstopRefusal) -> String {
        switch (refusal.kind, refusal.detail) {
        case (.literalCall, let call?):
            "\(call) would insert another snippet. Edit the text to continue."
        case (.literalVariable, let variable?):
            "\(variable) would be filled in. Edit the text to continue."
        default:
            "This text cannot be saved exactly as it is. Edit it to continue."
        }
    }

    private static func sentence(for error: any Error) -> String {
        if case .timedOut? = error as? SnipstopProcessError {
            return "snipstop took too long to answer"
        }
        return "snipstop did not give a usable answer"
    }
}
