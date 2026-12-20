import Foundation

/// LSP and Capture share numbered fields, defaults, and a final $0 exit. Return the
/// editor's native plan so Tab navigation and Undo need no second snippet session.
public enum SaseLspSnippet {
    public static func parse(
        _ template: String, structuralPrefix: String = ""
    ) -> SnipstopRichExpansionPlan {
        SnipstopExpansionPlanner.planRich(
            template: template, encoding: .utf16, lineIndent: structuralPrefix,
            indentContinuationLines: true, lspEscapes: true)
    }

    /// Plain text edits must retain literal dollar signs and backslashes.
    public static func reindent(_ text: String, structuralPrefix: String) -> String {
        SnipstopExpansionPlanner.reindent(text, structuralPrefix: structuralPrefix)
    }
}
