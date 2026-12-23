import Foundation

/// Why `bob conflicts` gave no list.
public struct ConflictFailure: Error, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// This bob is older than `bob conflicts`: nothing to warn about.
        case unsupported
        /// Bob did not answer. Once is a busy machine, twice in a row is news.
        case passing
        /// Bob answered that it cannot tell. That is news at once.
        case definite
    }

    public let kind: Kind
    public let message: String

    public init(kind: Kind, message: String) {
        self.kind = kind
        self.message = message
    }

    public init(_ error: Error) {
        switch error as? BobClientError {
        case .unsupportedCommand:
            self.init(kind: .unsupported, message: "Upgrade bob to see sync conflicts")
        case .conflictsFailed(_, let message):
            self.init(kind: .definite, message: Self.sentence(message) ?? "Bob reported an error.")
        case .schemaMismatch:
            self.init(
                kind: .definite,
                message: "This bob is newer than the app. Update Bob Mac Capture.")
        case .timedOut:
            self.init(kind: .passing, message: "Bob took too long to answer.")
        case .processFailed(_, _, let stderr):
            self.init(kind: .passing, message: Self.sentence(stderr) ?? "Bob did not answer.")
        default:
            self.init(kind: .passing, message: "Bob did not answer.")
        }
    }

    /// The first line as one sentence, without clap's `error:` lead.
    static func sentence(_ text: String) -> String? {
        var line =
            text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        if line.lowercased().hasPrefix("error:") {
            line = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
        }
        guard let first = line.first, let last = line.last else {
            return nil
        }
        let sentence = first.uppercased() + line.dropFirst()
        return ".!?".contains(last) ? sentence : sentence + "."
    }
}

/// What is known about conflicts right now: the last good list, and whether the
/// checks since then failed. The same rules as Obsidian's Conflict Card, so the
/// two clients agree on when to warn.
public struct ConflictStatus: Equatable, Sendable {
    /// How often to ask again, also with nothing open. That is what notices a
    /// stopped sync, a recovery, or a missed file event.
    public static let pollInterval: TimeInterval = 60
    /// The wait before asking again after a failure.
    public static let retryInterval: TimeInterval = 5
    /// Quick retries stop after this many failures in a row; the poll goes on.
    static let quickRetryFailures = 3

    public private(set) var report: ConflictReport?
    public private(set) var checkedAt: Date?
    public private(set) var failure: ConflictFailure?
    private var failures = 0

    public init() {}

    public mutating func succeed(_ report: ConflictReport, at date: Date) {
        self.report = report
        checkedAt = date
        failure = nil
        failures = 0
    }

    /// Keeps the last good list: an open conflict never goes dark because one
    /// check failed.
    public mutating func fail(_ failure: ConflictFailure) {
        self.failure = failure
        failures += 1
        if failure.kind == .unsupported {
            report = nil
            checkedAt = nil
        }
    }

    public var isUnsupported: Bool {
        failure?.kind == .unsupported
    }

    /// True when a failed check deserves a warning.
    public var isWorrying: Bool {
        switch failure?.kind {
        case nil, .unsupported:
            return false
        case .definite:
            return true
        case .passing:
            return failures > 1
        }
    }

    public var retryDelay: TimeInterval? {
        guard failure != nil, !isUnsupported, failures < Self.quickRetryFailures else {
            return nil
        }
        return Self.retryInterval
    }

    /// Notes whose changes can close or change a listed conflict.
    public var affectedPaths: Set<String> {
        Set(report?.items.map(\.path) ?? [])
    }

    /// One Settings line: the last check, or why there is none.
    public func diagnosticLine(timeZone: TimeZone = .current) -> String {
        if let failure {
            return isUnsupported
                ? failure.message : "Sync conflicts not checked: \(failure.message)"
        }
        guard let report, let checkedAt else {
            return "Sync conflicts haven't been checked yet"
        }
        let result: String
        if report.halted {
            result = "sync stopped"
        } else if report.openCount > 0 {
            result = "\(report.openCount) open"
        } else {
            result = "none open"
        }
        let clock = ConflictAlarm.clock(checkedAt, timeZone: timeZone)
        return "Sync conflicts checked \(clock) · \(result)"
    }
}

/// Which vault changes ask Bob for a new conflict list.
public enum ConflictRefreshFilter {
    /// Where every machine records what its sync set aside and what was answered.
    static let journalDirectory = "_conflicts/journal"

    public static func isRelevant(
        _ batch: VaultChangeBatch,
        vaultRoot: String,
        affectedPaths: Set<String>
    ) -> Bool {
        let missed: VaultChangeFlags = [
            .mustScanSubDirs, .rootChanged, .kernelDropped, .userDropped,
        ]
        if !batch.flags.isDisjoint(with: missed) {
            return true
        }
        let prefix = vaultRoot.hasSuffix("/") ? vaultRoot : vaultRoot + "/"
        return batch.paths.contains { path in
            guard path.hasPrefix(prefix) else {
                return false
            }
            let relative = String(path.dropFirst(prefix.count))
            return relative == journalDirectory
                || relative.hasPrefix(journalDirectory + "/")
                || affectedPaths.contains(relative)
        }
    }
}
