import Foundation

public enum SaseLspState: Equatable, Sendable {
    case stopped
    case starting
    case ready(SaseLspCapabilities)
    case backingOff(attempt: Int, delay: TimeInterval)
    case unavailable(String)
}

public enum SaseLspEvent: Sendable {
    case state(SaseLspState)
    case reopened(SaseLspDocument)
    case diagnostics(SaseLspDocument, [SaseLspDiagnostic])
    case showMessage(type: Int, message: String)
}

/// One lazy peer shared by draft and preview documents. The subscriber runs off the
/// main actor. Cancelling a request's Swift task also cancels the RPC.
public actor SaseLspSession {
    public private(set) var state: SaseLspState = .stopped {
        didSet { onEvent(.state(state)) }
    }
    public var processIdentifier: Int32? { peer?.pid }
    public var capabilities: SaseLspCapabilities? {
        if case .ready(let value) = state { return value }
        return nil
    }

    private let configuredOverride: String?
    private let arguments: [String]
    private let restartDelays: [TimeInterval]
    private let onEvent: @Sendable (SaseLspEvent) -> Void
    private var peer: SaseLspConnection?
    private var startup: Task<SaseLspCapabilities, Error>?
    private var failures = 0
    private var documents = SaseLspDocuments()
    private var completions: [Int: (id: UInt64, task: Task<[SaseLspCompletionItem], Error>)] = [:]
    private var completionID: UInt64 = 0

    public init(
        configuredOverride: String? = nil, arguments: [String] = ["lsp"],
        restartDelays: [TimeInterval] = [0.25, 0.5, 1],
        onEvent: @escaping @Sendable (SaseLspEvent) -> Void = { _ in }
    ) {
        self.configuredOverride = configuredOverride
        self.arguments = arguments
        self.restartDelays = restartDelays
        self.onEvent = onEvent
    }

    @discardableResult
    public func start() async throws -> SaseLspCapabilities {
        if let capabilities { return capabilities }
        if let startup { return try await startup.value }
        if case .unavailable = state { throw SaseLspError.restartLimit }
        let task = Task { try await launch() }
        startup = task
        return try await task.value
    }

    private func launch() async throws -> SaseLspCapabilities {
        try Task.checkCancellation()
        state = .starting
        let connection: SaseLspConnection
        do {
            let executable = try SaseExecutableResolver().resolve(
                configuredOverride: configuredOverride)
            connection = try SaseLspConnection(executable: executable, arguments: arguments)
        } catch {
            startup = nil
            state = .unavailable(error.localizedDescription)
            throw error
        }
        peer = connection
        do {
            let result = try await connection.request(
                "initialize", Self.initializeParams, timeout: 15)
            guard peer === connection else { throw SaseLspError.disconnected }
            let capabilities = try SaseLspCapabilities(result)
            connection.notify("initialized", SaseLspObject())
            let reopened = documents.replay(on: connection)
            startup = nil
            state = .ready(capabilities)
            for document in reopened { onEvent(.reopened(document)) }
            observe(connection)
            return capabilities
        } catch {
            connection.disconnect()
            lost(connection)
            throw error
        }
    }

    private static var initializeParams: SaseLspObject {
        let tokens: SaseLspObject = [
            "requests": ["full": true], "formats": ["relative"],
            "tokenTypes": [
                "namespace", "string", "number", "type", "function", "macro", "parameter",
                "operator", "keyword", "saseProjectTag",
            ],
            "tokenModifiers": [
                "documentation", "deprecated", "sigil", "unknown", "disabled",
                "alternation", "separator",
            ] + (0..<18).map { "accent\($0)" },
        ]
        let textDocument: SaseLspObject = [
            "completion": ["completionItem": ["snippetSupport": true]],
            "semanticTokens": tokens,
            "publishDiagnostics": ["versionSupport": true],
        ]
        return [
            "processId": ProcessInfo.processInfo.processIdentifier,
            "rootUri": NSNull(), "capabilities": ["textDocument": textDocument],
        ]
    }

    private func observe(_ connection: SaseLspConnection) {
        let notices = connection.notices
        Task { [weak self, weak connection] in
            for await notice in notices {
                guard let self, let connection else { return }
                await self.receive(notice, from: connection)
            }
            if let connection { await self?.lost(connection) }
        }
    }

    private func lost(_ connection: SaseLspConnection) {
        guard peer === connection else { return }
        peer = nil
        startup = nil
        guard failures < restartDelays.count else {
            state = .unavailable("sase lsp stopped repeatedly. Restart to try again.")
            return
        }
        let delay = restartDelays[failures]
        failures += 1
        state = .backingOff(attempt: failures, delay: delay)
        startup = Task {
            try await Task.sleep(for: .seconds(delay))
            return try await launch()
        }
    }

    @discardableResult
    public func reset() async throws -> SaseLspCapabilities {
        await stop(keepDocuments: true)
        return try await start()
    }

    public func shutdown() async {
        await stop(keepDocuments: false)
    }

    private func stop(keepDocuments: Bool) async {
        let current = peer
        peer = nil
        startup?.cancel()
        startup = nil
        failures = 0
        state = .stopped
        if !keepDocuments {
            for item in documents.open.keys { documents.close(current, item: item) }
        }
        await current?.shutdown()
    }

    public func document(item: Int) -> SaseLspDocument? { documents.open[item] }

    @discardableResult
    public func sync(item: Int, text: String, project: String? = nil) throws -> SaseLspDocument {
        guard let peer, capabilities != nil else { throw SaseLspError.disconnected }
        let previous = documents.open[item]?.version
        let document = documents.sync(peer, item: item, text: text, project: project)
        if document.version != previous { supersedeCompletion(item: item) }
        return document
    }

    /// The same, for text read off the main thread. A late or cancelled call
    /// never replaces a document newer than `previous`.
    public func sync(
        _ text: String, project: String?, replacing previous: SaseLspDocument
    ) throws -> SaseLspDocument {
        try Task.checkCancellation()
        guard documents.open[previous.item] == previous else { throw SaseLspError.staleDocument }
        return try sync(item: previous.item, text: text, project: project)
    }

    public func close(item: Int) {
        supersedeCompletion(item: item)
        documents.close(peer, item: item)
    }

    /// Its reply could only be dropped as stale. Free the caller now instead
    /// of making newer typing wait for a slow list or its timeout.
    private func supersedeCompletion(item: Int) {
        completions.removeValue(forKey: item)?.task.cancel()
    }

    private func receive(_ notice: SaseLspConnection.Notice, from connection: SaseLspConnection) {
        guard peer === connection else { return }
        let params = notice.params
        if notice.method == "window/showMessage" {
            if let type = params["type"] as? Int, let message = params["message"] as? String {
                onEvent(.showMessage(type: type, message: message))
            }
            return
        }
        guard let uri = params["uri"] as? String,
            let document = documents.open.values.first(where: { $0.uri == uri }),
            let entries = params["diagnostics"] as? [SaseLspObject]
        else { return }
        if let version = params["version"] as? Int, version != document.version { return }
        let diagnostics = entries.compactMap(SaseLspDiagnostic.init)
        if let project = document.project,
            diagnostics.contains(where: { $0.code == "invalid_virtual_project" })
        {
            for updated in documents.reject(project, on: connection) {
                supersedeCompletion(item: updated.item)
                onEvent(.reopened(updated))
            }
        } else {
            onEvent(.diagnostics(document, diagnostics))
        }
    }

    private func request(
        _ method: String, document: SaseLspDocument, position: SaseLspPosition? = nil,
        context: SaseLspObject? = nil, timeout: TimeInterval = 5
    ) async throws -> Any {
        guard let peer, capabilities != nil else { throw SaseLspError.disconnected }
        guard documents.open[document.item] == document else { throw SaseLspError.staleDocument }
        var params: SaseLspObject = ["textDocument": document.identifier]
        params["position"] = position?.json
        params["context"] = context
        let result = try await peer.request(method, params, timeout: timeout)
        guard self.peer === peer, documents.open[document.item] == document else {
            throw SaseLspError.staleDocument
        }
        return result
    }

    public func semanticTokens(for document: SaseLspDocument) async throws -> [SaseLspToken] {
        guard let capabilities else { throw SaseLspError.disconnected }
        let result = try await request("textDocument/semanticTokens/full", document: document)
        return try capabilities.tokens(from: result)
    }

    /// At most one completion per document is in flight. A newer one, or a newer
    /// document version, ends this call with `superseded`. Without `reason` the
    /// server sees no context at all.
    public func completion(
        for document: SaseLspDocument, at position: SaseLspPosition,
        reason: SaseCompletionRequest? = nil
    ) async throws -> [SaseLspCompletionItem] {
        guard documents.open[document.item] == document else { throw SaseLspError.staleDocument }
        supersedeCompletion(item: document.item)
        completionID &+= 1
        let id = completionID
        let task = Task {
            let result = try await request(
                "textDocument/completion", document: document, position: position,
                context: reason?.context, timeout: 10)
            return try SaseLspCompletionItem.decode(result)
        }
        completions[document.item] = (id, task)
        defer { if completions[document.item]?.id == id { completions[document.item] = nil } }
        do {
            return try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
        } catch is CancellationError {
            if Task.isCancelled { throw CancellationError() }
            throw SaseLspError.superseded
        }
    }

    public func hover(
        for document: SaseLspDocument, at position: SaseLspPosition
    ) async throws -> SaseLspHover? {
        let result = try await request("textDocument/hover", document: document, position: position)
        return SaseLspHover(result)
    }

    public func resolve(_ item: SaseLspCompletionItem) async throws -> SaseLspCompletionItem {
        guard let peer, let capabilities else { throw SaseLspError.disconnected }
        guard capabilities.resolveProvider else { return item }
        let result = try await peer.request("completionItem/resolve", item.original, timeout: 5)
        guard let object = result as? SaseLspObject, let resolved = SaseLspCompletionItem(object)
        else { throw SaseLspError.invalidResponse }
        return resolved
    }

    public func execute(_ command: SaseLspCommand) async throws {
        guard let peer, capabilities != nil else { throw SaseLspError.disconnected }
        let params: SaseLspObject = ["command": command.command, "arguments": command.arguments]
        _ = try await peer.request("workspace/executeCommand", params, timeout: 5)
    }
}
