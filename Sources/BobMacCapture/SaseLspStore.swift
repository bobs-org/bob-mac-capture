import CaptureCore
import Combine
import Foundation

/// One app-owned peer. The parse owns the set of documents, never the cursor,
/// a held preview or a response from a previous analysis.
@MainActor
final class SaseLspStore: ObservableObject {
    struct Recipe {
        var payload: SasePayload
        let route: String?
        let blockID: String?
        var preview: SaseProjectPreview?
        var document: SaseLspDocument?
        var overlay: SaseTokenOverlay?
        var paintedVersion: Int?
        // A notification may reach the main actor before sync returns.
        // Only expose it once the exact same snapshot has been accepted.
        var publication: (version: Int, values: [SaseLspDiagnostic])?
        var diagnostics: [SaseLspDiagnostic] {
            guard let publication, publication.version == document?.version else { return [] }
            return publication.values
        }

        mutating func invalidateDocument() {
            document = nil
            paintedVersion = nil
        }
    }

    @Published private(set) var state: SaseLspState = .stopped
    @Published private(set) var menu: SaseCompletionMenuPresentation?
    private(set) var recipes: [Int: Recipe] = [:]
    private(set) var session: SaseLspSession?
    private(set) var palette: [String] = []
    private(set) var generation: UInt64?
    /// A recipe is waiting for a server that is slow to start.
    private(set) var showsStartNotice = false {
        didSet { if showsStartNotice != oldValue { onMenu?() } }
    }
    var onPaint: (() -> Void)?
    var onMenu: (() -> Void)?
    var onContextChange: (() -> Void)?

    private var enabled: Bool
    private var executableOverride: String
    private let arguments: [String]
    private var events: Task<Void, Never>?
    private var startInterval: CaptureSignpost.IntervalToken?
    private var shutdownTask: Task<Void, Never>?
    private var opened: Set<Int> = []
    private var syncing = false
    private var needsSync = false
    private var tokens: Task<Void, Never>?
    private var warmUpTask: Task<Void, Never>?
    private var completion = SaseCompletionMachine()
    /// The identifier keeps a cancelled worker from releasing its successor.
    private var completionTask:
        (id: UInt64, snapshot: SaseCompletionSnapshot, task: Task<Void, Never>)?
    private var completionID: UInt64 = 0
    private var resolveTask: Task<Void, Never>?
    private var resolvingFor: SaseCompletionIdentity?
    private var prefetch: SaseCompletionPrefetch?
    /// Items whose document a prefetch may have replaced since the last parse.
    private var prefetchedItems: Set<Int> = []
    /// Diagnostics that arrived before the store knew their document.
    private var earlyDiagnostics: [Int: (document: SaseLspDocument, values: [SaseLspDiagnostic])] =
        [:]
    private var acceptTimer: Task<Void, Never>?
    private var acceptHandler: ((SaseCompletionEdit) -> Void)?
    private var acceptedCommands: [SaseLspCommand] = []
    private var noticeTimer: Task<Void, Never>?
    private var backfill: Task<Void, Never>?
    private var bobEnvironment: [String: String] = [:]
    private var projects: [SaseProjectPreview: String] = [:]
    private var cachedSnippetItems: [SaseLspCompletionItem] = []
    private var cachedSnippetItem: Int?
    private var cachedSnippetDocument: SaseLspDocument?

    /// Reserved virtual-document item for the settled existing-block
    /// preview. Payload recipes use their 1-based item ordinals, so this
    /// never collides with the per-item sync lane.
    static let previewDocumentItem = -1
    /// Highlighted spans for the settled block text, in that text's UTF-16
    /// coordinates. Empty while the peer is cold or the text moved on; the
    /// card then shows neutral monospace.
    @Published private(set) var previewSpans: [(range: NSRange, token: SaseLspToken)] = []
    /// The block text `previewSpans` belong to. Nil once the preview lane
    /// closes.
    private(set) var previewHighlightText: String?
    private var previewProject: String?
    private var previewDocument: SaseLspDocument?
    private var previewTask: Task<Void, Never>?

    init(enabled: Bool = true, executableOverride: String = "", arguments: [String] = ["lsp"]) {
        self.enabled = enabled
        self.executableOverride = executableOverride
        self.arguments = arguments
    }

    var status: String {
        switch state {
        case .stopped: return "Not running"
        case .starting: return "Starting…"
        case .ready(let capabilities):
            return capabilities.serverVersion.map { "Ready · sase \($0)" } ?? "Ready"
        case .backingOff(let attempt, _): return "Crashed · backing off (retry \(attempt))"
        case .unavailable(let reason): return "Unavailable · \(reason)"
        }
    }

    func configure(enabled: Bool, executableOverride: String) {
        guard self.enabled != enabled || self.executableOverride != executableOverride else {
            return
        }
        self.enabled = enabled
        self.executableOverride = executableOverride
        restart()
    }

    func setBobEnvironment(_ environment: [String: String]) {
        guard environment != bobEnvironment else { return }
        // Two vaults can have the same locator and revision.
        bobEnvironment = environment
        backfill?.cancel()
        backfill = nil
        projects.removeAll()
    }

    func restart() {
        stop()
        startIfNeeded()
    }

    func shutdown() async {
        stop()
        await shutdownTask?.value
    }

    private func stop() {
        events?.cancel()
        events = nil
        tokens?.cancel()
        tokens = nil
        warmUpTask?.cancel()
        warmUpTask = nil
        acceptedCommands = []
        backfill?.cancel()
        backfill = nil
        previewTask?.cancel()
        previewTask = nil
        previewDocument = nil
        projects.removeAll()
        if let session {
            let previous = shutdownTask
            shutdownTask = Task {
                await previous?.value
                await session.shutdown()
            }
        }
        session = nil
        syncing = false
        needsSync = false
        opened.removeAll()
        prefetch?.cancel()
        prefetch = nil
        prefetchedItems = []
        earlyDiagnostics = [:]
        cachedSnippetItems = []
        cachedSnippetItem = nil
        cachedSnippetDocument = nil
        transition(to: .stopped)
        onContextChange?()
    }

    /// Starts the server once launch has settled, so the first recipe rarely
    /// waits for it. A missing `sase` stays quiet until a recipe needs it.
    func warmUp(after delay: Duration = .seconds(5)) {
        guard enabled, session == nil, warmUpTask == nil else { return }
        warmUpTask = Task(priority: .utility) { [weak self, executableOverride] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let isInstalled = await Task.detached(priority: .utility) {
                (try? SaseExecutableResolver().resolve(
                    configuredOverride: executableOverride)) != nil
            }.value
            guard isInstalled, !Task.isCancelled else { return }
            self?.start()
        }
    }

    private func startIfNeeded() {
        guard !recipes.isEmpty else { return }
        start()
    }

    /// The first recipe and the idle timer share this one guarded path.
    private func start() {
        guard enabled, session == nil else { return }
        warmUpTask?.cancel()
        warmUpTask = nil
        let (stream, sink) = AsyncStream<SaseLspEvent>.makeStream()
        let peer = SaseLspSession(configuredOverride: executableOverride, arguments: arguments) {
            sink.yield($0)
        }
        session = peer
        events = Task { [weak self] in
            for await event in stream {
                guard let self, self.session === peer else { break }
                self.receive(event)
            }
        }
        Task { [weak self, shutdownTask] in
            await shutdownTask?.value
            guard self?.session === peer else { return }
            _ = try? await peer.start()
        }
    }

    private func transition(to next: SaseLspState) {
        if let startInterval {
            CaptureSignpost.end(startInterval)
            self.startInterval = nil
        }
        state = next
        onContextChange?()
        switch next {
        case .starting:
            startInterval = CaptureSignpost.begin(CaptureSignpost.saseLspStart)
        case .ready(let capabilities):
            palette = capabilities.projectTagPalette
            completion.serverReady(triggers: capabilities.triggerCharacters)
            scheduleSync()
            syncPreviewIfNeeded()
        case .backingOff, .stopped, .unavailable:
            let hold: Bool
            if case .backingOff = next { hold = true } else { hold = false }
            if !hold { palette = [] }
            for item in recipes.keys {
                recipes[item]?.invalidateDocument()
                recipes[item]?.publication = nil
                if !hold { recipes[item]?.overlay = nil }
            }
            completion.serverLost(isRestarting: hold)
            if !recipes.isEmpty { onPaint?() }
            // Hold the last-good preview spans, but the document handle
            // dies with the peer; a ready peer re-syncs the stored text.
            previewTask?.cancel()
            previewTask = nil
            previewDocument = nil
        }
        completionDidChange()
    }

    private func receive(_ event: SaseLspEvent) {
        switch event {
        case .state(let next):
            transition(to: next)
        case .reopened(let document):
            if document.item == Self.previewDocumentItem {
                // The session replayed the preview document under a new
                // version after a restart or a project rebind. Retokenize
                // the stored text; spans only publish for that same text.
                previewTask?.cancel()
                previewTask = nil
                previewDocument = document
                requestPreviewTokens()
            }
            // Session replays on restart and rebinds a rejected label itself.
            // Reconcile against the newest parse even if that changed meanwhile.
            if let old = recipes[document.item]?.document, old.version < document.version {
                recipes[document.item]?.invalidateDocument()
                bindDocuments()
                onPaint?()
            }
            scheduleSync()
        case .diagnostics(let document, let diagnostics):
            guard generation != nil, let recipe = recipes[document.item],
                recipe.document == nil || recipe.document == document,
                recipe.payload.text.utf8.elementsEqual(document.text.utf8)
            else {
                earlyDiagnostics[document.item] = (document, diagnostics)
                return
            }
            recipes[document.item]?.publication = (document.version, diagnostics)
            if recipe.document == document, recipe.diagnostics != diagnostics { onPaint?() }
        case .showMessage:
            break
        }
    }

    /// Called before the next Bob parse can finish. Hold paint but disallow
    /// publishing an old RPC result, including after an edit and undo.
    func invalidateAnalysis() {
        generation = nil
    }

    func clear() {
        completion.edited(to: "", caretUTF16: nil, cause: .other)
        completionDidChange()
        clearRecipes()
    }

    private func clearRecipes() {
        acceptedCommands = []
        cachedSnippetItems = []
        cachedSnippetItem = nil
        cachedSnippetDocument = nil
        guard !recipes.isEmpty else { return }
        recipes.removeAll()
        generation = nil
        tokens?.cancel()
        scheduleSync()
        onContextChange?()
    }

    /// Project labels are read from the live virtual document opened by
    /// `sase lsp`; a nil value keeps `#{project}` snippets quarantined.
    func boundProject(for payload: SasePayload) -> String? {
        guard case .ready = state else { return nil }
        return recipes[payload.itemIndex]?.document?.project
    }

    /// Prefer a matching LSP completion's substituted `#{project}` value,
    /// which honors a leading `+project`, then use the bound document label.
    func boundProject(
        for entry: SnipstopExportEntry,
        payload: SasePayload,
        caretUTF16: Int,
        draft: String
    ) -> String? {
        guard case .ready = state, let recipe = recipes[payload.itemIndex],
            let document = recipe.document,
            document.text.utf8.elementsEqual(payload.text.utf8)
        else { return nil }
        if cachedSnippetDocument == document, cachedSnippetItem == payload.itemIndex {
            for item in cachedSnippetItems
            where item.label == entry.trigger
                || item.filterText == entry.trigger
            {
                guard
                    let completion = SaseCompletion.edit(
                        item: item, payload: payload, caretUTF16: caretUTF16, draft: draft),
                    let project = projectReplacement(
                        in: entry.text,
                        inserted: completion.replacementText,
                        structuralPrefix: payload.isTail
                            ? "" : payload.lines.first?.source.structuralPrefix ?? "")
                else { continue }
                return project
            }
        }
        return document.project
    }

    private func projectReplacement(
        in template: String,
        inserted: String,
        structuralPrefix: String
    ) -> String? {
        let indented = SaseLspSnippet.reindent(
            template, structuralPrefix: structuralPrefix)
        let ns = indented as NSString
        let token = "#{project}"
        let range = ns.range(of: token)
        guard range.location != NSNotFound,
            ns.range(
                of: token, options: [],
                range: NSRange(
                    location: NSMaxRange(range), length: ns.length - NSMaxRange(range)
                )
            ).location == NSNotFound
        else { return nil }
        let prefix = ns.substring(to: range.location)
        let suffix = ns.substring(from: NSMaxRange(range))
        let insertedNS = inserted as NSString
        guard insertedNS.length >= prefix.utf16.count + suffix.utf16.count else { return nil }
        let insertedPrefix = insertedNS.substring(to: prefix.utf16.count)
        let insertedSuffix = insertedNS.substring(from: insertedNS.length - suffix.utf16.count)
        guard insertedPrefix == prefix, insertedSuffix == suffix else { return nil }
        let projectRange = NSRange(
            location: prefix.utf16.count,
            length: insertedNS.length - prefix.utf16.count - suffix.utf16.count)
        let project = insertedNS.substring(with: projectRange)
        return project.isEmpty ? nil : project
    }

    /// `caretUTF16` is the editor's caret. When the editor is already ahead of
    /// this parse, the menu waits for the next one.
    func apply(
        _ parse: CaptureParseResponse, generation: UInt64, caretUTF16: Int?,
        isEditorAhead: Bool = false
    ) {
        if !isEditorAhead { completion.parsed(parse, caretUTF16: caretUTF16) }
        defer { bindDocuments() }
        let payloads = SasePayload.all(in: parse)
        guard !payloads.isEmpty else {
            clearRecipes()
            return
        }
        self.generation = generation
        var next: [Int: Recipe] = [:]
        for payload in payloads {
            let index = payload.itemIndex
            let item = parse.items.first { $0.index == index }
            let route = parse.items.isEmpty ? parse.route : item?.route
            let id = parse.items.isEmpty ? parse.blockID : item?.blockID
            if var recipe = recipes[index], recipe.route == route, recipe.blockID == id {
                if !recipe.payload.text.utf8.elementsEqual(payload.text.utf8) {
                    recipe.overlay?.shift(from: recipe.payload.text, to: payload.text)
                    recipe.invalidateDocument()
                }
                recipe.payload = payload
                next[index] = recipe
            } else {
                next[index] = Recipe(payload: payload, route: route, blockID: id)
            }
        }
        recipes = next
        adoptPrefetchedDocument()
        startIfNeeded()
        scheduleSync()
    }

    func settled(_ captures: [CaptureCommandSuccess], generation: UInt64) {
        guard self.generation == generation else { return }
        for (offset, capture) in captures.enumerated() {
            let item = offset + 1
            guard let recipe = recipes[item], let preview = SaseProjectPreview(capture),
                preview.blockID == recipe.blockID, recipe.preview != preview
            else { continue }
            recipes[item]?.preview = preview
            recipes[item]?.invalidateDocument()
            bindDocuments()
            if !recipe.diagnostics.isEmpty { onPaint?() }
            scheduleSync()
        }
    }

    /// A single separate runner consumes only live, resolved targets. Cache
    /// misses and failures as the probed route until the revision changes.
    private func scheduleBackfill() {
        guard generation != nil, case .ready = state, backfill == nil,
            let preview = recipes.values.first(where: { recipe in
                guard let target = recipe.preview, recipe.document != nil else { return false }
                return projects[target] == nil
            })?.preview
        else { return }
        backfill = Task { [weak self, executableOverride, bobEnvironment] in
            let project = try? await preview.project(
                executableOverride: executableOverride, bobEnvironment: bobEnvironment)
            guard let self, !Task.isCancelled else { return }
            self.backfill = nil
            self.projects[preview] = project ?? preview.route
            if let project, project != preview.route {
                for (item, recipe) in self.recipes where recipe.preview == preview {
                    self.recipes[item]?.invalidateDocument()
                    self.bindDocuments()
                    if !recipe.diagnostics.isEmpty { self.onPaint?() }
                }
                self.scheduleSync()
            }
            self.scheduleBackfill()
        }
    }

    /// Serial sync and token workers have separate lifetimes. A slow token
    /// response never delays didChange, didClose or the Bob analysis worker.
    private func scheduleSync() {
        guard let session else { return }
        needsSync = true
        guard !syncing else { return }
        syncing = true
        Task { [weak self] in
            guard let self else { return }
            while self.session === session, self.needsSync {
                self.needsSync = false
                await self.sync(session)
            }
            guard self.session === session else { return }
            self.syncing = false
            self.requestTokens()
            self.scheduleBackfill()
            self.runAcceptedCommands()
        }
    }

    private func sync(_ peer: SaseLspSession) async {
        for item in opened.subtracting(recipes.keys) {
            guard session === peer, recipes[item] == nil else { continue }
            opened.remove(item)
            await peer.close(item: item)
        }
        guard case .ready = state, let generation else { return }
        for item in recipes.keys.sorted() {
            guard session === peer, self.generation == generation, !needsSync,
                let recipe = recipes[item], recipe.document == nil
            else { continue }
            opened.insert(item)
            guard
                let document = try? await peer.sync(
                    item: item, text: recipe.payload.text, project: projectLabel(for: recipe)),
                session === peer, self.generation == generation, !needsSync
            else { continue }
            hold(document)
            bindDocuments()
            onContextChange?()
            if recipes[item]?.diagnostics.isEmpty == false { onPaint?() }
        }
    }

    private func projectLabel(for recipe: Recipe) -> String? {
        if let preview = recipe.preview { return projects[preview] ?? preview.route }
        return recipe.blockID == nil ? recipe.route : nil
    }

    private func hold(_ document: SaseLspDocument) {
        recipes[document.item]?.document = document
        if let early = earlyDiagnostics.removeValue(forKey: document.item),
            early.document == document
        {
            recipes[document.item]?.publication = (document.version, early.values)
        }
    }

    private func requestTokens() {
        guard tokens == nil, !syncing, case .ready = state, let session, let generation,
            let recipe = recipes.values.first(where: {
                $0.document != nil && $0.paintedVersion != $0.document?.version
            }), let document = recipe.document
        else { return }
        tokens = Task { [weak self] in
            let interval = CaptureSignpost.begin(CaptureSignpost.saseLspTokens)
            let result = try? await session.semanticTokens(for: document)
            CaptureSignpost.end(interval)
            guard let self, self.session === session else { return }
            self.tokens = nil
            let item = document.item
            if !Task.isCancelled, self.generation == generation,
                self.recipes[item]?.document == document
            {
                // Never spin on a failed RPC. A changed version retries.
                self.recipes[item]?.paintedVersion = document.version
                if let result {
                    self.recipes[item]?.overlay = SaseTokenOverlay(
                        tokens: result, in: recipe.payload)
                    self.onPaint?()
                }
            }
            self.requestTokens()
        }
    }

    // MARK: Completion

    /// The exact text the menu belongs to.
    var completionDraft: String { completion.draft }
    var hasCompletionSession: Bool { completion.hasSession }
    var isCaretInRecipe: Bool { completion.isCaretInRecipe }
    var completionCaretUTF16: Int? { completion.caretUTF16 }
    var isCompletionSettledForTesting: Bool { completionTask == nil && !syncing && !needsSync }
    func setAcceptLimitForTesting(_ limit: Duration) { completion.acceptLimit = limit }

    /// The live text changed, before Bob has read it.
    func edited(to draft: String, caretUTF16: Int?, cause: SaseCompletionRules.Cause) {
        completion.edited(to: draft, caretUTF16: caretUTF16, cause: cause)
        completionDidChange()
    }

    func caretMoved(to caretUTF16: Int?) {
        completion.moved(to: caretUTF16)
        completionDidChange()
    }

    /// Ctrl+Space.
    func requestCompletion() {
        completion.requestExplicitly()
        completionDidChange()
    }

    /// Escape on visible rows keeps this token quiet.
    func dismissCompletion() {
        completion.dismiss()
        completionDidChange()
    }

    /// Submit, blur, hide, or a panel surface that takes over.
    func endCompletion() {
        completion.end()
        completionDidChange()
    }

    func select(_ index: Int) {
        completion.select(index)
        completionDidChange()
    }

    func moveSelection(by step: Int) {
        completion.moveSelection(by: step)
        completionDidChange()
    }

    /// Whether the selected row owns this key right now.
    func completionAction(
        for key: SaseCompletionRules.Key
    ) -> SaseCompletionRules.KeyAction {
        completion.action(for: key)
    }

    /// Hands the row's edit to `apply`, now or when the reply to this exact
    /// input lands within `acceptLimit`. Until then further accepts do
    /// nothing, and a key or click never becomes anything else.
    func acceptCompletion(_ apply: @escaping (SaseCompletionEdit) -> Void) {
        guard !completion.isAcceptWaiting else { return }
        switch completion.accept() {
        case .none:
            break
        case .edit(let edit):
            apply(edit)
        case .waiting:
            acceptHandler = apply
            acceptTimer = Task { [weak self, limit = completion.acceptLimit] in
                try? await Task.sleep(for: limit)
                guard !Task.isCancelled else { return }
                self?.releaseAccept()
            }
        }
        completionDidChange()
    }

    /// Any key that reaches the editor ends a waiting accept.
    func releaseAccept() {
        guard completion.isAcceptWaiting else { return }
        completion.releaseAccept()
        completionDidChange()
    }

    /// The editor took this edit. Its command runs once the server has the
    /// resulting recipe.
    func didAccept(_ edit: SaseCompletionEdit, caretUTF16: Int?) {
        // Only a parse of the new text may sync from here.
        generation = nil
        if let command = edit.command { acceptedCommands.append(command) }
        edited(to: edit.resultingDraft, caretUTF16: caretUTF16, cause: .other)
    }

    /// Work to start as soon as Bob has read the current draft, or nil when it
    /// will not ask for rows. Never waits for the main thread.
    func prefetchCompletion() -> SaseCompletionPrefetch? {
        guard let session, let expected = completion.expectedRequest,
            let recipe = recipes[expected.document.item], recipe.document == expected.document
        else { return nil }
        prefetchedItems.insert(expected.document.item)
        prefetch = SaseCompletionPrefetch(
            draft: completion.draft, session: session, base: expected.document,
            project: projectLabel(for: recipe), caretUTF16: expected.caretUTF16,
            reason: expected.reason)
        return prefetch
    }

    /// Takes the document a prefetch synced for this same parse. Any other
    /// prefetch may have moved the server on, so the store syncs again.
    private func adoptPrefetchedDocument() {
        let touched = prefetchedItems
        prefetchedItems = []
        for item in touched {
            guard let recipe = recipes[item] else { continue }
            recipes[item]?.invalidateDocument()
            guard let prefetch, prefetch.session === session, let document = prefetch.document,
                document.item == item, projectLabel(for: recipe) == prefetch.project,
                recipe.payload.text.utf8.elementsEqual(document.text.utf8)
            else { continue }
            hold(document)
        }
    }

    private func runAcceptedCommands() {
        guard !acceptedCommands.isEmpty, generation != nil, let session, !recipes.isEmpty,
            recipes.values.allSatisfy({ $0.document != nil })
        else { return }
        let commands = acceptedCommands
        acceptedCommands = []
        Task { for command in commands { try? await session.execute(command) } }
    }

    private func bindDocuments() {
        completion.bound(recipes.compactMapValues(\.document))
        completionDidChange()
    }

    /// Everything that follows from the machine's state, after any change.
    private func completionDidChange() {
        if !completion.isAcceptWaiting {
            acceptTimer?.cancel()
            acceptTimer = nil
            acceptHandler = nil
        }
        if let prefetch,
            !completion.hasSession || !prefetch.draft.utf8.elementsEqual(completion.draft.utf8)
        {
            prefetch.cancel()
            self.prefetch = nil
        }
        if let current = completionTask, !completion.isLive(current.snapshot) {
            current.task.cancel()
            completionTask = nil
        }
        let next = completion.menu
        if menu != next {
            menu = next
            onMenu?()
        }
        updateStartNotice()
        requestRows()
        requestDocumentation()
    }

    private func requestRows() {
        guard let session, let request = completion.nextRequest() else { return }
        completionTask?.task.cancel()
        completionID &+= 1
        let id = completionID
        let snapshot = request.snapshot
        let early = prefetch?.answer(to: request)
        if let items = early?.items {
            completionTask = nil
            return received(items, for: snapshot)
        }
        let task = Task { [weak self] in
            var items: [SaseLspCompletionItem]?
            var isSuperseded = false
            do {
                if let task = early?.task {
                    items = try await task.value
                } else {
                    let interval = CaptureSignpost.begin(CaptureSignpost.saseLspCompletion)
                    defer { CaptureSignpost.end(interval) }
                    let position = snapshot.input.position
                    items = try await session.completion(
                        for: snapshot.document,
                        at: .init(line: position.line, character: position.character),
                        reason: request.reason)
                }
            } catch SaseLspError.superseded, SaseLspError.staleDocument {
                // A newer document is on its way, and with it another request.
                isSuperseded = true
            } catch {}
            guard let self, self.completionTask?.id == id else { return }
            self.completionTask = nil
            guard !isSuperseded else { return }
            self.received(items, for: snapshot)
        }
        completionTask = (id, snapshot, task)
    }

    private func received(_ items: [SaseLspCompletionItem]?, for snapshot: SaseCompletionSnapshot) {
        if let items {
            cachedSnippetItems = items
            cachedSnippetItem = snapshot.document.item
            cachedSnippetDocument = snapshot.document
        }
        let apply = acceptHandler
        let edit = completion.received(items, for: snapshot)
        completionDidChange()
        if let edit { apply?(edit) }
    }

    private func requestDocumentation() {
        guard let resolve = completion.nextResolve(), case .ready(let capabilities) = state,
            capabilities.resolveProvider, let session
        else {
            resolveTask?.cancel()
            resolveTask = nil
            resolvingFor = nil
            return
        }
        let identity = SaseCompletionIdentity(resolve.item)
        guard resolvingFor != identity else { return }
        resolveTask?.cancel()
        resolvingFor = identity
        resolveTask = Task { [weak self] in
            let item = try? await session.resolve(resolve.item)
            guard let self, !Task.isCancelled else { return }
            self.resolveTask = nil
            self.resolvingFor = nil
            self.completion.resolved(resolve, documentation: item?.documentation ?? "")
            self.completionDidChange()
        }
    }

    private func updateStartNotice() {
        guard state == .starting, completion.awaitsStart else {
            noticeTimer?.cancel()
            noticeTimer = nil
            showsStartNotice = false
            return
        }
        guard noticeTimer == nil else { return }
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.showsStartNotice = true
        }
    }

    /// Sync the separate preview virtual document to the settled block
    /// text. One document at a time: a new text drops the old spans so the
    /// card holds neutral monospace until fresh tokens arrive. A text the
    /// peer already shows keeps its spans. No-op while the peer is cold.
    func syncPreview(text: String, project: String?) {
        guard enabled else { return }
        if previewHighlightText != text || previewProject != project {
            previewHighlightText = text
            previewProject = project
            previewDocument = nil
            previewSpans = []
        }
        syncPreviewIfNeeded()
    }

    /// Close the preview document: the card unmounted or the draft moved
    /// on. Spans clear with the text so a later card never wears them.
    func clearPreview() {
        previewTask?.cancel()
        previewTask = nil
        if previewDocument != nil {
            previewDocument = nil
            if let session {
                Task { await session.close(item: Self.previewDocumentItem) }
            }
        }
        previewHighlightText = nil
        previewProject = nil
        previewSpans = []
    }

    private func syncPreviewIfNeeded() {
        guard previewTask == nil, previewDocument == nil,
            let text = previewHighlightText,
            case .ready = state, let session
        else { return }
        let project = previewProject
        previewTask = Task { [weak self] in
            defer { self?.previewTask = nil }
            guard let self, self.previewHighlightText == text else { return }
            guard
                let document = try? await session.sync(
                    item: Self.previewDocumentItem, text: text, project: project),
                !Task.isCancelled, self.session === session,
                self.previewHighlightText == text
            else { return }
            self.previewDocument = document
            let result = (try? await session.semanticTokens(for: document)) ?? []
            guard !Task.isCancelled, self.session === session,
                self.previewDocument == document
            else { return }
            self.previewSpans = Self.previewSpans(result, in: text)
        }
    }

    private func requestPreviewTokens() {
        guard previewTask == nil, let document = previewDocument,
            let text = previewHighlightText,
            case .ready = state, let session
        else { return }
        previewTask = Task { [weak self] in
            defer { self?.previewTask = nil }
            let result = (try? await session.semanticTokens(for: document)) ?? []
            guard !Task.isCancelled, self?.session === session,
                self?.previewDocument == document
            else { return }
            self?.previewSpans = Self.previewSpans(result, in: text)
        }
    }

    private static func previewSpans(
        _ tokens: [SaseLspToken], in text: String
    ) -> [(range: NSRange, token: SaseLspToken)] {
        let ns = text as NSString
        var starts = [0]
        var index = 0
        while index < ns.length {
            if ns.character(at: index) == 0x0A { starts.append(index + 1) }
            index += 1
        }
        return tokens.compactMap { token in
            let range = token.range
            guard range.start.line == range.end.line,
                starts.indices.contains(range.start.line),
                range.start.character >= 0,
                range.end.character >= range.start.character
            else { return nil }
            let base = starts[range.start.line]
            let lineEnd: Int
            if range.start.line + 1 < starts.count {
                lineEnd = starts[range.start.line + 1] - 1
            } else {
                lineEnd = ns.length
            }
            let location = base + range.start.character
            let length = range.end.character - range.start.character
            guard location >= base, location + length <= lineEnd else { return nil }
            return (NSRange(location: location, length: length), token)
        }
    }
}
