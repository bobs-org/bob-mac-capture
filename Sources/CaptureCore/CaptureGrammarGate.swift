import Foundation

/// Capture-language revision the Mac requires before it will submit.
/// Grammar 15 adds merge-in `<` captures. `schema_version` stays 1.
public enum CaptureGrammarGate: Sendable {
    public static let minimumRevision = 15

    /// Exact copy shown when `capture-parse` grammar is missing or too low.
    public static let blockedMessage = "Update bob to merge tasks with <"

    /// True when Bob reported a revision this client can capture with.
    /// A missing value is incompatible: the gate cannot tell an older Bob
    /// from a failed parse.
    public static func isCompatible(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= minimumRevision
    }

    /// Grammar 46 admits configured `@<digit>` route scopes. Bob reports
    /// a `route_scope` span and answers its menu with `route_scope`.
    public static let routeScopeRevision = 46

    /// True when Bob's reported revision carries route scopes. The kind
    /// header, empty state, and scoped continuations present only then.
    public static func supportsRouteScopes(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= routeScopeRevision
    }

    /// Grammar 50 replaces the per-tag `%o`/`%a` directives with one
    /// `%o:<tag>` family: `task_tag_sigil`/`task_tag` spans, the
    /// `task_tag` need, and the `task_tag` completion context (the TAGS menu).
    public static let taskTagRevision = 50

    /// True when Bob's reported revision carries the `%o:<tag>` family. The
    /// TAGS menu and tag expansion present only then.
    public static func supportsTaskTags(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= taskTagRevision
    }

    /// Grammar 52 supplies opaque recipe lines and existing-block previews.
    public static let saseBlockRevision = 52

    public static func supportsSaseBlocks(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= saseBlockRevision
    }

    /// Grammar 53 adds draft-local references: `&-` / `&^id` with their
    /// `*`, `~`, and `~~` forms, `draft_ref` spans, and the `In this capture`
    /// rows behind `capture-complete --draft-candidates`.
    public static let draftRefRevision = 53

    /// True when Bob's reported revision carries draft-local references. The
    /// app asks for draft rows only then.
    public static func supportsDraftRefs(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= draftRefRevision
    }

    /// Grammar 54 names a SASE machine on the marker: `%sase:apollo` and
    /// the ```` ```sase @apollo ```` opener. Bob adds `sase_machine` spans,
    /// marker offsets on every payload span, the `sase_machine` completion
    /// context (the MACHINE menu), and `auto_apply.lead`.
    public static let saseMachineRevision = 54

    /// True when Bob's reported revision carries machines. An older Bob keeps
    /// the literal `%sase: ` marker match and never opens the menu.
    public static func supportsSaseMachines(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= saseMachineRevision
    }

    /// Grammar 56 adds saved clips (`%c:<name>`) and says where every valid
    /// `%c` span gets its text (`clip.source`).
    public static let clipSourceRevision = 56

    /// True when Bob's reported revision names each clip span's source. From an
    /// older Bob, every `%c` span is a live clipboard read.
    public static func reportsClipSources(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= clipSourceRevision
    }

    /// Grammar 66 admits standalone indented `%sase:` / `%sase!` recipe lines
    /// beneath a task's first line, changes `expand_sase_directive` and
    /// `auto_apply.lead` to write that line, and attaches a `Make recipe line`
    /// rewrite to refused child `- %sase: …` bullets.
    public static let saseRecipeLineRevision = 66

    /// True when Bob's reported revision supports standalone recipe lines.
    public static func supportsSaseRecipeLines(_ grammar: Int?) -> Bool {
        guard let grammar else {
            return false
        }
        return grammar >= saseRecipeLineRevision
    }
}
