import AppKit
import CaptureCore
import RefsCore
import SwiftUI

/// Bob Refs' ⌘P scope picker, in the Change Parent card's chrome: a
/// focused filter over rows frozen from bob's `parent_chain`, with All
/// pinned first. Each row shows the route, a kind badge, the ancestor
/// crumb, and its counts; closed projects are dimmed with a "closed"
/// caption. Return commits through the pure core state.
@available(macOS 26.0, *)
struct RefsScopeFilterCardView: View {
    let card: RefsScopeFilterPicker
    let note: String?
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
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(note)
            }
            Text(hintText)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(RefsVisualTokens.inspectorPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(RefsScopeFilterPresentation.cardTitle)
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(RefsScopeFilterPresentation.cardTitle)
                    .font(.headline)
                    .lineLimit(1)
                Text(currentScopeCaption)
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

    private var currentScopeCaption: String {
        if case .route(let route) = card.activeFilter {
            return "Currently scoped to \(route)"
        }
        return "Currently showing every reference"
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
                RefsScopeFilterField(
                    text: card.query,
                    placeholder: placeholder,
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
        .accessibilityLabel(placeholder)
    }

    private var placeholder: String {
        RefsScopeFilterPresentation.filterPlaceholder
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array(card.visibleRows.enumerated()), id: \.element.id) {
                        index, row in
                        scopeRow(row, index: index)
                            .id(row.id)
                    }
                    if card.visibleRows.count == 1, !card.query.isEmpty {
                        Text("No project or area matches “\(card.query)”")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 7)
                            .padding(.top, 6)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: card.selectedRow?.id) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
        }
    }

    private func isActive(_ row: RefsScopeFilterPickerRow) -> Bool {
        switch card.activeFilter {
        case .all:
            return row.isAll
        case .route(let route):
            guard let rowRoute = row.route else { return false }
            return RefsScopeFilter.routeKey(for: route, ignoringMarkdownExtension: true)
                == RefsScopeFilter.routeKey(for: rowRoute, ignoringMarkdownExtension: true)
        }
    }

    private func scopeRow(_ row: RefsScopeFilterPickerRow, index: Int) -> some View {
        let selected = card.selectedRow?.id == row.id
        let active = isActive(row)
        let label = RefsScopeFilterPresentation.rowLabel(
            row, isActive: active, isSelected: selected)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(row.isAll ? "All references" : row.title)
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let badge = RefsScopeFilterPresentation.badge(row) {
                        Text(badge)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.primary.opacity(0.07), in: Capsule())
                    }
                    if row.closed {
                        Text("closed")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if active {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Spacer(minLength: 0)
                    if selected { RefsScopeFilterReturnKeycap() }
                }
                HStack(spacing: 6) {
                    Text(detailText(for: row))
                        .lineLimit(1)
                        .truncationMode(.head)
                    Spacer(minLength: 0)
                    Text(RefsScopeFilterPresentation.countCaption(row))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 42)
        .opacity(row.closed ? 0.55 : 1)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(selected ? Color.accentColor.opacity(0.12) : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture { onRowTap(index) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onRowTap(index) }
    }

    private func detailText(for row: RefsScopeFilterPickerRow) -> String {
        if row.isAll {
            if case .route = card.activeFilter {
                return "Clears the scope"
            }
            return "Every project and area"
        }
        if let crumb = RefsScopeFilterPresentation.crumb(row) {
            return "in \(crumb)"
        }
        return row.group == .collection ? "Reference collection" : "Top level"
    }

    private var hintText: String {
        if card.visibleRows.count == 1, !card.query.isEmpty {
            return "Esc cancels"
        }
        if card.selectedRow?.isAll == true {
            if case .route = card.activeFilter {
                return "Return clears the scope · Esc cancels"
            }
            return "Return closes · Esc cancels"
        }
        return "Return scopes the list · Esc cancels"
    }
}

@available(macOS 26.0, *)
private struct RefsScopeFilterField: NSViewRepresentable {
    let text: String
    let placeholder: String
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
        field.setAccessibilityIdentifier(refsScopeFilterFieldAccessibilityIdentifier)
        field.setAccessibilityLabel(RefsScopeFilterPresentation.filterPlaceholder)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: CapturePickerFilterNSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        if field.placeholderString != placeholder { field.placeholderString = placeholder }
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
        var parent: RefsScopeFilterField
        var appliedFocusSequence: UInt64?

        init(parent: RefsScopeFilterField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.onTextChange(field.stringValue)
        }
    }
}

@available(macOS 26.0, *)
private struct RefsScopeFilterReturnKeycap: View {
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
