import Foundation

/// Portable split for bob's canonical record-note stamp lead.
///
/// Dated record notes carry `*YYYY-MM-DD HH:MM[ · 🤖 NAME]* — body` (bob's
/// write minute, shared with the task-log grammar). The Mac is a thin client:
/// bob owns validity, so this split checks digits by pattern only and never
/// validates calendar dates. It accepts an optional leading bullet (`- `) with
/// optional indentation, then the lead, then a nonblank body. Anything else
/// returns nil so the caller renders verbatim.
public enum RecordNoteStampLead {
    public static func split(_ line: String) -> (stamp: String, actor: String?, body: String)? {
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
        // Lead: `*` + 16-char stamp + optional ` · 🤖 NAME` + `*` + ` — `.
        guard content.hasPrefix("*") else {
            return nil
        }
        let chars = Array(content)
        // Minimum: `*` + 16 + `*` + 3 + 1 body char.
        guard chars.count >= 1 + 16 + 1 + 3 + 1 else {
            return nil
        }
        let stamp = String(chars[1..<(1 + 16)])
        guard isStampPattern(stamp) else {
            return nil
        }
        var actor: String?
        var closingIndex = 1 + 16
        if chars[closingIndex] != "*" {
            let marker = Array(" · 🤖 ")
            guard chars.count > closingIndex + marker.count,
                Array(chars[closingIndex..<(closingIndex + marker.count)]) == marker
            else {
                return nil
            }
            let actorStart = closingIndex + marker.count
            guard let actorEnd = chars[actorStart...].firstIndex(of: "*") else {
                return nil
            }
            let parsedActor = String(chars[actorStart..<actorEnd])
            guard isActorName(parsedActor) else {
                return nil
            }
            actor = parsedActor
            closingIndex = actorEnd
        }
        guard chars[closingIndex] == "*" else {
            return nil
        }
        // Separator must be exactly space + em dash + space.
        let separatorIndex = closingIndex + 1
        guard chars.count > separatorIndex + 3,
            chars[separatorIndex] == " ",
            chars[separatorIndex + 1] == "\u{2014}",
            chars[separatorIndex + 2] == " "
        else {
            return nil
        }
        let body = String(chars[(separatorIndex + 3)...])
        guard !body.trimmingCharacters(in: .whitespaces).isEmpty else {
            return nil
        }
        return (stamp: stamp, actor: actor, body: body)
    }

    /// VoiceOver and accessibility text for one preview line: the stamp and
    /// body without asterisks when the lead parses, else the verbatim line.
    public static func accessibleLineText(_ line: String) -> String {
        guard let split = split(line) else {
            return line
        }
        let body = TaskDisplayText(parsing: split.body).text
        if let actor = split.actor {
            return "\(split.stamp), agent \(actor), \(body)"
        }
        return "\(split.stamp) — \(body)"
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

    private static func isActorName(_ name: String) -> Bool {
        let scalars = Array(name.unicodeScalars)
        guard (1...64).contains(scalars.count),
            scalars[0].isASCII,
            isAlphaNumeric(scalars[0]),
            scalars.allSatisfy({
                $0.isASCII && (isAlphaNumeric($0) || "._@+-".unicodeScalars.contains($0))
            }),
            scalars.contains(where: { $0.isASCII && CharacterSet.letters.contains($0) })
        else {
            return false
        }
        return true
    }

    private static func isAlphaNumeric(_ scalar: UnicodeScalar) -> Bool {
        ("A"..."Z").contains(scalar) || ("a"..."z").contains(scalar)
            || ("0"..."9").contains(scalar)
    }
}
