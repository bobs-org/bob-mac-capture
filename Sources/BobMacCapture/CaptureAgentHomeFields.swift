import AppKit
import CaptureCore
import SwiftUI

extension CapturePanelLayout {
    static let agentFieldHeight: CGFloat = 38
    static let agentHomeRowHeight: CGFloat = 30
    static let agentHomeMaxVisibleRows = 4
    static let agentStatusHeight: CGFloat = 32
    static let agentLabelWidth: CGFloat = 44
}

/// A filter field that says when it takes the keyboard, by a click as well, so
/// a card with two fields always knows which one has it.
@available(macOS 26.0, *)
final class CaptureFocusReportingFilterField: CapturePickerFilterNSTextField {
    var didTakeFocus: () -> Void = {}

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took { didTakeFocus() }
        return took
    }

    override func requestFirstResponder() {
        // Claiming focus again would select what is being typed.
        guard !holdsFirstResponder else { return }
        super.requestFirstResponder()
    }
}

/// The File under card's content for a task tagged `#agent`: where it lives,
/// what it is called, and what Bob will do with it. Only what is missing can
/// be edited.
@available(macOS 26.0, *)
struct CaptureAgentHomeFields<Homes: View>: View {
    @ObservedObject var model: CapturePanelModel
    let picker: CaptureRefParentPickerState
    let agent: CaptureAgentHomeState
    var previewMode = false
    @ViewBuilder let homes: Homes

    var body: some View {
        VStack(spacing: 0) {
            titleBar
                .frame(height: CapturePanelLayout.refParentBarHeight)
            homeField
                .frame(height: CapturePanelLayout.agentFieldHeight)
            if agent.need.needsHome {
                homes
            }
            if agent.need.needsName {
                nameField
                    .frame(height: CapturePanelLayout.agentFieldHeight)
            }
            statusLine
                .frame(height: CapturePanelLayout.agentStatusHeight)
        }
    }

    private var titleBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Text("🤖")
                    .accessibilityHidden(true)
                Text(agent.headerTitle)
                    .fontWeight(.semibold)
            }
            .font(.caption)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.background.opacity(0.45), in: Capsule())
            Text(agent.contextLine)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .accessibilityElement(children: .combine)
    }

    private var homeField: some View {
        row("Home") {
            if !agent.need.needsHome {
                Text(agent.need.home ?? "")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if previewMode {
                field(isActive: agent.field == .home) {
                    Text(picker.filterText.isEmpty ? homePlaceholder : picker.filterText)
                        .foregroundStyle(picker.filterText.isEmpty ? .tertiary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                field(isActive: agent.field == .home) {
                    CapturePickerFilterField(
                        text: picker.filterText,
                        placeholder: homePlaceholder,
                        accessibilityLabel: "Home for this task",
                        focusRequest: model.focusRequest,
                        onTextChange: { model.updateRefParentPickerFilter($0) },
                        fieldIdentifier: refParentPickerFilterFieldAccessibilityIdentifier,
                        focusTarget: .refParentFilter,
                        fontSize: NSFont.systemFontSize,
                        makeField: {
                            let field = CaptureFocusReportingFilterField()
                            field.didTakeFocus = { [weak model] in model?.focusAgentCard(.home) }
                            return field
                        }
                    )
                }
            }
        }
    }

    private var homePlaceholder: String { "Filter areas and projects" }

    private var nameField: some View {
        row("Name") {
            field(isActive: agent.field == .name) {
                HStack(spacing: 0) {
                    Text("^")
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                        .foregroundStyle(CaptureEditorPalette.color(for: .blockID))
                        .accessibilityHidden(true)
                    if previewMode {
                        Text(agent.name)
                            .font(.system(.body, design: .monospaced))
                            .lineLimit(1)
                            .padding(.horizontal, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        BlockIDField(
                            text: Binding(
                                get: { model.refParentPicker?.agent?.name ?? "" },
                                set: { model.updateAgentCardName($0) }
                            ),
                            isEnabled: true,
                            focusRequest: model.focusRequest,
                            focusDidChange: { _ in },
                            accessibilityLabel: "Name for this task",
                            didTakeFocus: { [weak model] in model?.focusAgentCard(.name) }
                        )
                        .padding(.horizontal, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .opacity(picker.isAgentNameStale ? 0.5 : 1)
            }
            Button {
                model.cycleAgentCardName(by: 1)
            } label: {
                Text("⇥ next idea")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("Next name")
        }
    }

    private var statusLine: some View {
        let line = picker.agentStatusLine
        return Text(line?.text ?? "")
            .font(.caption)
            .foregroundStyle(
                line?.isProblem == true
                    ? AnyShapeStyle(Color.orange)
                    : AnyShapeStyle(line?.isDimmed == true ? .tertiary : .secondary)
            )
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .help(line?.text ?? "")
            .accessibilityHidden(line == nil)
    }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: CapturePanelLayout.agentLabelWidth, alignment: .leading)
            content()
        }
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func field(isActive: Bool, @ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
            .background(.background.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        isActive ? Color.accentColor.opacity(0.8) : Color.secondary.opacity(0.24),
                        lineWidth: isActive ? 1 : 0.5
                    )
            )
    }
}

/// One home on one line, with its kind and the notes above it.
@available(macOS 26.0, *)
struct CaptureAgentHomeRow: View {
    let target: CaptureTarget
    let detail: String
    let isHighlighted: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: target.kind == "project" ? "folder" : "square.stack")
                    .foregroundStyle(isHighlighted ? Color.accentColor : Color.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(CaptureRefFileUnder.displayName(for: target))
                    .font(.callout.weight(isHighlighted ? .semibold : .regular))
                    .layoutPriority(1)
                Spacer(minLength: 8)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .truncationMode(.head)
            }
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: CapturePanelLayout.agentHomeRowHeight - 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.accentColor.opacity(0.14))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(CaptureRefFileUnder.displayName(for: target)), \(detail)")
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}

/// Bob's quiet preview lines about agent tasks: what one still needs, and
/// where today's note will link it.
@available(macOS 26.0, *)
struct CaptureAgentPreviewLines: View {
    let handoff: CaptureAgentHandoff
    let draft: String

    var body: some View {
        let lines =
            CaptureAgentPresentation.needLines(handoff.needs, in: draft)
            + CaptureAgentPresentation.linkLines(handoff.dayLinks)
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            Text(line.text)
                .font(.caption)
                .foregroundStyle(line.isDimmed ? .tertiary : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(
                    line.text.replacingOccurrences(of: "↩ choose", with: "press Return to choose"))
        }
    }
}
