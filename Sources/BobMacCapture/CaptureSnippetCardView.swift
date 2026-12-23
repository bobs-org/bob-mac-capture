import AppKit
import CaptureCore
import SwiftUI

/// Sizes the New snippet card. Its height never changes: the Text field always shows three
/// lines, and the status line is there even when it has little to say.
@available(macOS 26.0, *)
struct CaptureSnippetCardHeightPolicy: Equatable {
    static let padding: CGFloat = 12
    static let headerHeight: CGFloat = 20
    static let headerSpacing: CGFloat = 10
    static let rowSpacing: CGFloat = 8
    static let triggerHeight: CGFloat = 28
    static let textLines = 3
    static let statusHeight: CGFloat = 20
    static let footerSpacing: CGFloat = 6
    static let footerHeight: CGFloat = 16

    static let textHeight: CGFloat = {
        let line = NSLayoutManager().defaultLineHeight(for: CaptureSnippetTextNSTextView.bodyFont)
        return (line * CGFloat(textLines)).rounded(.up) + CaptureSnippetTextField.verticalInset * 2
    }()

    var idealHeight: CGFloat {
        Self.padding * 2 + Self.headerHeight + Self.headerSpacing + Self.triggerHeight
            + Self.rowSpacing + Self.textHeight + Self.rowSpacing + Self.statusHeight
            + Self.footerSpacing + Self.footerHeight
    }

    var auxiliaryHeight: CapturePanelAuxiliaryHeight {
        CapturePanelAuxiliaryHeight(idealHeight: idealHeight, minimumVisibleHeight: idealHeight)
    }
}

@available(macOS 26.0, *)
struct CaptureSnippetCardView: View {
    @ObservedObject var state: CaptureSnippetCardPresentationState

    private typealias Layout = CaptureSnippetCardHeightPolicy
    private let labelWidth: CGFloat = 52

    /// An overlay cannot change the size of what it covers. Without it, every key typed here
    /// would lay out the whole capture panel again.
    var body: some View {
        Color.clear
            .frame(height: Layout().idealHeight)
            .overlay {
                if let card = state.card {
                    content(card)
                }
            }
    }

    private func content(_ card: CaptureSnippetCardState) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(card)
                .frame(height: Layout.headerHeight)
                .padding(.bottom, Layout.headerSpacing)
            triggerRow(card)
                .padding(.bottom, Layout.rowSpacing)
            textRow(card)
                .padding(.bottom, Layout.rowSpacing)
            CaptureSnippetStatusLine(status: card.status)
                .frame(height: Layout.statusHeight)
                .padding(.bottom, Layout.footerSpacing)
            footer(card)
                .frame(height: Layout.footerHeight)
        }
        .padding(Layout.padding)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .capturePanelWellHairline(cornerRadius: 8)
        .shadow(radius: 12, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(card.title)
    }

    private func header(_ card: CaptureSnippetCardState) -> some View {
        HStack(spacing: 7) {
            Text("⇥")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(card.title)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
                .accessibilitySortPriority(5)
            Spacer(minLength: 8)
            Button(action: state.flipScope) {
                Text(card.scopeLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.secondary.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(card.isTriggerLocked)
            .help(
                card.scope == .global
                    ? "Works everywhere. Control-S keeps it to SASE recipes."
                    : "Works only in SASE recipes. Control-S makes it global."
            )
            .accessibilityLabel("Scope")
            .accessibilityValue(card.scopeLabel)
            .accessibilitySortPriority(3)
        }
        .font(.callout)
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(width: labelWidth, alignment: .leading)
            .accessibilityHidden(true)
    }

    private func triggerRow(_ card: CaptureSnippetCardState) -> some View {
        HStack(spacing: 10) {
            label("Trigger")
            CapturePickerFilterField(
                text: card.trigger,
                placeholder: "",
                accessibilityLabel: "Trigger",
                focusRequest: CapturePanelFocusRequest(
                    sequence: state.triggerFocusSequence,
                    target: card.focus == .trigger ? .snippetCardTrigger : .snippetCard),
                onTextChange: state.setTrigger,
                fieldIdentifier: snippetCardTriggerAccessibilityIdentifier,
                focusTarget: .snippetCardTrigger,
                fontSize: CaptureSnippetTextNSTextView.bodyFont.pointSize,
                makeField: {
                    let field = CaptureSnippetTriggerNSTextField()
                    field.onFocus = { state.fieldDidTakeFocus(.trigger) }
                    return field
                }
            )
            .frame(height: 18)
            .padding(.horizontal, CaptureSnippetTextField.horizontalInset)
            .frame(width: 210, height: Layout.triggerHeight)
            .modifier(CaptureSnippetFieldWell(isFocused: card.focus == .trigger))
            .opacity(card.isEditingStored ? 0.6 : 1)
            .allowsHitTesting(!card.isTriggerLocked)
            .accessibilitySortPriority(4)
            if let capital = card.capitalForm {
                Text("also \(Text(verbatim: capital).font(.caption.monospaced()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help("snipstop also adds the capital form, for the start of a sentence.")
            }
            Spacer(minLength: 0)
        }
    }

    private func textRow(_ card: CaptureSnippetCardState) -> some View {
        HStack(alignment: .top, spacing: 10) {
            label("Text")
                .padding(.top, CaptureSnippetTextField.verticalInset)
            CaptureSnippetTextField(
                text: card.text,
                focusSequence: card.focus == .text ? state.textFocusSequence : nil,
                onTextChange: state.setText,
                onFocus: { state.fieldDidTakeFocus(.text) }
            )
            .frame(height: Layout.textHeight)
            .modifier(CaptureSnippetFieldWell(isFocused: card.focus == .text))
            .accessibilitySortPriority(2)
        }
    }

    private func footer(_ card: CaptureSnippetCardState) -> some View {
        HStack(spacing: 0) {
            Text(card.footerKeys.map { "\($0.key) \($0.label)" }.joined(separator: " · "))
                .foregroundStyle(.secondary)
                .layoutPriority(1)
            Spacer(minLength: 12)
            if let destination = card.destination.label {
                Text(destination)
                    .foregroundStyle(
                        card.destination.needsAttention ? Color.orange : Color.secondary
                    )
                    .truncationMode(.middle)
            }
        }
        .font(.caption)
        .lineLimit(1)
    }
}

/// The well behind each field, with an outline on the one that has the keyboard.
@available(macOS 26.0, *)
private struct CaptureSnippetFieldWell: ViewModifier {
    let isFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        content
            .background(.quaternary.opacity(0.45), in: shape)
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(
                        isFocused
                            ? Color.accentColor.opacity(contrast == .increased ? 1 : 0.6)
                            : BlockDiffCard.hairlineColor(contrast: contrast),
                        lineWidth: isFocused ? 1 : 0.5
                    )
                    .accessibilityHidden(true)
            }
    }
}

// MARK: - Status line

/// One sentence with its symbol. A field snipstop will stop at is an amber capsule.
@available(macOS 26.0, *)
struct CaptureSnippetStatusLine: View {
    let status: CaptureSnippetCardStatus

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(status.symbol.rawValue)
                .foregroundStyle(symbolColor)
                .frame(width: 12)
                .accessibilityHidden(true)
            sentence
                .textRenderer(CaptureSnippetFieldRenderer())
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .lineLimit(1)
        .help(status.sentence)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.sentence)
        .accessibilitySortPriority(1)
        .onChange(of: status.sentence) { _, sentence in
            guard status.symbol == .attention else { return }
            AccessibilityNotification.Announcement(sentence).post()
        }
    }

    private var symbolColor: Color {
        switch status.symbol {
        case .ready: .green
        case .attention: .orange
        case .prompt, .working: .secondary
        }
    }

    private func name(ofField index: Int, _ placeholder: String) -> String {
        placeholder.isEmpty ? "\(index)" : placeholder
    }

    private var sentence: Text {
        status.segments.reduce(Text(verbatim: "")) { line, segment in
            let next =
                switch segment {
                case .text(let text):
                    Text(verbatim: text)
                case .field(let index, let placeholder):
                    // The spaces give the capsule room beside the text around it.
                    Text(verbatim: "\u{2005}\(name(ofField: index, placeholder))\u{2005}")
                        .customAttribute(CaptureSnippetFieldAttribute())
                }
            return Text("\(line)\(next)")
        }
    }
}

private struct CaptureSnippetFieldAttribute: TextAttribute {}

/// Draws the capsule behind every field of a status line.
@available(macOS 26.0, *)
private struct CaptureSnippetFieldRenderer: TextRenderer {
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                if run[CaptureSnippetFieldAttribute.self] != nil {
                    let bounds = run.typographicBounds.rect.insetBy(dx: 1, dy: 0)
                    let capsule = Path(roundedRect: bounds, cornerRadius: bounds.height / 2)
                    context.fill(capsule, with: .color(.orange.opacity(0.2)))
                    context.stroke(capsule, with: .color(.orange.opacity(0.6)), lineWidth: 0.5)
                }
                context.draw(run)
            }
        }
    }
}
