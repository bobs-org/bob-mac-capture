import CaptureCore
import Combine
import CoreServices
import Foundation

enum SnipstopCatalogStatus: Equatable {
    case loading
    case ready(count: Int, revision: String)
    case fallback
    case stale(String)

    var diagnosticLine: String {
        switch self {
        case .loading:
            return "Loading Snipstop catalog…"
        case .ready(let count, let revision):
            let shortRevision = String(
                revision.replacingOccurrences(of: "sha256:", with: "").prefix(8))
            return "\(count) snippets · \(shortRevision)"
        case .fallback:
            return "Built-in fallback · -- → —"
        case .stale(let reason):
            return "Snipstop catalog stale · \(reason)"
        }
    }
}

@MainActor
final class SnipstopCatalogStore: ObservableObject {
    @Published private(set) var snapshot: SnipstopCatalogSnapshot
    @Published private(set) var saseScopeSnapshot: SnipstopCatalogSnapshot = .emptySaseScope
    @Published private(set) var status: SnipstopCatalogStatus = .loading
    @Published private(set) var resolvedExecutablePath = "Not resolved"

    private var executableOverride: String
    private var refreshState: SnipstopCatalogRefreshState
    private var saseRefreshState: SnipstopCatalogRefreshState
    private var saseScopeRequested = false
    private var refreshTask: Task<Void, Never>?
    private var watcher: SnipstopConfigWatcher?
    private var watcherStarted = false
    private var panelVisible = false
    private var watcherDirtyWhileHidden = false
    private var liveWaiters: [LiveWaiter] = []
    private let environment: [String: String]
    private let processEnvironment: [String: String]
    private let homeDirectory: URL

    /// A caller of `refreshUntilLive`, and the first refresh that can answer it.
    private struct LiveWaiter {
        let generation: UInt64
        let expectation: SnipstopLiveExpectation
        let continuation: CheckedContinuation<Bool, Never>
    }

    init(
        executableOverride: String = "",
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        initialSnapshot: SnipstopCatalogSnapshot = .fallback,
        initialSaseScopeSnapshot: SnipstopCatalogSnapshot = .emptySaseScope
    ) {
        self.executableOverride = executableOverride
        self.environment = environment
        processEnvironment = SnipstopEnvironmentBuilder(
            homeDirectory: homeDirectory.path, currentEnvironment: environment
        ).build()
        self.homeDirectory = homeDirectory
        snapshot = initialSnapshot
        saseScopeSnapshot = initialSaseScopeSnapshot
        refreshState = SnipstopCatalogRefreshState(
            lastGood: initialSnapshot,
            lastRevision: initialSnapshot.revision
        )
        saseRefreshState = SnipstopCatalogRefreshState(
            lastGood: initialSaseScopeSnapshot,
            lastRevision: initialSaseScopeSnapshot.revision
        )
    }

    var diagnosticLine: String { status.diagnosticLine }

    func start() {
        startWatcherIfNeeded()
        refresh(reason: "launch")
    }

    func stop() {
        refreshTask?.cancel()
        refreshTask = nil
        watcher?.invalidate()
        watcher = nil
        watcherStarted = false
        refreshState.invalidateInFlight()
        saseRefreshState.invalidateInFlight()
        answerLiveWaiters(upTo: .max)
    }

    func updateExecutableOverride(_ value: String) {
        guard value != executableOverride else { return }
        executableOverride = value
        refreshState.reset()
        saseRefreshState.reset()
        refresh(reason: "executable override")
    }

    /// Load the scoped catalog only after Bob supplies a SASE payload. Later
    /// exports share the ordinary config watcher and refresh lifecycle.
    func requestSaseScope() {
        guard !saseScopeRequested else { return }
        saseScopeRequested = true
        refresh(reason: "first sase payload")
    }

    /// The warm catalogs as a New snippet card reads them.
    var cardCatalog: CaptureSnippetCardCatalog {
        CaptureSnippetCardCatalog(
            capture: snapshot, sase: saseScopeSnapshot, isLoading: status == .loading)
    }

    /// A client that saves with the executable and environment the exports use, so both
    /// always see the same catalog.
    func makeAuthoringClient() throws -> SnipstopProcessClient {
        SnipstopProcessClient(
            executablePath: try resolveExecutable(), environment: processEnvironment)
    }

    /// Reads the catalog again and reports whether it now holds a snippet just saved.
    ///
    /// The answer always comes from an export that started after this call, even when
    /// another one is running or the panel is hidden. When it is `false`, the last good
    /// catalog is still in use.
    func refreshUntilLive(_ expectation: SnipstopLiveExpectation) async -> Bool {
        saseScopeRequested = true
        return await withCheckedContinuation { continuation in
            liveWaiters.append(
                LiveWaiter(
                    generation: refreshState.nextGeneration,
                    expectation: expectation,
                    continuation: continuation))
            refresh(reason: "saved snippet")
        }
    }

    private func answerLiveWaiters(upTo generation: UInt64) {
        let answered = liveWaiters.filter { $0.generation <= generation }
        liveWaiters.removeAll { $0.generation <= generation }
        for waiter in answered {
            waiter.continuation.resume(
                returning: waiter.expectation.isMet(
                    capture: snapshot, sase: saseScopeSnapshot))
        }
    }

    private func resolveExecutable() throws -> String {
        try SnipstopExecutableResolver(homeDirectory: homeDirectory)
            .resolve(configuredOverride: executableOverride)
    }

    func refresh(reason: String) {
        guard let generation = refreshState.begin() else { return }
        let saseGeneration = saseScopeRequested ? saseRefreshState.begin() : nil
        status = .loading
        let configResolver = SnipstopConfigPathResolver(
            environment: environment,
            homeDirectory: homeDirectory
        )
        let configURL = configResolver.resolve()
        startWatcherIfNeeded(configURL: configURL)

        let executablePath: String
        do {
            executablePath = try resolveExecutable()
            resolvedExecutablePath = executablePath
        } catch let error as SnipstopResolverError {
            resolvedExecutablePath = "Not resolved"
            if case .executableNotFound = error {
                finish(
                    generation: generation, saseGeneration: saseGeneration,
                    result: .fallback("snipstop unavailable"))
            } else {
                finish(
                    generation: generation, saseGeneration: saseGeneration,
                    result: .failed("executable override is invalid"))
            }
            return
        } catch {
            resolvedExecutablePath = "Not resolved"
            finish(
                generation: generation, saseGeneration: saseGeneration,
                result: .failed("executable could not be resolved"))
            return
        }

        guard configResolver.configExists(at: configURL) else {
            finish(
                generation: generation,
                saseGeneration: saseGeneration,
                result: .fallback("snippets.yml unavailable")
            )
            return
        }

        let environment = processEnvironment
        refreshTask = Task { [weak self] in
            let token = CaptureSignpost.begin(CaptureSignpost.snippetCatalogRefresh)
            let result = await Task.detached(priority: .utility) {
                do {
                    let client = SnipstopProcessClient(
                        executablePath: executablePath,
                        environment: environment
                    )
                    let capture = try await client.exportSnapshot()
                    var sase: SnipstopCatalogSnapshot?
                    if saseGeneration != nil {
                        sase = try? await SnipstopProcessClient(
                            executablePath: executablePath,
                            scope: .sase,
                            environment: environment
                        ).exportSnapshot()
                    }
                    return RefreshResult.available(capture: capture, sase: sase)
                } catch {
                    return RefreshResult.failed(Self.safeFailureSummary(error))
                }
            }.value
            CaptureSignpost.end(token)
            guard let self else { return }
            self.finish(
                generation: generation, saseGeneration: saseGeneration, result: result)
        }
    }

    func panelVisibilityDidChange(_ visible: Bool) {
        panelVisible = visible
        if visible, refreshState.dirty {
            watcherDirtyWhileHidden = false
            refresh(reason: "panel re-show")
        }
    }

    private enum RefreshResult: Sendable {
        case available(capture: SnipstopCatalogSnapshot, sase: SnipstopCatalogSnapshot?)
        case fallback(String)
        case failed(String)
    }

    private func finish(
        generation: UInt64,
        saseGeneration: UInt64?,
        result: RefreshResult
    ) {
        let candidate: SnipstopCatalogSnapshot?
        let revision: String?
        let saseCandidate: SnipstopCatalogSnapshot?
        switch result {
        case .available(let capture, let sase):
            candidate = capture
            revision = capture.revision
            saseCandidate = sase
        case .fallback:
            candidate = .fallback
            revision = "fallback"
            saseCandidate = nil
        case .failed:
            candidate = nil
            revision = nil
            saseCandidate = nil
        }
        let completion = refreshState.complete(
            generation: generation,
            revision: revision,
            snapshot: candidate
        )
        guard completion != .discarded else { return }
        snapshot = refreshState.lastGood ?? .fallback
        if let saseGeneration {
            let saseCompletion = saseRefreshState.complete(
                generation: saseGeneration,
                revision: saseCandidate?.revision,
                snapshot: saseCandidate
            )
            if saseCompletion != .discarded {
                saseScopeSnapshot = saseRefreshState.lastGood ?? .emptySaseScope
            }
        }
        switch result {
        case .available(let loaded, _):
            status = .ready(count: loaded.entries.count, revision: loaded.revision)
        case .fallback:
            status = .fallback
        case .failed(let message):
            status = .stale(message)
        }
        refreshTask = nil
        answerLiveWaiters(upTo: generation)
        if completion == .followUp {
            if panelVisible || !liveWaiters.isEmpty {
                watcherDirtyWhileHidden = false
                refresh(reason: "queued change")
            } else if watcherDirtyWhileHidden {
                refreshState.markDirty()
            } else {
                refresh(reason: "queued change")
            }
        }
    }

    private func startWatcherIfNeeded(configURL: URL? = nil) {
        guard !watcherStarted else { return }
        watcherStarted = true
        let resolver = SnipstopConfigPathResolver(
            environment: environment,
            homeDirectory: homeDirectory
        )
        let watchedURL = configURL ?? resolver.resolve()
        let watcher = SnipstopConfigWatcher(
            configURL: watchedURL,
            onChange: { [weak self] in
                Task { @MainActor in self?.configurationDidChange() }
            }
        )
        self.watcher = watcher
        watcher.start()
    }

    private func configurationDidChange() {
        refreshState.markDirty()
        if panelVisible {
            refresh(reason: "configuration change")
        } else {
            watcherDirtyWhileHidden = true
        }
    }

    private nonisolated static func safeFailureSummary(_ error: Error) -> String {
        if let processError = error as? SnipstopProcessError {
            switch processError {
            case .timedOut:
                return "export timed out"
            case .oversize:
                return "export was too large"
            case .processFailed:
                return "export failed"
            case .emptyStdout:
                return "export returned no data"
            case .malformedJSON:
                return "export data was invalid"
            }
        }
        return "catalog validation failed"
    }
}

private final class SnipstopConfigWatcher {
    private let configURL: URL
    private let onChange: () -> Void
    private let queue = DispatchQueue(label: "org.bobs.bob-mac-capture.snipstop-watcher")
    private var stream: FSEventStreamRef?
    private var watchedRoot: URL?
    private var pendingRefresh: DispatchWorkItem?

    init(configURL: URL, onChange: @escaping () -> Void) {
        self.configURL = configURL
        self.onChange = onChange
    }

    deinit { invalidate() }

    func start() { restartIfNeeded() }

    func invalidate() {
        pendingRefresh?.cancel()
        pendingRefresh = nil
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        watchedRoot = nil
    }

    private func restartIfNeeded() {
        let root = SnipstopConfigPathResolver().deepestExistingDirectory(for: configURL)
        guard root != watchedRoot else { return }
        invalidate()
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<SnipstopConfigWatcher>.fromOpaque(info)
                .takeUnretainedValue()
            watcher.receivedEvents(count: count, rawPaths: paths)
        }
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagNoDefer
                | kFSEventStreamCreateFlagUseCFTypes
        )
        guard
            let created = FSEventStreamCreate(
                kCFAllocatorDefault,
                callback,
                &context,
                [root.path] as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                0.25,
                flags
            )
        else { return }
        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return
        }
        stream = created
        watchedRoot = root
    }

    private func receivedEvents(count: Int, rawPaths: UnsafeMutableRawPointer?) {
        guard count > 0, let rawPaths else { return }
        let paths =
            Unmanaged<NSArray>.fromOpaque(rawPaths)
            .takeUnretainedValue() as? [String] ?? []
        let target = configURL.path
        let parent = configURL.deletingLastPathComponent().path
        guard
            paths.prefix(count).contains(where: { path in
                path == target || path == parent
                    || target.hasPrefix(path.hasSuffix("/") ? path : path + "/")
                    || path.hasPrefix(parent.hasSuffix("/") ? parent : parent + "/")
            })
        else { return }
        queue.async { [weak self] in self?.restartIfNeeded() }
        pendingRefresh?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.onChange() }
        pendingRefresh = item
        queue.asyncAfter(deadline: .now() + 0.25, execute: item)
    }
}
