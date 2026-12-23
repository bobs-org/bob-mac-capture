import Foundation

/// Limits for the commands that save and publish snippets.
public struct SnipstopAuthoringTimeouts: Sendable, Equatable {
    public var check: TimeInterval
    /// Longer than the 10 seconds snipstop gives chezmoi.
    public var save: TimeInterval
    /// Longer than the 75 seconds snipstop gives Git.
    public var publish: TimeInterval

    public init(check: TimeInterval = 5, save: TimeInterval = 15, publish: TimeInterval = 90) {
        self.check = check
        self.save = save
        self.publish = publish
    }
}

/// The snipstop commands a form that saves snippets needs.
///
/// A refusal is a normal reply. These throw only when snipstop gave no usable one:
/// `SnipstopProcessError`, or `CancellationError` for a command that was stopped.
public protocol SnipstopAuthoringClient: Sendable {
    /// Turns plain text into a template that inserts exactly that text.
    func escape(_ text: String) async throws -> SnipstopEscapeReply
    /// Describes a save without doing it.
    func check(_ request: SnipstopSaveRequest) async throws -> SnipstopSaveReply
    /// Runs `add` or `edit`. Cancelling the task does not stop it.
    func save(_ request: SnipstopSaveRequest) async throws -> SnipstopSaveReply
    /// Cancelling the task stops only a dry run.
    func publish(_ request: SnipstopPublishRequest) async throws -> SnipstopPublishReply
}

extension SnipstopProcessClient: SnipstopAuthoringClient {
    public func escape(_ text: String) async throws -> SnipstopEscapeReply {
        try await reply(["escape", "--json", "-"], input: text, timeout: authoringTimeouts.check)
    }

    public func check(_ request: SnipstopSaveRequest) async throws -> SnipstopSaveReply {
        try await reply(
            Self.arguments(for: request, isDryRun: true),
            input: request.text, timeout: authoringTimeouts.check)
    }

    public func save(_ request: SnipstopSaveRequest) async throws -> SnipstopSaveReply {
        try await reply(
            Self.arguments(for: request, isDryRun: false),
            input: request.text, timeout: authoringTimeouts.save, isWrite: true)
    }

    public func publish(_ request: SnipstopPublishRequest) async throws -> SnipstopPublishReply {
        try await reply(
            Self.arguments(for: request),
            timeout: request.isDryRun ? authoringTimeouts.check : authoringTimeouts.publish,
            isWrite: !request.isDryRun)
    }

    /// The text always travels on stdin, so it never shows in a process list and never
    /// reads as an option.
    static func arguments(for request: SnipstopSaveRequest, isDryRun: Bool) -> [String] {
        let options =
            ["--json", "--scope", request.scope.rawValue]
            + (isDryRun ? ["--dry-run"] : [])
            + (request.expectedDigest.map { ["--expected-digest", $0] } ?? [])
        switch request.verb {
        case .add:
            return ["add"] + options + ["--", request.trigger, "-"]
        case .edit:
            return ["edit"] + options + ["--body", "-", "--", request.trigger]
        }
    }

    static func arguments(for request: SnipstopPublishRequest) -> [String] {
        ["publish", "--json"]
            + request.expectedTriggers.map { "--expect=\($0)" }
            + (request.includesEverything ? ["--all"] : [])
            + (request.pushes ? [] : ["--no-push"])
            + (request.isDryRun ? ["--dry-run"] : [])
    }

    private func reply<Reply: Decodable>(
        _ arguments: [String],
        input: String? = nil,
        timeout: TimeInterval,
        isWrite: Bool = false
    ) async throws -> Reply {
        let output = try await runner.run(
            arguments: arguments, input: input, timeout: timeout,
            survivesCancellation: isWrite)
        // Every reply is JSON, whatever the exit status. An older snipstop that does not
        // know the command prints its usage to stderr instead.
        guard !output.stdout.isEmpty else {
            throw output.failure()
        }
        return try output.decode(Reply.self)
    }
}
