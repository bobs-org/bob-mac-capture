import CaptureCore
import SwiftUI

/// Observable owner of capture editor text, selection, and parse presentation.
///
/// `CapturePanelModel` stays the action facade and forwards these values
/// without republishing them. Views that paint the draft, record-route
/// overlays, or parse-dependent footer copy observe this object directly so
/// highlight and parse traffic does not broadcast through the panel shell.
///
/// `plainDraft` is the exact cached character string. Text-changing writes
/// (`replacePlainText`, SwiftUI `TextEditor` assignments, programmatic
/// rewrites, undo/redo, and test assignments) refresh it before any action
/// can read the new draft. Highlight-only transforms and selection changes
/// keep the cache and never reconstruct `AttributedString.characters`.
@MainActor
final class CaptureEditorState: ObservableObject {
    @Published var attributedDraft = AttributedString() {
        didSet {
            resyncPlainDraftIfNeeded()
        }
    }
    @Published var editorSelection = AttributedTextSelection()
    @Published var parseDiagnostics: [CaptureDiagnostic] = []
    @Published var latestParse: CaptureParseResponse?
    @Published var parsedTemplate: CaptureParseTemplate?

    /// Exact cached characters of `attributedDraft`. Never reconstructed on
    /// a read, an attribute-only paint, or a selection change.
    private(set) var plainDraft = ""

    /// How many times the cache was rebuilt from `AttributedString.characters`.
    /// Tests use this instead of wall-clock assertions.
    private(set) var plainDraftReconstructionCount = 0

    private var attributeOnlyMutation = false

    /// Replaces the draft from a known string and stores that string as the
    /// cache without reconstructing characters from the new attributed value.
    func replacePlainText(_ text: String) {
        plainDraft = text
        attributeOnlyMutation = true
        defer { attributeOnlyMutation = false }
        attributedDraft = AttributedString(text)
    }

    /// Mutates highlight attributes (and possibly selection) while preserving
    /// the cached plain text. Callers must not change characters here.
    func transformAttributes(_ body: (inout AttributedString) -> Void) {
        attributeOnlyMutation = true
        defer { attributeOnlyMutation = false }
        attributedDraft.transform(updating: &editorSelection, body: body)
    }

    func clearParsePresentation() {
        latestParse = nil
        parseDiagnostics = []
        parsedTemplate = nil
    }

    private func resyncPlainDraftIfNeeded() {
        guard !attributeOnlyMutation else {
            return
        }
        plainDraftReconstructionCount += 1
        plainDraft = String(attributedDraft.characters)
    }
}
