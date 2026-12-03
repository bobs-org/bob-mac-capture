import Foundation

/// Portable split for bob's canonical record-note stamp lead.
///
/// Dated record notes carry `*YYYY-MM-DD HH:MM* — body` (bob's write minute,
/// shared with the task-log grammar). The Mac is a thin client: bob owns
/// validity, so this split checks digits by pattern only and never validates
/// calendar dates. It accepts an optional leading bullet (`- `) with optional
/// indentation, then exactly `*STAMP* — ` (space, em dash U+2014, space), then
/// a nonblank body. Anything else returns nil so the caller renders verbatim.
public enum RecordNoteStampLead {
    public static func split(_ line: String) -> (stamp: String, body: String)? {
        var content = line
        // Strip leading indentation (spaces/tabs only; lines never carry newlines).
        while content.hasPrefix(" ") || content.hasPrefix("\t") {
            content.removeFirst()
        }
        // Optional bullet.
        if content.hasPrefix("- ") {
            content = String(content.dropFirst(2))
            while content.hasPrefix(" ") || content.hasPrefix("\t") {
                content.removeFirst()
            }
        }
        // Lead: `*` + 16-char stamp + `*` + ` — `.
        guard content.hasPrefix("*") else {
            return nil
        }
        let chars = Array(content)
        // Minimum: `*` + 16 + `*` + 3 + 1 body char.
        guard chars.count >= 1 + 16 + 1 + 3 + 1 else {
            return nil
        }
        guard chars[1 + 16] == "*" else {
            return nil
        }
        let stamp = String(chars[1..<(1 + 16)])
        guard isStampPattern(stamp) else {
            return nil
        }
        // Separator must be exactly space + em dash + space.
        guard chars[1 + 16 + 1] == " ",
            chars[1 + 16 + 2] == "\u{2014}",
            chars[1 + 16 + 3] == " "
        else {
            return nil
        }
        let body = String(chars[(1 + 16 + 1 + 3)...])
        guard !body.trimmingCharacters(in: .whitespaces).isEmpty else {
            return nil
        }
        return (stamp: stamp, body: body)
    }

    /// VoiceOver and accessibility text for one preview line: the stamp and
    /// body without asterisks when the lead parses, else the verbatim line.
    public static func accessibleLineText(_ line: String) -> String {
        guard let split = split(line) else {
            return line
        }
        return "\(split.stamp) — \(TaskDisplayText(parsing: split.body).text)"
    }

    private static func isStampPattern(_ stamp: String) -> Bool {
        // `YYYY-MM-DD HH:MM`: digits with fixed separators.
        guard stamp.count == 16 else {
            return false
        }
        let chars = Array(stamp)
        for index in [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15] {
            guard chars[index].isASCII, chars[index].isNumber else {
                return false
            }
        }
        return chars[4] == "-" && chars[7] == "-" && chars[10] == " "
            && chars[13] == ":"
    }
}
