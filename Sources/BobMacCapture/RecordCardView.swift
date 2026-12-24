import CaptureCore
import SwiftUI

enum RecordCardAccessibility {
    static func fieldCandidateLabel(label: String, description: String?) -> String {
        [label, description]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    static func fieldRuleLabel(_ rule: String) -> String {
        "Field rule. \(rule)"
    }
}

enum RecordCardValueCandidate {
    static func title(_ candidate: CaptureCompletionCandidate) -> String {
        candidate.display ?? candidate.label ?? candidate.recordValue ?? candidate.replacement
    }

    static func isVisible(_ candidate: CaptureCompletionCandidate) -> Bool {
        !title(candidate).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

extension CapturePanelLayout {
    static let recordCardHeaderHeight: CGFloat = 36
    static let recordCardRowHeight: CGFloat = 32
    static let recordCardMoreHeight: CGFloat = 26
    static let recordCardFooterHeight: CGFloat = 34
    static let recordCardPadding: CGFloat = 10
    static let recordCardMaxRows = 8
    static let recordCardMinRows = 3
    static let recordCardChangesHeaderHeight: CGFloat = 16
    static let recordCardChangeRowHeight: CGFloat = 18
    static let recordCardChangesMoreHeight: CGFloat = 16
    static let recordCardChoiceMaxRows = 5
    static let recordCardChoiceMinRows = 3
    static let recordCardChoiceRowHeight: CGFloat = 32
    static let recordCardChoiceDescribedRowHeight: CGFloat = 48
    static let recordCardChoiceFieldRuleHeight: CGFloat = 32
    static let recordCardFieldDescribedRowHeight: CGFloat = 48
    static let recordCardFieldRuleHeight: CGFloat = 32
    static let recordCardChoiceWellVerticalPadding: CGFloat = 6
    static let recordCardChangesMaxRows = 3
    static let recordCardLinksRowHeight: CGFloat = 22
}

/// Fixed-height sizing for the Record Card in the picker slot. Filtering
/// and More disclosure change the row count; the short-screen floor keeps
/// the header, a few rows, and the footer readable.
struct RecordCardHeightPolicy: Equatable {
    var rowCount: Int
    var showsMoreControl: Bool
    var displayScale: CGFloat = 1
    var changeLineCount: Int = 0
    var choiceCount: Int = 0
    var choiceHasDescriptions = false
    var choiceHasFieldRule = false
    var fieldHasDescriptions = false
    var fieldHasRule = false
    var showsLinksRow = false

    init(
        rowCount: Int,
        showsMoreControl: Bool,
        displayScale: CGFloat = 1,
        changeLineCount: Int = 0,
        choiceCount: Int = 0,
        choiceHasDescriptions: Bool = false,
        choiceHasFieldRule: Bool = false,
        fieldHasDescriptions: Bool = false,
        fieldHasRule: Bool = false,
        showsLinksRow: Bool = false
    ) {
        self.rowCount = rowCount
        self.showsMoreControl = showsMoreControl
        self.displayScale = displayScale
        self.changeLineCount = changeLineCount
        self.choiceCount = choiceCount
        self.choiceHasDescriptions = choiceHasDescriptions
        self.choiceHasFieldRule = choiceHasFieldRule
        self.fieldHasDescriptions = fieldHasDescriptions
        self.fieldHasRule = fieldHasRule
        self.showsLinksRow = showsLinksRow
    }

    init(
        presentation: CaptureRecordPresentation,
        displayScale: CGFloat = 1,
        changeLineCount: Int = 0,
        choiceCount: Int = 0,
        choiceHasDescriptions: Bool = false,
        choiceHasFieldRule: Bool = false,
        fieldHasDescriptions: Bool = false,
        fieldHasRule: Bool = false
    ) {
        self.init(
            rowCount: presentation.displayedRows.count,
            showsMoreControl: !presentation.hiddenOptionalRows.isEmpty
                || presentation.showsMore,
            displayScale: displayScale,
            changeLineCount: changeLineCount,
            choiceCount: choiceCount,
            choiceHasDescriptions: choiceHasDescriptions,
            choiceHasFieldRule: choiceHasFieldRule,
            fieldHasDescriptions: fieldHasDescriptions,
            fieldHasRule: fieldHasRule,
            showsLinksRow: presentation.linksRow != nil
        )
    }

    var clampedRows: Int {
        min(max(rowCount, 1), CapturePanelLayout.recordCardMaxRows)
    }

    var minimumRowCount: Int {
        min(CapturePanelLayout.recordCardMinRows, clampedRows)
    }

    private var fieldRowHeight: CGFloat {
        fieldHasDescriptions
            ? CapturePanelLayout.recordCardFieldDescribedRowHeight
            : CapturePanelLayout.recordCardRowHeight
    }

    private func listHeight(forRowCount rows: Int) -> CGFloat {
        roundedToPixel(fieldRowHeight * CGFloat(rows))
    }

    var fieldRuleHeight: CGFloat {
        fieldHasRule ? CapturePanelLayout.recordCardFieldRuleHeight : 0
    }

    var listViewportHeight: CGFloat {
        listHeight(forRowCount: clampedRows) + choiceWellHeight + fieldRuleHeight
    }

    var moreHeight: CGFloat {
        showsMoreControl ? CapturePanelLayout.recordCardMoreHeight : 0
    }

    var linksHeight: CGFloat {
        showsLinksRow ? CapturePanelLayout.recordCardLinksRowHeight : 0
    }

    var visibleChangeRows: Int {
        min(max(changeLineCount, 0), CapturePanelLayout.recordCardChangesMaxRows)
    }

    var showsChangesMore: Bool {
        changeLineCount > CapturePanelLayout.recordCardChangesMaxRows
    }

    var changesHeight: CGFloat {
        guard changeLineCount > 0 else {
            return 0
        }
        var height =
            CapturePanelLayout.recordCardChangesHeaderHeight
            + CapturePanelLayout.recordCardChangeRowHeight * CGFloat(visibleChangeRows)
        if showsChangesMore {
            height += CapturePanelLayout.recordCardChangesMoreHeight
        }
        return roundedToPixel(height)
    }

    var chromeHeight: CGFloat {
        CapturePanelLayout.recordCardPadding * 2
            + CapturePanelLayout.recordCardHeaderHeight
            + 1
            + linksHeight
            + moreHeight
            + 1
            + CapturePanelLayout.recordCardFooterHeight
            + changesHeight
    }

    var idealHeight: CGFloat {
        roundedToPixel(chromeHeight + listViewportHeight)
    }

    var minimumVisibleHeight: CGFloat {
        roundedToPixel(
            chromeHeight + listHeight(forRowCount: minimumRowCount) + minimumChoiceWellHeight
                + fieldRuleHeight
        )
    }

    var choiceRows: Int {
        min(max(choiceCount, 0), CapturePanelLayout.recordCardChoiceMaxRows)
    }

    var minimumChoiceRows: Int {
        min(max(choiceCount, 0), CapturePanelLayout.recordCardChoiceMinRows)
    }

    private var choiceRowHeight: CGFloat {
        choiceHasDescriptions
            ? CapturePanelLayout.recordCardChoiceDescribedRowHeight
            : CapturePanelLayout.recordCardChoiceRowHeight
    }

    var choiceWellHeight: CGFloat {
        guard choiceCount > 0 else { return 0 }
        return roundedToPixel(
            CapturePanelLayout.recordCardChoiceWellVerticalPadding * 2
                + (choiceHasFieldRule ? CapturePanelLayout.recordCardChoiceFieldRuleHeight : 0)
                + choiceRowHeight * CGFloat(choiceRows)
        )
    }

    private var minimumChoiceWellHeight: CGFloat {
        guard choiceCount > 0 else { return 0 }
        return roundedToPixel(
            CapturePanelLayout.recordCardChoiceWellVerticalPadding * 2
                + (choiceHasFieldRule ? CapturePanelLayout.recordCardChoiceFieldRuleHeight : 0)
                + choiceRowHeight * CGFloat(minimumChoiceRows)
        )
    }

    var auxiliaryHeight: CapturePanelAuxiliaryHeight {
        CapturePanelAuxiliaryHeight(
            idealHeight: idealHeight,
            minimumVisibleHeight: minimumVisibleHeight
        )
    }

    private func roundedToPixel(_ value: CGFloat) -> CGFloat {
        let scale = max(displayScale, 1)
        return (value * scale).rounded(.up) / scale
    }
}

/// Record Card in the picker-card slot. Every control accepts a Bob
/// completion row or requests a named field; the view never invents
/// replacement text (`decisions:mac-capture-is-a-thin-client`).
@available(macOS 26.0, *)
struct RecordCardView: View {
    @ObservedObject var model: CapturePanelModel
    @ObservedObject var editor: CaptureEditorState
    @ObservedObject var preview: CapturePreviewPresentationState
    @ObservedObject var completion: CaptureCompletionState
    let presentation: CaptureRecordPresentation
    var previewMode = false
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    init(
        model: CapturePanelModel,
        editor: CaptureEditorState? = nil,
        preview: CapturePreviewPresentationState? = nil,
        completion: CaptureCompletionState? = nil,
        presentation: CaptureRecordPresentation,
        previewMode: Bool = false
    ) {
        self.model = model
        self.editor = editor ?? model.editor
        self.preview = preview ?? model.previewPresentation
        self.completion = completion ?? model.completion
        self.presentation = presentation
        self.previewMode = previewMode
    }

    private var policy: RecordCardHeightPolicy {
        let fields = fieldCandidates
        let changeCount = liveChangeLines?.count ?? 0
        if !fields.isEmpty {
            return RecordCardHeightPolicy(
                rowCount: fields.count,
                showsMoreControl: false,
                displayScale: displayScale,
                changeLineCount: changeCount,
                fieldHasDescriptions: fields.contains {
                    !($0.description ?? "").isEmpty
                },
                showsLinksRow: presentation.linksRow != nil
            )
        }
        let choiceRows = activeChoiceCandidates
        return RecordCardHeightPolicy(
            presentation: presentation,
            displayScale: displayScale,
            changeLineCount: changeCount,
            choiceCount: choiceRows.count,
            choiceHasDescriptions: choiceRows.contains {
                !($0.description ?? "").isEmpty
                    || CaptureRuleGloss.line(for: $0.ruleEffects) != nil
            },
            choiceHasFieldRule: !(activeChoiceFieldDescription ?? "").isEmpty,
            fieldHasRule: !(activeNonChoiceFieldDescription ?? "").isEmpty
        )
    }

    private var liveChangeLines: [CaptureNoteFileLine]? {
        let preview: CaptureCommandSuccess? = model.previewState.heldSuccess
        return CaptureRecordPreviewPresentation.liveUpdateChangedLines(
            path: presentation.headerPath,
            previewDraft: model.previewOutputsDraft,
            plainDraft: editor.plainDraft,
            isPreviewing: model.isPreviewing,
            preview: preview
        )
    }

    private var activeChoiceCandidates: [CaptureCompletionCandidate] {
        guard (previewMode || model.recordCompletionListVisible),
            let response = completion.completionResponse,
            response.context == "record_value",
            let row = presentation.rows.first(where: {
                $0.key == presentation.activeFieldKey
            }),
            row.picksFromList,
            (response.record?.field ?? presentation.activeFieldKey) == row.key
        else {
            return []
        }
        return response.candidates
    }

    private var activeChoiceFieldDescription: String? {
        guard !activeChoiceCandidates.isEmpty else { return nil }
        return completion.completionResponse?.record?.fieldDescription
    }

    private var activeNonChoiceFieldDescription: String? {
        guard let response = completion.completionResponse,
            response.context == "record_value",
            let row = presentation.rows.first(where: {
                $0.key == presentation.activeFieldKey
            }),
            row.kind != "choices",
            (response.record?.field ?? presentation.activeFieldKey) == row.key,
            let rule = response.record?.fieldDescription,
            !rule.isEmpty
        else {
            return nil
        }
        return rule
    }

    private var showsChoiceBreadcrumbs: Bool {
        !model.recordCompletionQueryIsEmpty
    }

    private var increaseContrast: Bool {
        colorSchemeContrast == .increased
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: CapturePanelLayout.recordCardHeaderHeight)
            Divider()
            rowList
            if presentation.linksRow != nil {
                linksRowView
                    .frame(height: CapturePanelLayout.recordCardLinksRowHeight)
            }
            if policy.showsMoreControl {
                moreControl
                    .frame(height: CapturePanelLayout.recordCardMoreHeight)
            }
            if let lines = liveChangeLines, !lines.isEmpty {
                changesSection(lines)
                    .frame(height: policy.changesHeight, alignment: .top)
                    .clipped()
            }
            Divider()
            footer
                .frame(height: CapturePanelLayout.recordCardFooterHeight)
        }
        .padding(.horizontal, CapturePanelLayout.recordCardPadding)
        .padding(.vertical, 2)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: CapturePanelLayout.pickerCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: CapturePanelLayout.pickerCornerRadius)
                .strokeBorder(Color.primary.opacity(increaseContrast ? 0.28 : 0.08), lineWidth: 0.5)
        )
        .shadow(radius: reduceMotion ? 0 : 18, y: reduceMotion ? 0 : 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("record-card")
        .accessibilityLabel(cardAccessibilityLabel)
        .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: presentation.showsMore)
    }

    private var cardAccessibilityLabel: String {
        var parts = [presentation.headerTitle]
        if let path = presentation.headerPath {
            parts.append(path)
        }
        parts.append(presentation.notesLabel)
        if let links = presentation.linksRow {
            parts.append(links.accessibilityLabel)
        }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var linksRowView: some View {
        if let links = presentation.linksRow {
            HStack(spacing: 6) {
                Text(links.successCopy ?? links.display)
                    .font(.caption)
                    .foregroundStyle(
                        links.refused
                            ? Color(nsColor: .systemOrange)
                            : Color.secondary
                    )
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(links.successCopy ?? links.display)
                if links.refused {
                    ForEach(links.chips, id: \.self) { chip in
                        Text(chip)
                            .font(.caption2)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(
                                Capsule()
                                    .strokeBorder(
                                        Color(nsColor: .systemOrange).opacity(0.7),
                                        lineWidth: 0.7
                                    )
                            )
                            .foregroundStyle(Color(nsColor: .systemOrange))
                            .help(chip)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(links.accessibilityLabel)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let emoji = presentation.record.emoji, !emoji.isEmpty {
                Text(emoji)
                    .accessibilityHidden(true)
            }
            Text(presentation.headerTitle)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if let path = presentation.headerPath {
                Text(path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityLabel("Path \(path)")
            }
            Text(presentation.notesLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(cardAccessibilityLabel)
    }

    @ViewBuilder
    private var rowList: some View {
        let fields = fieldCandidates
        if !fields.isEmpty {
            candidateList(fields)
        } else if previewMode {
            VStack(spacing: 0) {
                ForEach(presentation.displayedRows, id: \.key) { row in
                    schemaRow(row)
                        .frame(
                            maxWidth: .infinity,
                            minHeight: CapturePanelLayout.recordCardRowHeight,
                            alignment: .leading
                        )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: policy.listViewportHeight, alignment: .top)
            .clipped()
        } else {
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(presentation.displayedRows, id: \.key) { row in
                        schemaRow(row)
                            .frame(
                                maxWidth: .infinity,
                                minHeight: CapturePanelLayout.recordCardRowHeight,
                                alignment: .leading
                            )
                            .id(row.key)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .frame(height: policy.listViewportHeight)
        }
    }

    private func schemaRow(_ row: CaptureRecordRow) -> some View {
        let choices = choiceCandidates(for: row)
        let fieldRule: String? = {
            guard row.key == presentation.activeFieldKey, row.kind != "choices" else { return nil }
            return activeNonChoiceFieldDescription
        }()
        return VStack(spacing: 0) {
            RecordCardRowView(
                row: row,
                isActive: row.key == presentation.activeFieldKey
                    || row.key == presentation.selectedRowKey,
                candidates: candidates(for: row),
                choiceWellVisible: !choices.isEmpty,
                selectedCandidateIndex: completion.selectedCompletionIndex,
                editAvailable: editAvailable(for: row),
                diagnostic: diagnostic(for: row),
                increaseContrast: increaseContrast,
                onSelectField: { selectField(row) },
                onAccept: acceptCandidate,
                onEdit: { _ = model.editRecordField() }
            )
            .frame(
                maxWidth: .infinity,
                minHeight: CapturePanelLayout.recordCardRowHeight,
                alignment: .leading
            )
            if !choices.isEmpty {
                RecordCardChoiceWell(
                    candidates: choices,
                    fieldDescription: activeChoiceFieldDescription,
                    selectedIndex: completion.selectedCompletionIndex,
                    showsBreadcrumbs: showsChoiceBreadcrumbs,
                    increaseContrast: increaseContrast,
                    onAccept: acceptCandidate
                )
                .padding(.leading, 22)
                .frame(height: policy.choiceWellHeight, alignment: .top)
            } else if let fieldRule {
                Text(fieldRule)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: CapturePanelLayout.recordCardFieldRuleHeight,
                        alignment: .leading
                    )
                    .padding(.leading, 22)
                    .help(fieldRule)
                    .accessibilityLabel(RecordCardAccessibility.fieldRuleLabel(fieldRule))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choiceCandidates(for row: CaptureRecordRow) -> [CaptureCompletionCandidate] {
        let live = previewMode || model.recordCompletionListVisible
        guard live, row.picksFromList,
            let response = completion.completionResponse,
            response.context == "record_value",
            (response.record?.field ?? presentation.activeFieldKey) == row.key
        else {
            return []
        }
        return response.candidates
    }

    @ViewBuilder
    private func candidateList(_ candidates: [CaptureCompletionCandidate]) -> some View {
        let selected = completion.selectedCompletionIndex
        let showsDescriptions = candidates.contains { !($0.description ?? "").isEmpty }
        let rowHeight: CGFloat =
            showsDescriptions
            ? CapturePanelLayout.recordCardFieldDescribedRowHeight
            : CapturePanelLayout.recordCardRowHeight
        if previewMode {
            VStack(spacing: 0) {
                ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                    RecordCardFieldCandidateRow(
                        candidate: candidate,
                        isSelected: index == selected,
                        showsDescription: showsDescriptions,
                        increaseContrast: increaseContrast,
                        onAccept: { acceptCandidate(candidate) }
                    )
                    .frame(
                        maxWidth: .infinity,
                        minHeight: rowHeight,
                        alignment: .leading
                    )
                    .id(index)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: policy.listViewportHeight, alignment: .top)
            .clipped()
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(candidates.enumerated()), id: \.element.id) {
                            index,
                            candidate in
                            RecordCardFieldCandidateRow(
                                candidate: candidate,
                                isSelected: index == selected,
                                showsDescription: showsDescriptions,
                                increaseContrast: increaseContrast,
                                onAccept: { acceptCandidate(candidate) }
                            )
                            .frame(
                                maxWidth: .infinity,
                                minHeight: rowHeight,
                                alignment: .leading
                            )
                            .id(index)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity)
                .frame(height: policy.listViewportHeight)
                .onAppear {
                    if let selected {
                        proxy.scrollTo(selected, anchor: .center)
                    }
                }
                .onChange(of: selected) { _, index in
                    if let index {
                        proxy.scrollTo(index, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func changesSection(_ lines: [CaptureNoteFileLine]) -> some View {
        let visible = Array(lines.prefix(CapturePanelLayout.recordCardChangesMaxRows))
        let extra = lines.count - visible.count
        VStack(alignment: .leading, spacing: 0) {
            Text("Changes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(
                    maxWidth: .infinity,
                    minHeight: CapturePanelLayout.recordCardChangesHeaderHeight,
                    alignment: .leading
                )
            ForEach(Array(visible.enumerated()), id: \.offset) { _, line in
                RecordChangeLineView(line: line, compact: true)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: CapturePanelLayout.recordCardChangeRowHeight,
                        alignment: .leading
                    )
            }
            if extra > 0 {
                Text("+\(extra) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: CapturePanelLayout.recordCardChangesMoreHeight,
                        alignment: .leading
                    )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Changes, \(lines.count) lines")
        .allowsHitTesting(false)
    }

    private var moreControl: some View {
        Button {
            model.setRecordMoreExpanded(!presentation.isMoreExpanded)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: presentation.isMoreExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
                Text(presentation.moreLabel)
                    .font(.caption.weight(.semibold))
                Spacer()
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("record-more")
        .accessibilityLabel(presentation.moreLabel)
        .accessibilityHint(
            presentation.isMoreExpanded
                ? "Hides optional fields"
                : "Shows optional fields"
        )
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(footerCopy)
                .font(.caption.monospaced())
                .foregroundStyle(footerIsRefusal ? Color(nsColor: .systemRed) : .secondary)
                .lineLimit(2)
            Spacer(minLength: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(footerCopy)
    }

    private var footerResolved: (text: String, isRefusal: Bool) {
        CaptureRecordFooterMessage.copy(
            statusText: model.statusText,
            statusIsRefusal: model.statusIsRefusal,
            errorDiagnostic: editor.latestParse?.diagnostics.first {
                $0.severity == "error"
            }?.message,
            footerHint: presentation.footerHint
        )
    }

    private var footerIsRefusal: Bool {
        footerResolved.isRefusal
    }

    private var footerCopy: String {
        footerResolved.text
    }

    private var fieldCandidates: [CaptureCompletionCandidate] {
        let live = previewMode || model.recordCompletionListVisible
        guard live,
            let response = completion.completionResponse,
            response.context == "record_field",
            !response.candidates.isEmpty
        else {
            return []
        }
        return response.candidates
    }

    private func candidates(for row: CaptureRecordRow) -> [CaptureCompletionCandidate] {
        let live = previewMode || model.recordCompletionListVisible
        guard live, let response = completion.completionResponse else {
            return []
        }
        let field = response.record?.field ?? presentation.activeFieldKey
        guard response.context == "record_value", field == row.key else {
            return []
        }
        return response.candidates
    }

    private func editAvailable(for row: CaptureRecordRow) -> Bool {
        let field = completion.completionResponse?.record?.field ?? presentation.activeFieldKey
        let live = previewMode || model.recordEditAvailable
        return live && field == row.key && completion.completionResponse?.record?.edit != nil
    }

    private func diagnostic(for row: CaptureRecordRow) -> String? {
        guard let parse = editor.latestParse else {
            return nil
        }
        let field = presentation.record.fields.first { $0.key == row.key }
        return parse.diagnostics.first { diagnostic in
            guard diagnostic.severity == "error", let range = diagnostic.range else {
                return false
            }
            if let fieldRange = field?.range,
                range.start <= fieldRange.end && range.end >= fieldRange.start
            {
                return true
            }
            return field?.valueRanges.contains {
                range.start <= $0.end && range.end >= $0.start
            } == true
        }?.message
    }

    private func selectField(_ row: CaptureRecordRow) {
        _ = model.requestRecordField(row.key)
    }

    private func acceptCandidate(_ candidate: CaptureCompletionCandidate) {
        _ = model.acceptRecordCandidate(candidate)
    }
}

@available(macOS 26.0, *)
private struct RecordCardRowView: View {
    let row: CaptureRecordRow
    let isActive: Bool
    let candidates: [CaptureCompletionCandidate]
    let choiceWellVisible: Bool
    let selectedCandidateIndex: Int?
    let editAvailable: Bool
    let diagnostic: String?
    let increaseContrast: Bool
    let onSelectField: () -> Void
    let onAccept: (CaptureCompletionCandidate) -> Void
    let onEdit: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: row.stateSymbolName)
                .foregroundStyle(stateColor)
                .frame(width: 14)
                .accessibilityHidden(true)
            Button(action: onSelectField) {
                Text(row.label)
                    .font(.callout.weight(isActive ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(width: 92, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("record-field-\(row.key)")
            .accessibilityLabel(row.accessibilityLabel)
            .accessibilityAddTraits(isActive ? .isSelected : [])

            valueContent
                .frame(maxWidth: .infinity, alignment: .leading)

            if row.source == "default" {
                Text("default")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Default")
            }
            if let attribution = row.ruleAttribution {
                Text(attribution)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(
                        row.isConditionallyRequired
                            ? "Required by rule \(attribution)"
                            : "Filled by rule \(attribution)"
                    )
            }
            if row.isConditionallyRequired {
                Text("required")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
                    .foregroundStyle(Color(nsColor: .systemOrange))
                    .accessibilityLabel("Required by rule")
            }
            if editAvailable {
                Button("Edit", action: onEdit)
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("record-edit")
                    .accessibilityLabel("Edit \(row.label)")
                    .accessibilityHint("Edits the value in the draft")
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
        .background(isActive ? Color.primary.opacity(increaseContrast ? 0.12 : 0.06) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelectField)
    }

    @ViewBuilder
    private var valueContent: some View {
        switch row.valueMode(
            hasCandidates: !candidates.isEmpty,
            hasDiagnostic: diagnostic != nil
        ) {
        case .candidates:
            if row.picksFromList {
                if choiceWellVisible {
                    displayValue
                } else {
                    choiceCapsules(candidates)
                }
            } else {
                inlineValues(candidates)
            }
        case .changed:
            HStack(spacing: 6) {
                Text(row.beforeDisplay ?? "")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .strikethrough()
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityHidden(true)
                Text("→")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(row.display ?? "")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(stateColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.accessibilityLabel)
        case .display:
            HStack(spacing: 6) {
                Text(row.display ?? "")
                    .font(.callout)
                    .foregroundStyle(stateColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if row.state == "missing" {
                    fillHint
                }
                Spacer(minLength: 0)
            }
        case .choices:
            schemaChoiceCapsules
        case .diagnostic:
            HStack(spacing: 6) {
                Text(diagnostic ?? "")
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
        case .fillHint:
            HStack(spacing: 6) {
                fillHint
                Spacer(minLength: 0)
            }
        case .empty:
            Spacer(minLength: 0)
        }
    }

    private var displayValue: some View {
        HStack(spacing: 6) {
            Text(row.display ?? "")
                .font(.callout)
                .foregroundStyle(stateColor)
                .lineLimit(1)
                .truncationMode(.tail)
            if row.state == "missing" {
                fillHint
            }
            Spacer(minLength: 0)
        }
    }

    private var fillHint: some View {
        Text("⇥ fill")
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .accessibilityLabel("Fill \(row.label)")
    }

    private var schemaChoiceCapsules: some View {
        HStack(spacing: 6) {
            ForEach(row.choices, id: \.value) { choice in
                Button(choice.label.isEmpty ? choice.value : choice.label, action: onSelectField)
                    .font(.caption)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("record-choice-\(choice.value)")
                    .accessibilityLabel(choice.label.isEmpty ? choice.value : choice.label)
                    .accessibilityHint("Requests \(row.label)")
            }
        }
        .lineLimit(1)
    }

    private func choiceCapsules(_ candidates: [CaptureCompletionCandidate]) -> some View {
        valueScroller(candidates, capsule: true)
    }

    private func inlineValues(_ candidates: [CaptureCompletionCandidate]) -> some View {
        valueScroller(candidates, capsule: false)
    }

    private func valueScroller(
        _ candidates: [CaptureCompletionCandidate],
        capsule: Bool
    ) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(
                        Array(candidates.enumerated()),
                        id: \.element.id
                    ) { index, candidate in
                        let title = RecordCardValueCandidate.title(candidate)
                        let selected = index == selectedCandidateIndex
                        let identifier =
                            "record-choice-\(candidate.recordValue ?? candidate.replacement)"
                        if !RecordCardValueCandidate.isVisible(candidate) {
                            EmptyView()
                                .accessibilityHidden(true)
                                .id(index)
                        } else {
                            Button(title) { onAccept(candidate) }
                                .font(capsule ? .caption.weight(.semibold) : .caption)
                                .padding(.horizontal, capsule ? 7 : 4)
                                .padding(.vertical, capsule ? 3 : 1)
                                .background(
                                    selected
                                        ? Color.primary.opacity(increaseContrast ? 0.18 : 0.10)
                                        : (capsule ? Color.primary.opacity(0.06) : Color.clear),
                                    in: Capsule()
                                )
                                .buttonStyle(.plain)
                                .accessibilityIdentifier(identifier)
                                .accessibilityLabel(title)
                                .accessibilityHint("Accepts this \(row.label) value")
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .id(index)
                        }
                    }
                }
                .lineLimit(1)
            }
            .onAppear {
                if let selectedCandidateIndex {
                    proxy.scrollTo(selectedCandidateIndex, anchor: .center)
                }
            }
            .onChange(of: selectedCandidateIndex) { _, index in
                if let index {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }

    private var stateColor: Color {
        CaptureEditorPalette.recordFieldValueColor(
            state: row.state,
            increaseContrast: increaseContrast
        )
    }
}

@available(macOS 26.0, *)
private struct RecordCardFieldCandidateRow: View {
    let candidate: CaptureCompletionCandidate
    let isSelected: Bool
    var showsDescription = false
    let increaseContrast: Bool
    let onAccept: () -> Void

    private var label: String {
        candidate.label ?? candidate.key ?? candidate.replacement
    }

    private var fieldDescription: String? {
        guard let description = candidate.description, !description.isEmpty else { return nil }
        return description
    }

    private var accessibilityLabel: String {
        RecordCardAccessibility.fieldCandidateLabel(
            label: label,
            description: fieldDescription
        )
    }

    var body: some View {
        Button(action: onAccept) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "list.bullet")
                        .frame(width: 14)
                        .accessibilityHidden(true)
                    Text(label)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(width: 92, alignment: .leading)
                    Text(candidate.replacement)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if showsDescription {
                    Text(fieldDescription ?? " ")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 22)
                        .help(fieldDescription ?? "")
                        .accessibilityHidden((fieldDescription ?? "").isEmpty)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 2)
        .background(
            isSelected ? Color.primary.opacity(increaseContrast ? 0.12 : 0.06) : Color.clear
        )
        .accessibilityIdentifier("record-field-candidate-\(candidate.key ?? candidate.replacement)")
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Inserts this field")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

@available(macOS 26.0, *)
private struct RecordCardChoiceWell: View {
    let candidates: [CaptureCompletionCandidate]
    let fieldDescription: String?
    let selectedIndex: Int?
    let showsBreadcrumbs: Bool
    let increaseContrast: Bool
    let onAccept: (CaptureCompletionCandidate) -> Void

    private var hasDescriptions: Bool {
        candidates.contains {
            !($0.description ?? "").isEmpty
                || CaptureRuleGloss.line(for: $0.ruleEffects) != nil
        }
    }

    private var rowHeight: CGFloat {
        hasDescriptions
            ? CapturePanelLayout.recordCardChoiceDescribedRowHeight
            : CapturePanelLayout.recordCardChoiceRowHeight
    }

    private var visibleRows: Int {
        min(candidates.count, CapturePanelLayout.recordCardChoiceMaxRows)
    }

    private var contentHeight: CGFloat {
        CGFloat(visibleRows) * rowHeight
            + (fieldRule == nil ? 0 : CapturePanelLayout.recordCardChoiceFieldRuleHeight)
    }

    private var fieldRule: String? {
        guard let fieldDescription, !fieldDescription.isEmpty else { return nil }
        return fieldDescription
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let fieldRule {
                        Text(fieldRule)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(
                                maxWidth: .infinity,
                                minHeight: CapturePanelLayout.recordCardChoiceFieldRuleHeight,
                                alignment: .leading
                            )
                            .help(fieldRule)
                            .accessibilityLabel(RecordCardAccessibility.fieldRuleLabel(fieldRule))
                    }
                    ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                        RecordCardChoiceCandidateRow(
                            candidate: candidate,
                            isSelected: index == selectedIndex,
                            showsBreadcrumb: showsBreadcrumbs || candidate.isHome,
                            showsDescription: hasDescriptions,
                            increaseContrast: increaseContrast,
                            rowHeight: rowHeight,
                            onAccept: { onAccept(candidate) }
                        )
                        .id(index)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, CapturePanelLayout.recordCardChoiceWellVerticalPadding)
            }
            .frame(height: contentHeight + 2 * CapturePanelLayout.recordCardChoiceWellVerticalPadding)
            .background(Color.primary.opacity(increaseContrast ? 0.07 : 0.035))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.primary.opacity(increaseContrast ? 0.22 : 0.08), lineWidth: 0.5)
            }
            .onAppear {
                if let selectedIndex {
                    proxy.scrollTo(selectedIndex, anchor: .center)
                }
            }
            .onChange(of: selectedIndex) { _, index in
                if let index {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }
}

extension CaptureCompletionCandidate {
    /// An area or root project offered as a field's value.
    fileprivate var isHome: Bool { kind == "area" || kind == "root" }
}

@available(macOS 26.0, *)
private struct RecordCardChoiceCandidateRow: View {
    let candidate: CaptureCompletionCandidate
    let isSelected: Bool
    let showsBreadcrumb: Bool
    let showsDescription: Bool
    let increaseContrast: Bool
    let rowHeight: CGFloat
    let onAccept: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var label: String {
        candidate.label ?? candidate.display ?? candidate.recordValue ?? candidate.replacement
    }

    private var captionText: String? {
        let parts =
            [candidate.description, CaptureRuleGloss.line(for: candidate.ruleEffects)]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var accessibilityLabel: String {
        [label, showsBreadcrumb ? candidate.detail : nil, captionText]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    var body: some View {
        Button(action: onAccept) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if candidate.isHome, let hue = candidate.hue {
                        Circle()
                            .fill(PomodoroHomeColor.color(for: hue, scheme: colorScheme))
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                    }
                    Text(label)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if showsBreadcrumb, let breadcrumb = candidate.detail, !breadcrumb.isEmpty {
                        Spacer(minLength: 4)
                        Text(breadcrumb)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if showsDescription || captionText != nil {
                    Text(captionText ?? " ")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(captionText == nil)
                }
            }
            .padding(.leading, CGFloat(max(candidate.depth ?? 0, 0)) * 14)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                isSelected
                    ? Color.primary.opacity(increaseContrast ? 0.18 : 0.10)
                    : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("record-choice-\(candidate.recordValue ?? candidate.replacement)")
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Accepts this choice")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
