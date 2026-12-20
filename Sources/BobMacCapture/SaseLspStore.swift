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
    private(set) var recipes: [Int: Recipe] = [:]
    private(set) var session: SaseLspSession?
    private(set) var palette: [String] = []
    private(set) var generation: UInt64?
    var onPaint: (() -> Void)?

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
    private var backfill: Task<Void, Never>?
    private var bobEnvironment: [String: String] = [:]
    private var projects: [SaseProjectPreview: String] = [:]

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
        backfill?.cancel()
        backfill = nil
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
        transition(to: .stopped)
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
        switch next {
        case .starting:
            startInterval = CaptureSignpost.begin(CaptureSignpost.saseLspStart)
        case .ready(let capabilities):
            palette = capabilities.projectTagPalette
            scheduleSync()
        case .backingOff, .stopped, .unavailable:
            let hold: Bool
            if case .backingOff = next { hold = true } else { hold = false }
            if !hold { palette = [] }
            for item in recipes.keys {
                recipes[item]?.invalidateDocument()
                recipes[item]?.publication = nil
                if !hold { recipes[item]?.overlay = nil }
            }
            if !recipes.isEmpty { onPaint?() }
        }
    }

    private func receive(_ event: SaseLspEvent) {
        switch event {
        case .state(let next):
            transition(to: next)
        case .reopened(let document):
            // Session replays on restart and rebinds a rejected label itself.
            // Reconcile against the newest parse even if that changed meanwhile.
            if let old = recipes[document.item]?.document, old.version < document.version {
                recipes[document.item]?.invalidateDocument()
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
        guard !recipes.isEmpty else { return }
        recipes.removeAll()
        generation = nil
        tokens?.cancel()
        scheduleSync()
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
}
