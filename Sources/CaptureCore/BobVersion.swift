import Foundation

/// Parses `bob --version` stdout for the capture-panel title.
///
/// The first non-empty line must be `bob <v>` or a bare `<v>`. `<v>` matches
/// `^[0-9]+\.[0-9]+(\.[0-9]+)?([-+][0-9A-Za-z.+-]+)?$` and is at most 32
/// characters. Anything else is unknown: never show a garbled string.
public enum BobVersion {
    private static let pattern = #"^[0-9]+\.[0-9]+(\.[0-9]+)?([-+][0-9A-Za-z.+-]+)?$"#
    private static let maxLength = 32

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
