@preconcurrency import Foundation

/// Typed failure for a `snipstop export` invocation.
public enum SnipstopProcessError: Error, Equatable, CustomStringConvertible {
    case processFailed(command: [String], exitStatus: Int32, stderr: String)
    case emptyStdout(command: [String], exitStatus: Int32, stderr: String)
    case malformedJSON(command: [String], exitStatus: Int32, stderr: String, reason: String)
    case timedOut(command: [String], seconds: TimeInterval)
    case oversize(command: [String], limitBytes: Int, actualBytes: Int)

    public var description: String {
        switch self {
        case .processFailed(let command, let exitStatus, let stderr):
            return "snipstop command failed (exit \(exitStatus)): "
                + "\(command.joined(separator: " ")). \(stderr)"
        case .emptyStdout(let command, let exitStatus, let stderr):
            return "snipstop command produced empty stdout (exit \(exitStatus)): "
                + "\(command.joined(separator: " ")). \(stderr)"
        case .malformedJSON(let command, let exitStatus, let stderr, let reason):
            return "snipstop command produced malformed JSON (exit \(exitStatus)): "
                + "\(command.joined(separator: " ")). \(reason). \(stderr)"
        case .timedOut(let command, let seconds):
            return "snipstop command timed out after \(Int(seconds))s and was terminated: "
                + command.joined(separator: " ")
        case .oversize(let command, let limitBytes, let actualBytes):
            return "snipstop command output exceeded \(limitBytes) bytes "
                + "(got \(actualBytes)): \(command.joined(separator: " "))"
        }
    }
}

/// Bounds for `snipstop export` output.
public enum SnipstopProcessBounds {
    public static let maximumOutputBytes = 4 * 1024 * 1024
}

/// Foundation-only client for `snipstop export`. Runs off the main thread,
/// never spawns a login shell, caps stdout, and validates strictly.
public final class SnipstopProcessClient: @unchecked Sendable {
    public static let defaultTimeout: TimeInterval = 5
    public static let exportArguments = [
        "export", "--profile", "capture", "--format", "json", "--offsets", "utf16",
    ]

    private let executablePath: String
    private let scope: SnipstopExportScope
    private let environment: [String: String]
    private let timeout: TimeInterval
    private let maximumOutputBytes: Int

    public init(
        executablePath: String,
        scope: SnipstopExportScope = .capture,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        timeout: TimeInterval = SnipstopProcessClient.defaultTimeout,
        maximumOutputBytes: Int = SnipstopProcessBounds.maximumOutputBytes
    ) {
        self.executablePath = executablePath
        self.scope = scope
        self.environment = environment
        self.timeout = timeout
        self.maximumOutputBytes = maximumOutputBytes
    }

    /// Runs the export and returns the validated snapshot.
    public func exportSnapshot() async throws -> SnipstopCatalogSnapshot {
        let document = try await exportDocument()
        return try document.validatedSnapshot(expectedProfile: scope.profile)
    }

    /// Runs the export and returns the decoded document without validation.
    public func exportDocument() async throws -> SnipstopExportDocument {
        let output = try await runExport()
        do {
            return try JSONDecoder().decode(
                SnipstopExportDocument.self, from: output.stdout)
        } catch {
            throw SnipstopProcessError.malformedJSON(
                command: output.command,
                exitStatus: output.exitStatus,
                stderr: bounded(output.stderr),
                reason: String(describing: error)
            )
        }
    }

    private struct ExportOutput: Sendable {
        let command: [String]
        let exitStatus: Int32
        let stdout: Data
        let stderr: String
    }

    private func runExport() async throws -> ExportOutput {
        let command = [executablePath] + scope.arguments
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdoutURL = directory.appendingPathComponent("stdout.json")
        let stderrURL = directory.appendingPathComponent("stderr.txt")
        _ = FileManager.default.createFile(atPath: stdoutURL.path, contents: nil)
        _ = FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
        guard let stdoutHandle = FileHandle(forWritingAtPath: stdoutURL.path),
            let stderrHandle = FileHandle(forWritingAtPath: stderrURL.path)
        else {
            throw SnipstopProcessError.processFailed(
                command: command, exitStatus: -1, stderr: "Unable to open capture files")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = scope.arguments
        process.environment = environment
        process.standardOutput = stdoutHandle
        process.standardError = stderrHandle
        do {
            try process.run()
        } catch {
            try? stdoutHandle.close()
            try? stderrHandle.close()
            throw SnipstopProcessError.processFailed(
                command: command, exitStatus: -1, stderr: String(describing: error))
        }
        do {
            try await waitForExit(process: process, command: command)
        } catch {
            try? stdoutHandle.close()
            try? stderrHandle.close()
            throw error
        }
        try? stdoutHandle.close()
        try? stderrHandle.close()
        let stdout = (try? Data(contentsOf: stdoutURL)) ?? Data()
        let stderrData = (try? Data(contentsOf: stderrURL)) ?? Data()
        let stderr = String(data: stderrData, encoding: .utf8) ?? ""
        let exitStatus = process.terminationStatus
        if stdout.count > maximumOutputBytes {
            throw SnipstopProcessError.oversize(
                command: command, limitBytes: maximumOutputBytes, actualBytes: stdout.count)
        }
        guard exitStatus == 0 else {
            throw SnipstopProcessError.processFailed(
                command: command, exitStatus: exitStatus, stderr: bounded(stderr))
        }
        guard !stdout.isEmpty else {
            throw SnipstopProcessError.emptyStdout(
                command: command, exitStatus: exitStatus, stderr: bounded(stderr))
        }
        return ExportOutput(
            command: command, exitStatus: exitStatus, stdout: stdout, stderr: stderr)
    }

    private func waitForExit(process: Process, command: [String]) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        do {
            while process.isRunning {
                if Date() >= deadline {
                    terminate(process)
                    throw SnipstopProcessError.timedOut(command: command, seconds: timeout)
                }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
        } catch {
            if process.isRunning {
                terminate(process)
            }
            if error is CancellationError {
                throw error
            }
            if let processError = error as? SnipstopProcessError {
                throw processError
            }
            throw SnipstopProcessError.timedOut(command: command, seconds: timeout)
        }
    }

    private func terminate(_ process: Process) {
        if process.isRunning {
            process.terminate()
        }
        let reapDeadline = Date().addingTimeInterval(2)
        while process.isRunning, Date() < reapDeadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
    }

    private func bounded(_ text: String, limit: Int = 4096) -> String {
        guard text.utf8.count > limit else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var bytes = Array(text.utf8.prefix(limit))
        while String(bytes: bytes, encoding: .utf8) == nil, !bytes.isEmpty {
            bytes.removeLast()
        }
        let prefix = String(bytes: bytes, encoding: .utf8) ?? ""
        return prefix.trimmingCharacters(in: .whitespacesAndNewlines) + "..."
    }
}
