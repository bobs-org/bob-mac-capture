import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// The length on the wire counts UTF-8 bytes, including when a scalar straddles reads.
struct SaseLspFramer {
    static let maxBody = 8 * 1_024 * 1_024
    private static let maxHeader = 8_192
    private static let delimiter = Data("\r\n\r\n".utf8)
    private var buffer = Data()
    private var length: Int?

    mutating func append(_ bytes: Data) throws -> [Data] {
        buffer.append(bytes)
        var frames: [Data] = []
        while !buffer.isEmpty {
            if length == nil {
                guard let split = buffer.range(of: Self.delimiter) else {
                    if buffer.count > Self.maxHeader { throw SaseLspError.invalidFrame }
                    break
                }
                let header = buffer[..<split.lowerBound]
                guard header.count <= Self.maxHeader,
                    let text = String(data: header, encoding: .ascii)
                else { throw SaseLspError.invalidFrame }
                for line in text.components(separatedBy: "\r\n") {
                    let pair = line.split(separator: ":", maxSplits: 1)
                    guard pair.count == 2 else { throw SaseLspError.invalidFrame }
                    if pair[0].lowercased() == "content-length" {
                        guard length == nil,
                            let count = Int(pair[1].trimmingCharacters(in: .whitespaces)),
                            (1...Self.maxBody).contains(count)
                        else { throw SaseLspError.invalidFrame }
                        length = count
                    }
                }
                guard length != nil else { throw SaseLspError.invalidFrame }
                buffer.removeSubrange(..<split.upperBound)
            }
            guard let count = length, buffer.count >= count else { break }
            frames.append(Data(buffer.prefix(count)))
            buffer.removeFirst(count)
            length = nil
        }
        return frames
    }
}

/// One process lifetime. State and RPC ordering belong to the serial queue. A separate
/// writer keeps deadlines live even when a hung server stops reading its stdin.
final class SaseLspConnection: @unchecked Sendable {
    struct Notice {
        let method: String
        let params: SaseLspObject
    }

    let notices: AsyncStream<Notice>
    private let subscriber: AsyncStream<Notice>.Continuation
    private let queue = DispatchQueue(label: "capture.sase.rpc")
    private let writer = DispatchQueue(label: "capture.sase.stdin")
    private let process = Process()
    private let terminated = DispatchGroup()
    private let input = Pipe()
    private var nextID = 0
    private var pending: [Int: CheckedContinuation<Any, Error>] = [:]
    private var closed = false
    private var logTail = Data()

    var pid: Int32 { process.processIdentifier }
    var stderrTail: Data { queue.sync { logTail } }

    init(executable: String, arguments: [String]) throws {
        (notices, subscriber) = AsyncStream.makeStream()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BobMacCapture-lsp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let stdout = Pipe()
        let stderr = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardInput = input
        process.standardOutput = stdout
        process.standardError = stderr
        terminated.enter()
        process.terminationHandler = { [weak self, terminated] _ in
            try? FileManager.default.removeItem(at: directory)
            terminated.leave()
            self?.disconnect()
        }
        do {
            try process.run()
        } catch {
            terminated.leave()
            try? FileManager.default.removeItem(at: directory)
            throw error
        }

        drain(stderr) { [weak self] bytes in
            guard let self else { return }
            queue.sync {
                self.logTail.append(bytes)
                self.logTail = Data(self.logTail.suffix(16_384))
            }
        }
        var framer = SaseLspFramer()
        drain(stdout, isProtocol: true) { [weak self] bytes in
            for frame in try framer.append(bytes) {
                guard let message = try JSONSerialization.jsonObject(with: frame) as? SaseLspObject,
                    message["jsonrpc"] as? String == "2.0"
                else { throw SaseLspError.invalidFrame }
                self?.queue.sync { self?.receive(message) }
            }
        }
    }

    deinit {
        subscriber.finish()
        if process.isRunning { process.terminate() }
    }

    private func drain(
        _ pipe: Pipe, isProtocol: Bool = false, consume: @escaping (Data) throws -> Void
    ) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            do {
                // FileHandle.read(upToCount:) on Linux waits for a full buffer or EOF.
                // A resident server won't close stdout between replies.
                var buffer = [UInt8](repeating: 0, count: 16_384)
                while true {
                    let count = read(
                        pipe.fileHandleForReading.fileDescriptor, &buffer, buffer.count)
                    if count < 0 && errno == EINTR { continue }
                    guard count > 0 else { break }
                    try consume(Data(buffer.prefix(count)))
                }
                if isProtocol { self?.disconnect() }
            } catch {
                if isProtocol { self?.disconnect(.invalidFrame) }
            }
        }
    }

    func request(
        _ method: String, _ params: Any = NSNull(), timeout: TimeInterval
    ) async throws -> Any {
        let id = queue.sync {
            nextID += 1
            return nextID
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.sync {
                    guard !Task.isCancelled else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    guard !closed else {
                        continuation.resume(throwing: SaseLspError.disconnected)
                        return
                    }
                    pending[id] = continuation
                    send(["jsonrpc": "2.0", "method": method, "id": id, "params": params])
                    queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                        self?.cancel(id, error: SaseLspError.timedOut(method))
                    }
                }
            }
        } onCancel: {
            self.queue.async { self.cancel(id, error: CancellationError()) }
        }
    }

    private func cancel(_ id: Int, error: Error) {
        guard let continuation = pending.removeValue(forKey: id) else { return }
        send(["jsonrpc": "2.0", "method": "$/cancelRequest", "params": ["id": id]])
        continuation.resume(throwing: error)
    }

    func notify(_ method: String, _ params: Any = NSNull()) {
        queue.sync { send(["jsonrpc": "2.0", "method": method, "params": params]) }
    }

    private func receive(_ message: SaseLspObject) {
        guard !closed else { return }
        if let method = message["method"] as? String {
            if let id = message["id"] {
                var response: SaseLspObject = ["jsonrpc": "2.0", "id": id]
                switch method {
                case "workspace/semanticTokens/refresh", "workspace/configuration":
                    response["result"] = NSNull()
                default:
                    response["error"] = ["code": -32_601, "message": "Method not found"]
                }
                send(response)
            } else if let params = message["params"] as? SaseLspObject,
                method == "textDocument/publishDiagnostics" || method == "window/showMessage"
            {
                subscriber.yield(.init(method: method, params: params))
            }
            return
        }
        guard let id = message["id"] as? Int, let reply = pending.removeValue(forKey: id)
        else { return }  // A late response to a cancelled request.
        if let error = message["error"] as? SaseLspObject,
            let code = error["code"] as? Int, let reason = error["message"] as? String
        {
            reply.resume(throwing: SaseLspError.server(code, reason))
        } else if let result = message["result"] {
            reply.resume(returning: result)
        } else {
            reply.resume(throwing: SaseLspError.invalidResponse)
        }
    }

    private func send(_ message: SaseLspObject) {
        guard !closed else { return }
        guard let body = try? JSONSerialization.data(withJSONObject: message),
            body.count <= SaseLspFramer.maxBody
        else {
            finish(.invalidFrame)
            return
        }
        let frame = Data("Content-Length: \(body.count)\r\n\r\n".utf8) + body
        writer.async { [weak self, input] in
            do {
                try Self.write(frame, to: input.fileHandleForWriting)
            } catch {
                self?.disconnect()
            }
        }
    }

    // A server can exit between any two writes. Don't change SIGPIPE policy app-wide.
    private static func write(_ frame: Data, to handle: FileHandle) throws {
        #if canImport(Darwin)
            _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        #elseif canImport(Glibc)
            var signals = sigset_t()
            var previous = sigset_t()
            sigemptyset(&signals)
            sigaddset(&signals, SIGPIPE)
            pthread_sigmask(SIG_BLOCK, &signals, &previous)
            defer {
                var timeout = timespec()
                _ = sigtimedwait(&signals, nil, &timeout)
                pthread_sigmask(SIG_SETMASK, &previous, nil)
            }
        #endif
        try handle.write(contentsOf: frame)
    }

    func shutdown() async {
        _ = try? await request("shutdown", timeout: 0.5)
        queue.sync {
            send(["jsonrpc": "2.0", "method": "exit"])
            finish(.disconnected, grace: 0.3)
        }
        // Let the exit write and temporary-directory cleanup finish before app quit.
        await withCheckedContinuation { done in
            DispatchQueue.global().async { [terminated] in
                _ = terminated.wait(timeout: .now() + 1)
                done.resume()
            }
        }
    }

    func disconnect(_ error: SaseLspError = .disconnected) {
        queue.async { self.finish(error) }
    }

    private func finish(_ error: SaseLspError, grace: TimeInterval = 0) {
        guard !closed else { return }
        closed = true
        for reply in pending.values { reply.resume(throwing: error) }
        pending.removeAll()
        subscriber.finish()
        writer.async { [input] in try? input.fileHandleForWriting.close() }
        queue.asyncAfter(deadline: .now() + grace) { [self] in
            if process.isRunning { process.terminate() }
        }
        queue.asyncAfter(deadline: .now() + grace + 0.3) { [process] in
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}
