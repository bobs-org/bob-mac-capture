import AppKit

/// Centralizes the capture draft editor's AppKit text-substitution policy: a
/// draft stays as typed. macOS must not turn `--3` into a dash, autocorrect a
/// word, or expand a text replacement. Smart quotes and the app's own Tab
/// `--` → `—` snippet are intentionally untouched.
enum CaptureEditorTextConfiguration {
    /// Weak identity of the editor `NSTextView` last configured for a panel,
    /// so later shows skip the view-tree walk while that view is still in it.
    struct CachedEditorTextView {
        weak var textView: NSTextView?
        var identifier: ObjectIdentifier?
    }

    /// Stops macOS from rewriting or marking text in one text view, preserving
    /// smart quotes. The editor also needs `.autocorrectionDisabled(true)`, or
    /// SwiftUI turns autocorrect and spell checking back on after typing.
    static func configure(_ textView: NSTextView) {
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
    }

    /// Walks a view hierarchy and configures every editable `NSTextView` it
    /// finds. The capture panel's SwiftUI `TextEditor` owns
    /// its backing view, so callers pass the panel's `contentView` after
    /// layout and let this find the editor without holding a direct outlet.
    static func configureEditorTextViews(in view: NSView?) {
        guard let view else {
            return
        }
        if let textView = view as? NSTextView, textView.isEditable {
            configure(textView)
        }
        for subview in view.subviews {
            configureEditorTextViews(in: subview)
        }
    }

    /// Reconfigures only when the cached editor is gone or no longer in
    /// `panel`. Otherwise the previous show already applied the policy.
    static func configureEditorTextViews(
        in view: NSView?,
        panel: NSPanel?,
        cache: inout CachedEditorTextView
    ) {
        if let textView = cache.textView,
           cache.identifier == ObjectIdentifier(textView),
           textView.window === panel
        {
            return
        }
        cache.textView = nil
        cache.identifier = nil
        configureEditorTextViews(in: view, cachingInto: &cache)
    }

    private static func configureEditorTextViews(
        in view: NSView?,
        cachingInto cache: inout CachedEditorTextView
    ) {
        guard let view else {
            return
        }
        if let textView = view as? NSTextView, textView.isEditable {
            configure(textView)
            if cache.textView == nil {
                cache.textView = textView
                cache.identifier = ObjectIdentifier(textView)
            }
        }
        for subview in view.subviews {
            configureEditorTextViews(in: subview, cachingInto: &cache)
        }
    }
}
