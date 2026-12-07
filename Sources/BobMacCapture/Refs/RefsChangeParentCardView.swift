import AppKit
import CaptureCore
import RefsCore
import SwiftUI

/// Bob Refs' Change Parent card: a focused destination filter over the
/// shared target cache, compact rows with Bob's dry-run consequence
/// strip, and a serialized offline apply with a ⌘Z move-back offer.
@available(macOS 26.0, *)
struct RefsChangeParentCardView: View {
    let card: RefsReparentCard
    let focusSequence: UInt64
    var previewMode = false
    let onQueryChange: (String) -> Void
    let onRowTap: (Int) -> Void

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            header
            filter
            rows
            consequenceStrip
            footerState
        }
        .padding(RefsVisualTokens.inspectorPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Change parent")
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "folder")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(RefsReparentPresentation.headerTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(card.title)
                    .font(.headline)
                    .lineLimit(2)
                    .truncationMode(.tail)
                Text(currentParentCaption)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var currentParentCaption: String {
        if let currentParent = card.currentParent, !currentParent.isEmpty {
            return "Currently under \(currentParent)"
        }
        return "No parent"
    }

    private var filter: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if previewMode {
                Text(card.query.isEmpty ? placeholder : card.query)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(card.query.isEmpty ? .tertiary : .primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                RefsChangeParentFilterField(
                    text: card.query,
                    placeholder: placeholder,
                    isEnabled: card.phase != .applying,
                    focusSequence: focusSequence,
                    onTextChange: onQueryChange
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 34)
        .background(.background.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .stroke(.primary.opacity(contrast == .increased ? 0.28 : 0.12))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(RefsReparentPresentation.filterPlaceholder)
    }

    private var placeholder: String {
        RefsReparentPresentation.filterPlaceholder
    }

    @ViewBuilder
    private var rows: some View {
        switch card.phase {
        case .loading:
            VStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(.secondary.opacity(0.16))
                            .frame(width: 126, height: 11)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 38)
                }
            }
            .accessibilityLabel("Loading destinations")
        case .ready, .applying, .failed:
            if card.visibleTargets.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(RefsReparentPresentation.emptyTargets)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .accessibilityElement(children: .combine)
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(
                            Array(card.visibleTargets.enumerated()), id: \.offset
                        ) { index, target in
                            destinationRow(target, index: index)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func destinationRow(_ target: CaptureTarget, index: Int) -> some View {
        let selected = card.selectedRoute == target.route
        let label =
            "\(RefsReparentPresentation.rowTitle(for: target)), \(RefsReparentPresentation.rowDetail(for: target, currentParent: card.currentParent))\(selected ? ", selected" : "")"
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(RefsReparentPresentation.rowTitle(for: target))
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if selected { RefsChangeParentReturnKeycap() }
                }
                Text(
                    RefsReparentPresentation.rowDetail(
                        for: target, currentParent: card.currentParent)
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 42)
        .background(rowBackground(selected: selected))
        .contentShape(Rectangle())
        .onTapGesture { onRowTap(index) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onRowTap(index) }
    }

    private func rowBackground(selected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(selected ? Color.accentColor.opacity(0.12) : .clear)
    }

    @ViewBuilder
    private var consequenceStrip: some View {
        if card.previewState == .pending {
            Text(RefsReparentPresentation.previewPending)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .accessibilityLabel(RefsReparentPresentation.previewPending)
        } else if let consequence = RefsReparentPresentation.consequence(for: card) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(consequence.lines.enumerated()), id: \.offset) { _, line in
                    Text(line.text)
                        .font(.caption)
                        .foregroundStyle(toneColor(line.tone))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .padding(.top, 3)
            .overlay(alignment: .top) {
                Rectangle().fill(.primary.opacity(0.08)).frame(height: 0.5)
            }
            .opacity(consequence.isStale ? 0.48 : 1)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                consequence.lines.map(\.text).joined(separator: ". ")
            )
        }
    }

    private func toneColor(_ tone: RefsReparentConsequenceLine.Tone) -> Color {
        switch tone {
        case .primary:
            return .primary
        case .secondary:
            return .secondary
        case .warning:
            return .orange
        case .problem:
            return .red
        }
    }

    @ViewBuilder
    private var footerState: some View {
        switch card.phase {
        case .loading:
            Text("Loading targets…")
                .font(.caption)
                .foregroundStyle(.tertiary)
        case .applying:
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text(RefsReparentPresentation.applying)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Changing parent reference")
        case .failed:
            Text("Return previews again · Esc cancels")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .ready:
            Text(card.canApply ? "Return applies the move · Esc cancels" : hintText)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var hintText: String {
        if card.visibleTargets.isEmpty {
            return "Esc closes"
        }
        if card.previewState == .pending {
            return "Asking Bob… · Esc cancels"
        }
        return "Choose a destination · Esc cancels"
    }
}

@available(macOS 26.0, *)
private struct RefsChangeParentFilterField: NSViewRepresentable {
    let text: String
    let placeholder: String
    let isEnabled: Bool
    let focusSequence: UInt64
    let onTextChange: (String) -> Void

    func makeNSView(context: Context) -> CapturePickerFilterNSTextField {
        let field = CapturePickerFilterNSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        field.delegate = context.coordinator
        field.setAccessibilityIdentifier(refsChangeParentFieldAccessibilityIdentifier)
        field.setAccessibilityLabel(RefsReparentPresentation.filterPlaceholder)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: CapturePickerFilterNSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        if field.placeholderString != placeholder { field.placeholderString = placeholder }
        field.isEnabled = isEnabled
        guard context.coordinator.appliedFocusSequence != focusSequence else { return }
        context.coordinator.appliedFocusSequence = focusSequence
        field.requestFirstResponder()
        DispatchQueue.main.async { [weak field] in
            guard let field, !field.holdsFirstResponder else { return }
            field.requestFirstResponder()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: RefsChangeParentFilterField
        var appliedFocusSequence: UInt64?

        init(parent: RefsChangeParentFilterField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.onTextChange(field.stringValue)
        }
    }
}

@available(macOS 26.0, *)
private struct RefsChangeParentReturnKeycap: View {
    var body: some View {
        Text("↵")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
            .accessibilityHidden(true)
    }
}
