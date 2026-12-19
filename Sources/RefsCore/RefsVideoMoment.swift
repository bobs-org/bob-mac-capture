import Foundation

/// Pure YouTube moment parsing for the Copy card's `V` ("Video moment…")
/// entry mode. The entry accepts a timestamp (`1:23`, `1:02:03`, `83`,
/// `83s`, `2m30s`, `1h2m3s`) or a YouTube URL for the same video (with an
/// optional `t`/`start` offset), and produces the Markdown the card copies:
/// `[1:23](https://www.youtube.com/watch?v=<ID>&t=83s)`.
public enum RefsVideoMoment {
    /// A successful parse: either a timestamped moment link or, for a
    /// matching YouTube URL without an offset, the canonical watch URL.
    public enum Outcome: Equatable, Sendable {
        case moment(markdown: String)
        case plainURL(text: String)
    }

    /// Why a draft was rejected. Messages are card-facing.
    public enum Failure: Equatable, Sendable, Error {
        case empty
        case badTimestamp
        case differentVideo

        public var message: String {
            switch self {
            case .empty:
                return "Type a timestamp like 1:23, or paste a YouTube link — esc cancels"
            case .badTimestamp:
                return "Use 1:23, 1:02:03, seconds, or 1h2m3s — esc cancels"
            case .differentVideo:
                return "That link is for a different video — esc cancels"
            }
        }
    }

    /// Parses one entry draft against the item's source URL.
    public static func parse(draft: String, itemURL: String) -> Result<Outcome, Failure> {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.empty)
        }
        guard let itemID = videoID(from: itemURL) else {
            return .failure(.badTimestamp)
        }
        if let seconds = parseTimestamp(trimmed) {
            guard seconds > 0 else {
                return .failure(.badTimestamp)
            }
            return .success(.moment(markdown: momentMarkdown(seconds: seconds, videoID: itemID)))
        }
        guard let inputID = videoID(from: trimmed) else {
            return .failure(.badTimestamp)
        }
        guard inputID == itemID else {
            return .failure(.differentVideo)
        }
        if let seconds = offset(from: trimmed), seconds > 0 {
            return .success(.moment(markdown: momentMarkdown(seconds: seconds, videoID: itemID)))
        }
        if offsetPresent(in: trimmed) {
            return .failure(.badTimestamp)
        }
        return .success(.plainURL(text: canonicalWatchURL(videoID: itemID)))
    }

    /// The `M:SS` / `H:MM:SS` label for a moment, matching bob-cli's
    /// `format_timestamp`.
    public static func formatLabel(seconds: Int) -> String {
        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        let secs = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// The first usable `http(s)` URL on an item, or nil.
    public static func sourceURL(for item: RefItem) -> String? {
        item.urls.first(where: { !$0.isEmpty }).flatMap { usableURL($0) }
    }

    // MARK: - Timestamps

    /// Parses `83`, `83s`, `1:23`, `1:02:03`, `2m30s`, and `1h2m3s` into
    /// seconds. Returns nil for anything else, including `0`.
    public static func parseTimestamp(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        if trimmed.contains(":") {
            return parseColonTimestamp(trimmed)
        }
        return parseSuffixTimestamp(trimmed)
    }

    private static func parseColonTimestamp(_ text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard (2...3).contains(parts.count) else {
            return nil
        }
        var values: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isNumber), let value = Int(part) else {
                return nil
            }
            values.append(value)
        }
        // Minutes and seconds run 00–59; hours are unbounded.
        for value in values.dropFirst() {
            guard value < 60 else {
                return nil
            }
        }
        let seconds: Int
        if values.count == 2 {
            seconds = values[0] * 60 + values[1]
        } else {
            seconds = values[0] * 3_600 + values[1] * 60 + values[2]
        }
        return seconds > 0 ? seconds : nil
    }

    private static func parseSuffixTimestamp(_ text: String) -> Int? {
        // Lone seconds (`83`, `83s`) or clock words (`2m30s`, `1h2m3s`).
        // A bare number after `h`/`m` is rejected (`1h30` wants `1h30s`).
        var rest = text
        var hours = 0
        var minutes = 0
        var seconds: Int?
        var seenAny = false
        if let match = matchPrefixDesignator(&rest, designator: "h") {
            hours = match
            seenAny = true
        }
        if let match = matchPrefixDesignator(&rest, designator: "m") {
            minutes = match
            seenAny = true
        }
        if !rest.isEmpty {
            let digits: String
            if rest.hasSuffix("s") {
                digits = String(rest.dropLast())
            } else if !seenAny {
                digits = rest
            } else {
                return nil
            }
            seenAny = true
            guard !digits.isEmpty, digits.allSatisfy(\.isNumber), let value = Int(digits) else {
                return nil
            }
            seconds = value
        }
        guard seenAny else {
            return nil
        }
        let total = hours * 3_600 + minutes * 60 + (seconds ?? 0)
        return total > 0 ? total : nil
    }

    /// Consumes a leading `<digits><designator>` clock word (`1h`, `2m`),
    /// leaving the remainder behind.
    private static func matchPrefixDesignator(
        _ rest: inout String, designator: Character
    ) -> Int? {
        guard let range = rest.range(of: "^[0-9]+\(designator)", options: .regularExpression) else {
            return nil
        }
        let word = String(rest[range])
        rest = String(rest[range.upperBound...])
        guard let value = Int(word.dropLast()) else {
            return nil
        }
        return value
    }

    // MARK: - YouTube URLs

    /// Extracts the 11-char video ID from a YouTube watch, Shorts, live,
    /// embed, `/v/`, or `youtu.be` URL. Case-preserving; nil otherwise.
    public static func videoID(from text: String) -> String? {
        guard let components = URLComponents(
            string: text.trimmingCharacters(in: .whitespacesAndNewlines)
        ),
            let host = components.host?.lowercased(),
            let scheme = components.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            host != "music.youtube.com" && !host.hasSuffix(".music.youtube.com")
        else {
            return nil
        }
        let path = components.path
        if host == "youtu.be" {
            let first = path.split(separator: "/").first.map(String.init) ?? ""
            return validID(first)
        }
        guard host == "youtube.com" || host.hasSuffix(".youtube.com")
            || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com")
        else {
            return nil
        }
        if path == "/watch",
            let id = components.queryItems?.first(where: { $0.name == "v" })?.value
        {
            return validID(id)
        }
        let segments = path.split(separator: "/").map(String.init)
        guard segments.count >= 2 else {
            return nil
        }
        switch segments[0] {
        case "shorts", "live", "embed", "v":
            return validID(segments[1])
        default:
            return nil
        }
    }

    private static func validID(_ value: String) -> String? {
        guard value.count == 11,
            value.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        else {
            return nil
        }
        return value
    }

    /// The `t`/`start` offset on a YouTube URL, in seconds. Accepts `83`,
    /// `83s`, and `1m23s` forms in the query or fragment.
    public static func offset(from text: String) -> Int? {
        guard let components = URLComponents(
            string: text.trimmingCharacters(in: .whitespacesAndNewlines)
        ) else {
            return nil
        }
        var candidates: [String] = []
        if let items = components.queryItems {
            candidates += items.filter { $0.name == "t" || $0.name == "start" }.compactMap(\.value)
        }
        let fragment = components.fragment ?? ""
        if let range = fragment.range(of: "(?:^|[?&])t=([^&]*)", options: .regularExpression) {
            let pair = String(fragment[range]).split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 {
                candidates.append(pair[1])
            }
        }
        for candidate in candidates {
            if let seconds = parseSuffixTimestamp(candidate) {
                return seconds
            }
        }
        return nil
    }

    private static func offsetPresent(in text: String) -> Bool {
        guard let components = URLComponents(
            string: text.trimmingCharacters(in: .whitespacesAndNewlines)
        ) else {
            return false
        }
        if let items = components.queryItems,
            items.contains(where: { ($0.name == "t" || $0.name == "start") && $0.value != nil })
        {
            return true
        }
        let fragment = components.fragment ?? ""
        return fragment.range(of: "(?:^|[?&])t=", options: .regularExpression) != nil
    }

    // MARK: - Links

    public static func canonicalWatchURL(videoID: String) -> String {
        "https://www.youtube.com/watch?v=\(videoID)"
    }

    public static func momentURL(videoID: String, seconds: Int) -> String {
        "\(canonicalWatchURL(videoID: videoID))&t=\(seconds)s"
    }

    public static func momentMarkdown(seconds: Int, videoID: String) -> String {
        RefsCopyFormat.markdownLink(
            title: formatLabel(seconds: seconds),
            url: momentURL(videoID: videoID, seconds: seconds)
        )
    }

    private static func usableURL(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
            let scheme = components.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            components.host != nil
        else {
            return nil
        }
        return trimmed
    }
}
