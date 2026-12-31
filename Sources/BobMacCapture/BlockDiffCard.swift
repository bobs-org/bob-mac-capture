import AppKit
import CaptureCore
import SwiftUI

/// Shared batch-level block diff card: a status rail, a diff gutter, indent
/// guides, change washes, and verbatim tinted lines. Every line is exactly
/// what Bob will write; annotated requirement checkboxes display as diamonds,
/// rows Bob annotates as drawers show an outline tray plus the verbatim
/// title, and rows wrap instead of truncating. TODOs that Bob marked read as
/// they do in the agenda, with the count after the task's own line. No
/// animation; the pane updates on every keystroke.
struct BlockDiffCard: View {
    /// Fixed gutter carrying the diff glyph.
    private static let gutterWidth: CGFloat = 12
    /// One indent step per block depth level.
    private static let indentStep: CGFloat = 18

    let railTint: Color
    let items: [CaptureTaskBlockPresentation.Item]
    /// When true, the headline row's prose renders semibold so the eye lands
    /// on the task first (task card). Pomodoro cards pass false to render
    /// exactly as before.
    let headlineEmphasis: Bool
    /// Fold expansion handler; nil for cards without folds (Pomodoro).
    let onExpandFold: ((Int) -> Void)?

    @Environment(\.colorSchemeContrast) private var contrast

    init(
        railTint: Color,
        rows: [CaptureBlockDiffRow],
        headlineEmphasis: Bool
    ) {
        self.railTint = railTint
        items = rows.map(CaptureTaskBlockPresentation.Item.row)
        self.headlineEmphasis = headlineEmphasis
        onExpandFold = nil
    }

    init(
        railTint: Color,
        items: [CaptureTaskBlockPresentation.Item],
        headlineEmphasis: Bool,
        onExpandFold: ((Int) -> Void)?
    ) {
        self.railTint = railTint
        self.items = items
        self.headlineEmphasis = headlineEmphasis
        self.onExpandFold = onExpandFold
    }

    private static func tintOpacity(for change: CapturePomodoroBlockChange) -> Double {
        switch change {
        case .added:
            return 0.10
        case .changed:
            return 0.12
        case .removed:
            return 0.08
        case .unchanged:
            return 0
        }
    }

    private func changeTint(for change: CapturePomodoroBlockChange) -> Color? {
        let base: Color? = switch change {
        case .added:
            Color.green
        case .changed:
            Color.accentColor
        case .removed:
            Color.red
        case .unchanged:
            nil
        }
        guard let base else {
            return nil
        }
        // Increased-contrast appearances carry the stronger wash.
        return base.opacity(contrast == .increased ? 0.22 : Self.tintOpacity(for: change))
    }

    /// Separator hairline shared with the similar-tasks band: full strength
    /// under Increase Contrast, otherwise 0.5 opacity.
    static func hairlineColor(contrast: ColorSchemeContrast) -> Color {
        // `Color.separator` is a shape style, not a color, so the hairline
        // reads the AppKit separator directly; it stays adaptive in light,
        // dark, and increased-contrast appearances.
        let base = Color(nsColor: .separatorColor)
        return contrast == .increased ? base : base.opacity(0.5)
    }

    private var hairline: Color {
        Self.hairlineColor(contrast: contrast)
    }

    var body: some View {
        HStack(spacing: 0) {
            railTint
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    switch item {
                    case .row(let row):
                        blockRow(row)
                    case .fold(let fold):
                        foldRow(fold)
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
        }
        .background(.quinary)
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(hairline, lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    @ViewBuilder
    private func blockRow(_ row: CaptureBlockDiffRow) -> some View {
        if row.saseEdited, row.change == .changed, let before = row.beforeContent,
            !before.isEmpty
        {
            // A sase_block_edited change shows exact Zone 3 text on both
            // sides: the removed before line above Bob's after line, so a
            // recipe edit reads without hovering. `%sase!` clears already
            // arrive as removed fence rows and render as removals.
            VStack(alignment: .leading, spacing: 2) {
                saseBeforeRow(row, before: before)
                rowStack(row)
            }
        } else if row.change == .changed, let before = row.beforeContent, !before.isEmpty {
            // A changed row names what Bob is replacing on hover.
            rowStack(row)
                .help("Was: \(before)")
        } else {
            rowStack(row)
        }
    }

    /// The before half of a sase recipe change: verbatim monospace in the
    /// removed wash with the red gutter, matching the card's removed rows.
    private func saseBeforeRow(_ row: CaptureBlockDiffRow, before: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text("−")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundStyle(Color.red)
                .frame(width: Self.gutterWidth, alignment: .center)
            ForEach(0..<row.depth, id: \.self) { _ in
                Rectangle()
                    .fill(.separator)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
                Spacer()
                    .frame(width: Self.indentStep - 1)
            }
            Text(before)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .strikethrough()
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(changeTint(for: .removed) ?? .clear)
        )
        .accessibilityLabel("Was: \(before)")
    }

    private func rowStack(_ row: CaptureBlockDiffRow) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Group {
                if row.clipRunStart {
                    // The first row of each clip run carries the clipboard
                    // glyph, exactly like the preview stack's clip runs.
                    Image(systemName: "clipboard")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                } else {
                    gutterGlyph(for: row.change)
                }
            }
            .frame(width: Self.gutterWidth, alignment: .center)
            ForEach(0..<row.depth, id: \.self) { _ in
                Rectangle()
                    .fill(.separator)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
                Spacer()
                    .frame(width: Self.indentStep - 1)
            }
            countedRow(row)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(rowTint(for: row) ?? .clear)
        )
    }

    /// Rows a `%c` site wrote wear the Clip-card band (the preview stack's
    /// clip wash) instead of the added wash; every other row keeps its
    /// change tint.
    private func rowTint(for row: CaptureBlockDiffRow) -> Color? {
        if row.isClip, row.change != .removed {
            return ClipCardView.rowWash(contrast: contrast)
        }
        return changeTint(for: row.change)
    }

    @ViewBuilder
    private func foldRow(_ fold: CaptureTaskBlockPresentation.FoldRun) -> some View {
        // A collapsed quiet run or merged-note tombstone run: one plain
        // borderless button at the run's shallowest depth that expands in place.
        HStack(alignment: .top, spacing: 0) {
            Text("")
                .frame(width: Self.gutterWidth, alignment: .center)
            ForEach(0..<fold.depth, id: \.self) { _ in
                Rectangle()
                    .fill(.separator)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
                Spacer()
                    .frame(width: Self.indentStep - 1)
            }
            if let expand = onExpandFold {
                Button {
                    expand(fold.id)
                } label: {
                    Text(fold.labelText)
                        .font(.caption)
                        .foregroundStyle(foldTint(for: fold))
                        .fixedSize(horizontal: false, vertical: fold.style == .mergeOrigin)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fold.accessibilityLabel)
                .accessibilityHint("Expands the original rows in place")
                .pointingHandCursorOnHover()
            } else {
                Text(fold.labelText)
                    .font(.caption)
                    .foregroundStyle(foldTint(for: fold))
                    .fixedSize(horizontal: false, vertical: fold.style == .mergeOrigin)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func foldTint(for fold: CaptureTaskBlockPresentation.FoldRun) -> Color {
        switch fold.style {
        case .movedNotes, .mergeOrigin: .purple
        case .unchanged: .secondary
        }
    }

    private func gutterGlyph(for change: CapturePomodoroBlockChange) -> some View {
        Group {
            switch change {
            case .added:
                Text("+")
                    .foregroundStyle(Color.green)
            case .changed:
                Text("•")
                    .foregroundStyle(Color.accentColor)
            case .removed:
                Text("−")
                    .foregroundStyle(Color.red)
            case .unchanged:
                Text("")
            }
        }
        .font(.caption)
        .fontWeight(.bold)
    }

    @ViewBuilder
    private func countedRow(_ row: CaptureBlockDiffRow) -> some View {
        if row.linkSplit != nil {
            rowContent(row)
        } else if !row.marks.isEmpty || row.todo != nil {
            TaskTitleMarksRow(marks: row.marks, legacyTodo: row.todo) {
                rowContent(row)
            }
        } else {
            rowContent(row)
        }
    }

    @ViewBuilder
    private func rowContent(_ row: CaptureBlockDiffRow) -> some View {
        if let req = row.req, let checkboxIndex = row.requirementCheckboxIndex {
            requirementRow(row, req: req, checkboxIndex: checkboxIndex)
        } else if row.answer != nil {
            answerRow(row)
        } else if let split = row.linkSplit, !row.marks.isEmpty {
            linkMarkedRow(row, split: split)
        } else if row.isRelationSuccessor {
            offeredRow(row) { diffText(row) }
        } else if row.isKeepMoving {
            offeredRow(row) { diffText(row) }
        } else if row.isUnblocked {
            offeredRow(row) { diffText(row) }
        } else if row.showsDrawerHeader, let drawer = row.drawer {
            drawerHeaderRow(row, annotation: drawer)
        } else if row.change == .removed {
            // A removed line reads uniformly: struck, secondary, dimmed.
            Text(row.content)
                .font(.system(.callout, design: .monospaced))
                .strikethrough()
                .foregroundStyle(.secondary)
                .opacity(0.55)
                .textSelection(.enabled)
        } else {
            diffText(row)
        }
    }

    /// Renders a dedicated Pomodoro Task Link row with `before` and `after`
    /// marks around Bob's validated `link_range`, keeping any offered
    /// lock/link/forward badge ahead of `after` marks and preserving verbatim
    /// copyable text.
    @ViewBuilder
    private func linkMarkedRow(
        _ row: CaptureBlockDiffRow,
        split: CapturePomodoroLineTokens.LinkSplit
    ) -> some View {
        let before = row.beforeMarks
        let after = row.afterMarks
        let hasOfferedBadge =
            row.isRelationSuccessor || row.isKeepMoving || row.isUnblocked
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            if !before.isEmpty {
                if !split.prefix.isEmpty {
                    diffText(row, tokens: split.prefix)
                        .fixedSize(horizontal: true, vertical: false)
                }
                TaskMarksView(marks: before, compact: false)
                    .padding(.trailing, TaskMarksMetrics.markSpacing)
            }
            let leadingTokens = before.isEmpty ? split.prefix + split.link : split.link
            if !after.isEmpty {
                TaskTitleMarksRow(marks: after) {
                    if hasOfferedBadge {
                        offeredRow(row) {
                            diffText(row, tokens: leadingTokens)
                        }
                    } else {
                        diffText(row, tokens: leadingTokens)
                    }
                }
                if !split.suffix.isEmpty {
                    let startsWithSpace =
                        split.suffix.first?.text.first?.isWhitespace == true
                    diffText(row, tokens: split.suffix)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.leading, startsWithSpace ? 0 : 4)
                }
            } else {
                let tailTokens = leadingTokens + split.suffix
                if hasOfferedBadge {
                    offeredRow(row) {
                        diffText(row, tokens: tailTokens)
                    }
                } else {
                    diffText(row, tokens: tailTokens)
                }
            }
        }
    }

    /// Verbatim text plus today's trailing lock/link/forward badge on offered
    /// rows, placed ahead of any `after` task marks so both hover tooltips and
    /// visual precedence stay distinct.
    @ViewBuilder
    private func offeredRow(
        _ row: CaptureBlockDiffRow,
        @ViewBuilder text: () -> some View
    ) -> some View {
        if row.isRelationSuccessor {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                text()
                Image(systemName: "link")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Relation successor")
            }
            .help("Offered by your relation link")
            .textSelection(.enabled)
        } else if row.isKeepMoving {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                text()
                Image(systemName: "forward.end.fill")
                    .font(.caption2)
                    .foregroundStyle(CaptureEditorPalette.checkboxSymbolColor("*"))
                    .accessibilityLabel("Keep-moving offer")
            }
            .help("Keeps \(row.keepMovingProjectName ?? "the project") moving")
            .textSelection(.enabled)
        } else if row.isUnblocked {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                text()
                Image(systemName: "lock.open.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Unblocked successor")
            }
            .help("Unblocked successor")
            .textSelection(.enabled)
        } else {
            text()
        }
    }

    /// A Bob-annotated drawer header: the outline tray plus the verbatim
    /// title, semibold in the section color and muted while Bob reports the
    /// drawer empty. The raw `**` never renders and the title never derives
    /// from row text. Indent guides, the diff gutter, and the change wash
    /// come from the shared row stack; a removed header keeps the card's
    /// strike-and-dim. Only the title `Text` is selectable, so copy keeps
    /// the verbatim title and the glyph never enters copied text. An
    /// `.unknown` marker renders the same conservative tray-plus-title.
    private func drawerHeaderRow(
        _ row: CaptureBlockDiffRow, annotation: CaptureDrawerAnnotation
    ) -> some View {
        let removed = row.change == .removed
        let tint = CaptureEditorPalette.drawerHeaderColor(empty: annotation.empty)
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "tray")
                .font(.caption2)
                .foregroundStyle(removed ? .secondary : tint)
                .accessibilityHidden(true)
            Text(annotation.title)
                .font(.system(.callout, design: .monospaced))
                .fontWeight(.semibold)
                .foregroundStyle(removed ? .secondary : tint)
                .strikethrough(removed)
                .fixedSize(horizontal: false, vertical: true)
        }
        .opacity(removed ? 0.55 : 1)
        .textSelection(.enabled)
        .help(drawerHelp(for: row, annotation: annotation))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(drawerAccessibilityLabel(for: row, annotation: annotation))
    }

    /// Tooltip naming the drawer. A changed header also names what Bob is
    /// replacing, since this inner help shadows the row stack's "Was" help.
    private func drawerHelp(
        for row: CaptureBlockDiffRow, annotation: CaptureDrawerAnnotation
    ) -> String {
        let named = "Drawer \(annotation.title)"
        if row.change == .changed, let before = row.beforeContent, !before.isEmpty {
            return "\(named) — Was: \(before)"
        }
        return named
    }

    /// VoiceOver names the drawer, its change, and Bob's empty flag. Note
    /// counts stay out: Bob does not send them.
    private func drawerAccessibilityLabel(
        for row: CaptureBlockDiffRow, annotation: CaptureDrawerAnnotation
    ) -> String {
        var parts = ["Drawer", annotation.title, row.change.rawValue]
        if annotation.empty {
            parts.append("empty")
        }
        return parts.joined(separator: ", ")
    }

    private func requirementRow(
        _ row: CaptureBlockDiffRow, req: CaptureRequirementAnnotation, checkboxIndex: Int
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            diffText(row, tokens: Array(row.tokens[..<checkboxIndex]))
            RequirementMark(state: req.state)
                .accessibilityHidden(true)
            diffText(row, tokens: Array(row.tokens[(checkboxIndex + 1)...]))
                .strikethrough(req.state == .dropped || row.change == .removed)
        }
        .opacity(row.change == .removed ? 0.55 : 1)
        .help(req.accessibilityLabel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            row.spoken("\(req.accessibilityLabel), \(row.change.rawValue), \(row.content)"))
    }

    /// The answer Bob files with the task: the A mark stands for the row's
    /// bullet and emoji, and the rest of the row follows.
    private func answerRow(_ row: CaptureBlockDiffRow) -> some View {
        let removed = row.change == .removed
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            AnswerMark()
                .foregroundStyle(removed ? .secondary : .primary)
                .accessibilityHidden(true)
            diffText(row, tokens: row.answerTokens)
                .strikethrough(removed)
        }
        .opacity(removed ? 0.55 : 1)
        .help("Answer")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Answer, \(row.change.rawValue), \(row.displayText)")
    }

    private func diffText(
        _ row: CaptureBlockDiffRow, tokens: [CapturePomodoroLineToken]? = nil
    ) -> some View {
        // One text view per row, built the way the close card builds its
        // hint: verbatim bytes with display-only tinting, wrapping as a
        // unit so continuation lines keep the hanging indent.
        Text(
            (tokens ?? row.tokens).map { token in
                var part = AttributedString(token.text)
                part.foregroundColor =
                    row.req?.state.textIsMuted == true || row.change == .removed
                    ? .secondary : tokenColor(for: token)
                if token.role == .timeRange || token.role == .name {
                    part.inlinePresentationIntent = .stronglyEmphasized
                }
                if headlineEmphasis, row.isHeadline, token.role == .text {
                    part.inlinePresentationIntent = .stronglyEmphasized
                }
                if token.struck {
                    part.strikethroughStyle = .single
                }
                if token.role == .code {
                    part.backgroundColor = Color.secondary.opacity(0.12)
                }
                if let todo = token.paintedTodo {
                    part.mergeAttributes(
                        TodoMarkPalette.attributes(
                            for: todo, strong: part.inlinePresentationIntent != nil))
                }
                return part
            }.reduce(AttributedString()) { $0 + $1 }
        )
        .font(.system(.callout, design: .monospaced))
        .textSelection(.enabled)
    }

    private func tokenColor(for token: CapturePomodoroLineToken) -> Color {
        // Struck `~~…~~` inner text stays secondary whatever its role.
        if token.struck {
            return .secondary
        }
        switch token.role {
        case .syntax:
            // `Color.tertiary` is a shape style, not a color.
            return Color(nsColor: .tertiaryLabelColor)
        case .checkbox(let symbol):
            return CaptureEditorPalette.checkboxSymbolColor(symbol)
        case .timeRange:
            return CaptureEditorPalette.color(for: .pomodoroStart)
        case .field:
            return .secondary
        case .name:
            return .primary
        case .tag:
            return .secondary
        case .blockID:
            return CaptureEditorPalette.color(for: .blockID)
        case .wikilinkDelimiter:
            return CaptureEditorPalette.color(for: .wikilinkDelimiter)
        case .wikilinkTarget:
            return CaptureEditorPalette.color(for: .wikilinkTarget)
        case .wikilinkHeading:
            return CaptureEditorPalette.color(for: .wikilinkHeading)
        case .wikilinkBlock:
            return CaptureEditorPalette.color(for: .wikilinkBlock)
        case .wikilinkAlias:
            return CaptureEditorPalette.color(for: .wikilinkAlias)
        case .code, .text:
            return .primary
        }
    }
}

/// Pointing-hand cursor on hover for fold expansion buttons.
private struct PointingHandCursor: ViewModifier {
    func body(content: Content) -> some View {
        content.onHover { hovering in
            if hovering {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
    }
}

extension View {
    fileprivate func pointingHandCursorOnHover() -> some View {
        modifier(PointingHandCursor())
    }
}
