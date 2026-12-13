import Foundation

/// Parses `bob --version` stdout for the capture-panel title.
///
/// The first non-empty line must be `bob <v>` or a bare `<v>`. `<v>` matches
/// `^[0-9]+\.[0-9]+(\.[0-9]+)?([-+][0-9A-Za-z.+-]+)?$` and is at most 64
/// characters. Anything else is unknown: never show a garbled string.
public enum BobVersion {
    private static let pattern = #"^[0-9]+\.[0-9]+(\.[0-9]+)?([-+][0-9A-Za-z.+-]+)?$"#
    private static let maxLength = 64

    public static func parse(stdout: String) -> String? {
        let line = stdout.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        guard let line else {
            return nil
        }
        let candidate: String
        if line.hasPrefix("bob ") {
            candidate = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
        } else {
            candidate = line
        }
        guard !candidate.isEmpty, candidate.count <= maxLength else {
            return nil
        }
        guard let match = candidate.range(of: pattern, options: .regularExpression),
            match == candidate.startIndex..<candidate.endIndex
        else {
            return nil
        }
        return candidate
    }
}

/// A commit-stamped display version split into its honest parts.
///
/// Grammar (SHA is 7 to 40 hex characters):
/// `0.8.0` (clean, exactly at the tag), `0.8.0+130.g9b60a31`,
/// `0.8.0+130.g9b60a31.dirty`, `0.8.0+g9b60a31`, `0.8.0+unstamped`.
/// Anything else that `BobVersion.parse` accepts (a legacy prerelease or
/// build suffix) is kept whole as a plain base with no warning.
public struct DisplayVersion: Equatable, Sendable {
    private static let stampedBuildPattern = #"^([0-9]+)\.g([0-9a-fA-F]{7,40})$"#
    private static let shaOnlyBuildPattern = #"^g([0-9a-fA-F]{7,40})$"#

    /// The release number, or the whole raw string for unrecognized builds.
    public let base: String
    /// Commits past the release tag, when the stamp names one.
    public let commitCount: Int?
    /// The built commit, when the stamp names one.
    public let sha: String?
    /// The tree or the inputs were dirty when this build was stamped.
    public let isDirty: Bool
    /// No commit was knowable when this build was stamped.
    public let isUnstamped: Bool

    public static func parse(_ version: String) -> DisplayVersion? {
        guard !version.isEmpty else {
            return nil
        }
        var rest = version
        var isDirty = false
        if rest.hasSuffix(".dirty") {
            isDirty = true
            rest = String(rest.dropLast(".dirty".count))
        }
        if rest.hasSuffix("+unstamped") {
            let base = String(rest.dropLast("+unstamped".count))
            guard !base.isEmpty else {
                return nil
            }
            return DisplayVersion(
                base: base,
                commitCount: nil,
                sha: nil,
                isDirty: isDirty,
                isUnstamped: true
            )
        }
        guard let plus = rest.firstIndex(of: "+") else {
            return DisplayVersion(
                base: rest,
                commitCount: nil,
                sha: nil,
                isDirty: isDirty,
                isUnstamped: false
            )
        }
        let base = String(rest[..<plus])
        let build = String(rest[rest.index(after: plus)...])
        guard !base.isEmpty, !build.isEmpty else {
            return nil
        }
        if let match = build.range(
            of: stampedBuildPattern,
            options: .regularExpression
        ), match == build.startIndex..<build.endIndex {
            let countText = build.prefix(while: { $0 != "." }).description
            let shaStart = build.index(
                build.startIndex,
                offsetBy: countText.count + 2
            )
            let sha = build.suffix(from: shaStart).description
            return DisplayVersion(
                base: base,
                commitCount: Int(countText),
                sha: sha,
                isDirty: isDirty,
                isUnstamped: false
            )
        }
        if let match = build.range(
            of: shaOnlyBuildPattern,
            options: .regularExpression
        ), match == build.startIndex..<build.endIndex {
            return DisplayVersion(
                base: base,
                commitCount: nil,
                sha: String(build.dropFirst()),
                isDirty: isDirty,
                isUnstamped: false
            )
        }
        return DisplayVersion(
            base: rest,
            commitCount: nil,
            sha: nil,
            isDirty: isDirty,
            isUnstamped: false
        )
    }

    /// Names one clean commit: not dirty, not unstamped. A bare tagged base
    /// (`0.8.0`) counts: the tag is the commit.
    public var isCleanCommit: Bool {
        !isDirty && !isUnstamped
    }

    /// Visible text without the warning token: `0.8.0+130.g9b60a31`,
    /// `0.8.0+g9b60a31`, `0.8.0`, or the raw string for legacy builds.
    public var mainText: String {
        guard let sha else {
            return base
        }
        if let commitCount {
            return "\(base)+\(commitCount).g\(sha)"
        }
        return "\(base)+g\(sha)"
    }

    /// `mainText` with the commit count dropped for narrow space. The SHA is
    /// never dropped.
    public var compactMainText: String {
        guard let sha else {
            return mainText
        }
        return "\(base)+g\(sha)"
    }

    /// The trailing warning token (`.dirty`, `+unstamped`), or nil when the
    /// whole main text uses the normal version color.
    public var warningToken: String? {
        if isDirty {
            return ".dirty"
        }
        if isUnstamped {
            return "+unstamped"
        }
        return nil
    }

    /// Spoken words for the version, never spelling the hash: `0.8.0 plus
    /// 130 commits`, `0.8.0 plus 130 commits, uncommitted changes`,
    /// `0.8.0 unstamped build`, or the bare base.
    public var spoken: String {
        if isUnstamped {
            return "\(base) unstamped build"
        }
        var words = base
        if let commitCount {
            words += commitCount == 1 ? " plus 1 commit" : " plus \(commitCount) commits"
        }
        if isDirty {
            words += ", uncommitted changes"
        }
        return words
    }
}
