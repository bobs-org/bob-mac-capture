@preconcurrency import Foundation

/// Typed failure for a `snipstop` run that gave no usable reply.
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

/// Bounds for `snipstop` output.
public enum SnipstopProcessBounds {
    public static let maximumOutputBytes = 4 * 1024 * 1024
}

/// Foundation-only client for `snipstop`. Runs off the main thread, never spawns a
/// login shell, caps stdout, and validates strictly.
public final class SnipstopProcessClient: @unchecked Sendable {
    public static let defaultTimeout: TimeInterval = 5
    public static let exportArguments = [
        "export", "--profile", "capture", "--format", "json", "--offsets", "utf16",
    ]

    private let scope: SnipstopExportScope
    private let timeout: TimeInterval
    let runner: SnipstopProcessRunner
    let authoringTimeouts: SnipstopAuthoringTimeouts

    /// `timeout` limits exports; `authoringTimeouts` limits everything that writes.
    public init(
        executablePath: String,
        scope: SnipstopExportScope = .capture,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        timeout: TimeInterval = SnipstopProcessClient.defaultTimeout,
        maximumOutputBytes: Int = SnipstopProcessBounds.maximumOutputBytes,
        authoringTimeouts: SnipstopAuthoringTimeouts = SnipstopAuthoringTimeouts()
    ) {
        self.scope = scope
        self.timeout = timeout
        self.authoringTimeouts = authoringTimeouts
        runner = SnipstopProcessRunner(
            executablePath: executablePath,
            environment: environment,
            maximumOutputBytes: maximumOutputBytes
        )
    }

    /// Runs the export and returns the validated snapshot.
    public func exportSnapshot() async throws -> SnipstopCatalogSnapshot {
        let document = try await exportDocument()
        return try document.validatedSnapshot(expectedProfile: scope.profile)
    }

    /// Runs the export and returns the decoded document without validation.
    public func exportDocument() async throws -> SnipstopExportDocument {
        let output = try await runner.run(arguments: scope.arguments, timeout: timeout)
        guard output.exitStatus == 0 else {
            throw output.failure()
        }
        guard !output.stdout.isEmpty else {
            throw SnipstopProcessError.emptyStdout(
                command: output.command, exitStatus: output.exitStatus,
                stderr: output.boundedStderr)
        }
        return try output.decode(SnipstopExportDocument.self)
    }
}
