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
    private(set) var sessionOpen = false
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
    private var completionTask: Task<Void, Never>?
    private var resolveTask: Task<Void, Never>?
    private var backfill: Task<Void, Never>?
    private var bobEnvironment: [String: String] = [:]
    private var projects: [SaseProjectPreview: String] = [:]
    private var lastItems: [SaseLspCompletionItem] = []
    private var visibleItems: [SaseLspCompletionItem] = []
    private var resolved: [String: String] = [:]
    private var cachedSnippetItems: [SaseLspCompletionItem] = []
    private var cachedSnippetItem: Int?
    private var cachedSnippetDocument: SaseLspDocument?
    private var selectedIndex = 0
    private var query = ""
    private var caretUTF16: Int?
    private var lastItemIndex: Int?
    private var waitingForDocument = false
    private var completionSequence: UInt64 = 0
    private var pendingCompletion: CompletionRequest?
    private var pendingResolve: SaseLspCompletionItem?
    private var resolveSequence: UInt64 = 0

    private struct CompletionRequest {
        let item: Int
        let document: SaseLspDocument
        let position: SaseLspPosition
        let query: String
        let generation: UInt64
        let sequence: UInt64
        let isTail: Bool
    }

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
        completionTask?.cancel()
        completionTask = nil
        resolveTask?.cancel()
        resolveTask = nil
        pendingCompletion = nil
        pendingResolve = nil
        backfill?.cancel()
        backfill = nil
        dismissCompletion()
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
        cachedSnippetItems = []
        cachedSnippetItem = nil
        cachedSnippetDocument = nil
        transition(to: .stopped)
        onContextChange?()
    }

    private func startIfNeeded() {
        guard enabled, !recipes.isEmpty, session == nil else { return }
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
            scheduleSync()
            if let caretUTF16 {
                considerCompletion(caretUTF16: caretUTF16)
            }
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
            if !hold { dismissCompletion() }
            if !recipes.isEmpty { onPaint?() }
            // Hold the last-good preview spans, but the document handle
            // dies with the peer; a ready peer re-syncs the stored text.
            previewTask?.cancel()
            previewTask = nil
            previewDocument = nil
        }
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
                // The session drops a reply for the old version, so an open
                // menu asks again once the new one is in place.
                if sessionOpen, lastItemIndex == document.item { waitingForDocument = true }
                onPaint?()
            }
            scheduleSync()
        case .diagnostics(let document, let diagnostics):
            guard generation != nil, let recipe = recipes[document.item],
                recipe.document == nil || recipe.document == document,
                recipe.payload.text.utf8.elementsEqual(document.text.utf8)
            else { return }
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
        dismissCompletion()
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

    func apply(_ parse: CaptureParseResponse, generation: UInt64) {
        let payloads = SasePayload.all(in: parse)
        guard !payloads.isEmpty else {
            clear()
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
            if self.waitingForDocument, let caret = self.caretUTF16 {
                self.considerCompletion(caretUTF16: caret)
            }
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
            var project = recipe.blockID == nil ? recipe.route : nil
            if let preview = recipe.preview {
                project = projects[preview] ?? preview.route
            }
            opened.insert(item)
            guard
                let document = try? await peer.sync(
                    item: item, text: recipe.payload.text, project: project),
                session === peer, self.generation == generation, !needsSync
            else { continue }
            recipes[item]?.document = document
            onContextChange?()
            if recipes[item]?.diagnostics.isEmpty == false { onPaint?() }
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

    func considerCompletion(caretUTF16: Int, explicit: Bool = false) {
        self.caretUTF16 = caretUTF16
        guard let recipe = recipes.values.first(where: {
            $0.payload.position(atDraftUTF16: caretUTF16) != nil
        }), let position = recipe.payload.position(atDraftUTF16: caretUTF16)
        else {
            dismissCompletion()
            return
        }

        query = SaseCompletion.query(in: recipe.payload, at: position)
        let triggers: [String]
        if case .ready(let capabilities) = state {
            triggers = capabilities.triggerCharacters
        } else {
            triggers = []
        }
        let typed = SaseCompletion.characterBefore(in: recipe.payload, at: position)
        guard
            SaseCompletion.shouldRequest(
                query: query,
                characterBefore: typed,
                triggerCharacters: triggers,
                sessionOpen: sessionOpen,
                explicit: explicit)
        else { return }

        sessionOpen = true
        lastItemIndex = recipe.payload.itemIndex
        if !lastItems.isEmpty {
            visibleItems = SaseCompletion.ranked(
                lastItems, query: query, isTail: recipe.payload.isTail)
            if selectedIndex >= visibleItems.count {
                selectedIndex = 0
            }
        }
        publishMenu()

        guard case .ready = state, let document = recipe.document, let generation else {
            waitingForDocument = true
            return
        }
        waitingForDocument = false
        completionSequence &+= 1
        pendingCompletion = CompletionRequest(
            item: recipe.payload.itemIndex,
            document: document,
            position: SaseLspPosition(line: position.line, character: position.character),
            query: query,
            generation: generation,
            sequence: completionSequence,
            isTail: recipe.payload.isTail
        )
        runCompletion()
    }

    func dismissCompletion() {
        sessionOpen = false
        waitingForDocument = false
        pendingCompletion = nil
        pendingResolve = nil
        completionTask?.cancel()
        completionTask = nil
        resolveTask?.cancel()
        resolveTask = nil
        lastItems = []
        visibleItems = []
        resolved = [:]
        selectedIndex = 0
        query = ""
        lastItemIndex = nil
        if menu != nil {
            menu = nil
            onMenu?()
        }
    }

    func select(_ index: Int?) {
        guard sessionOpen, !visibleItems.isEmpty else { return }
        if let index, visibleItems.indices.contains(index) {
            selectedIndex = index
        }
        publishMenu()
        requestResolve()
    }

    func selectNext() {
        guard sessionOpen, !visibleItems.isEmpty else { return }
        selectedIndex = (selectedIndex + 1) % visibleItems.count
        publishMenu()
        requestResolve()
    }

    func selectPrevious() {
        guard sessionOpen, !visibleItems.isEmpty else { return }
        selectedIndex = (selectedIndex + visibleItems.count - 1) % visibleItems.count
        publishMenu()
        requestResolve()
    }

    func acceptSelected(draft: String) -> SaseCompletionEdit? {
        guard sessionOpen, visibleItems.indices.contains(selectedIndex),
            let itemIndex = lastItemIndex, let recipe = recipes[itemIndex],
            let caretUTF16,
            let edit = SaseCompletion.edit(
                item: visibleItems[selectedIndex],
                payload: recipe.payload,
                caretUTF16: caretUTF16,
                draft: draft
            )
        else { return nil }
        let command = edit.command
        dismissCompletion()
        if let command { execute(command) }
        return edit
    }

    private func execute(_ command: SaseLspCommand) {
        guard let session else { return }
        Task { try? await session.execute(command) }
    }

    private func runCompletion() {
        guard completionTask == nil, let pending = pendingCompletion, let session else { return }
        pendingCompletion = nil
        completionTask = Task { [weak self] in
            let interval = CaptureSignpost.begin(CaptureSignpost.saseLspCompletion)
            let result = try? await session.completion(
                for: pending.document, at: pending.position)
            CaptureSignpost.end(interval)
            guard let self, self.session === session else { return }
            self.completionTask = nil
            if !Task.isCancelled, self.sessionOpen, self.generation == pending.generation,
                self.completionSequence == pending.sequence,
                self.recipes[pending.item]?.document == pending.document
            {
                if let result {
                    if result.isEmpty {
                        self.dismissCompletion()
                    } else {
                        self.lastItems = result
                        self.cachedSnippetItems = result
                        self.cachedSnippetItem = pending.item
                        self.cachedSnippetDocument = pending.document
                        self.lastItemIndex = pending.item
                        self.visibleItems = SaseCompletion.ranked(
                            result, query: pending.query, isTail: pending.isTail)
                        if self.selectedIndex >= self.visibleItems.count {
                            self.selectedIndex = 0
                        }
                        self.publishMenu()
                        self.requestResolve()
                    }
                }
            }
            self.runCompletion()
        }
    }

    private func requestResolve() {
        guard sessionOpen, case .ready(let capabilities) = state, capabilities.resolveProvider,
            visibleItems.indices.contains(selectedIndex)
        else { return }
        let item = visibleItems[selectedIndex]
        if resolved[item.label] != nil {
            publishMenu()
            return
        }
        resolveSequence &+= 1
        pendingResolve = item
        runResolve()
    }

    private func runResolve() {
        guard resolveTask == nil, let item = pendingResolve, let session else { return }
        pendingResolve = nil
        let sequence = resolveSequence
        resolveTask = Task { [weak self] in
            let resolvedItem = try? await session.resolve(item)
            guard let self, self.session === session else { return }
            self.resolveTask = nil
            if !Task.isCancelled, self.sessionOpen, self.resolveSequence == sequence,
                let resolvedItem, let documentation = resolvedItem.documentation
            {
                self.resolved[item.label] = documentation
                self.publishMenu()
            }
            self.runResolve()
        }
    }

    private func publishMenu() {
        guard sessionOpen else {
            if menu != nil {
                menu = nil
                onMenu?()
            }
            return
        }
        let next = SaseCompletion.presentation(
            items: visibleItems,
            selectedIndex: selectedIndex,
            query: query,
            documentation: resolved,
            sessionOpen: true
        )
        if menu != next {
            menu = next
            onMenu?()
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
