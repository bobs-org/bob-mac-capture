@preconcurrency import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// What one finished `snipstop` run left behind. A non-zero exit is not an error here,
/// because snipstop sends its refusals as JSON beside one.
struct SnipstopProcessOutput: Sendable {
    let command: [String]
    let exitStatus: Int32
    let stdout: Data
    let stderr: String

    /// `stderr`, trimmed and cut to a length that is safe to show.
    var boundedStderr: String {
        let limit = 4096
        guard stderr.utf8.count > limit else {
            return stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Decoding repairs a character cut in half at the limit.
        return String(decoding: stderr.utf8.prefix(limit), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines) + "..."
    }

    func failure() -> SnipstopProcessError {
        .processFailed(command: command, exitStatus: exitStatus, stderr: boundedStderr)
    }

    func decode<Reply: Decodable>(_ type: Reply.Type) throws -> Reply {
        do {
            return try JSONDecoder().decode(type, from: stdout)
        } catch {
            throw SnipstopProcessError.malformedJSON(
                command: command, exitStatus: exitStatus, stderr: boundedStderr,
                reason: String(describing: error))
        }
    }
}

/// Runs `snipstop` for exports and writes alike: off the main thread, without a login
/// shell, with a time limit and a cap on its output.
struct SnipstopProcessRunner: Sendable {
    let executablePath: String
    let environment: [String: String]
    let maximumOutputBytes: Int

    /// Runs one command with `input` on its stdin, or with an empty stdin.
    ///
    /// With `survivesCancellation`, cancelling the calling task does not stop the command.
    /// A write keeps going that way when the view that asked for it goes away.
    func run(
        arguments: [String],
        input: String? = nil,
        timeout: TimeInterval,
        survivesCancellation: Bool = false
    ) async throws -> SnipstopProcessOutput {
        guard survivesCancellation else {
            return try await run(arguments: arguments, input: input, timeout: timeout)
        }
        return try await Task.detached {
            try await run(arguments: arguments, input: input, timeout: timeout)
        }.value
    }

    private func run(
        arguments: [String], input: String?, timeout: TimeInterval
    ) async throws -> SnipstopProcessOutput {
        let command = [executablePath] + arguments
        let failed = { (error: Error) in
            SnipstopProcessError.processFailed(
                command: command, exitStatus: -1, stderr: String(describing: error))
        }
        let files: Files
        do {
            files = try Files(input: input ?? "")
        } catch {
            throw failed(error)
        }
        defer { files.remove() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.environment = environment
        process.standardInput = files.stdin
        process.standardOutput = files.stdout
        process.standardError = files.stderr
        do {
            try process.run()
        } catch {
            throw failed(error)
        }
        try await waitForExit(process: process, command: command, timeout: timeout)

        let stdout = files.contents(of: Files.stdoutName)
        guard stdout.count <= maximumOutputBytes else {
            throw SnipstopProcessError.oversize(
                command: command, limitBytes: maximumOutputBytes, actualBytes: stdout.count)
        }
        return SnipstopProcessOutput(
            command: command,
            exitStatus: process.terminationStatus,
            stdout: stdout,
            stderr: String(decoding: files.contents(of: Files.stderrName), as: UTF8.self)
        )
    }

    private func waitForExit(
        process: Process, command: [String], timeout: TimeInterval
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning {
            guard Date() < deadline else {
                stop(process)
                throw SnipstopProcessError.timedOut(command: command, seconds: timeout)
            }
            do {
                try await Task.sleep(nanoseconds: 10_000_000)
            } catch {
                stop(process)
                throw error
            }
        }
    }

    private func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let deadline = Date().addingTimeInterval(2)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
        }
    }

    /// The three standard streams of one run, as files rather than pipes: nothing blocks
    /// on a full buffer, a child that exits without reading its input raises no SIGPIPE,
    /// and a grandchild that keeps the output open cannot hold up the reply.
    private struct Files {
        static let stdoutName = "stdout.json"
        static let stderrName = "stderr.txt"

        let directory: URL
        let stdin: FileHandle
        let stdout: FileHandle
        let stderr: FileHandle

        init(input: String) throws {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            do {
                func create(_ name: String, _ text: String = "") throws -> URL {
                    let url = directory.appendingPathComponent(name)
                    try Data(text.utf8).write(to: url)
                    return url
                }
                stdin = try FileHandle(forReadingFrom: create("stdin.txt", input))
                stdout = try FileHandle(forWritingTo: create(Self.stdoutName))
                stderr = try FileHandle(forWritingTo: create(Self.stderrName))
            } catch {
                try? FileManager.default.removeItem(at: directory)
                throw error
            }
            self.directory = directory
        }

        func contents(of name: String) -> Data {
            (try? Data(contentsOf: directory.appendingPathComponent(name))) ?? Data()
        }

        func remove() {
            for handle in [stdin, stdout, stderr] {
                try? handle.close()
            }
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
