import CaptureCore
import SwiftUI

let tookRawFieldAccessibilityIdentifier = "org.bobs.bob-mac-capture.took-raw"

extension CapturePanelLayout {
    static let tookCardHeaderHeight: CGFloat = 40
    static let tookCardQuestionHeight: CGFloat = 20
    static let tookCardKeycapRowHeight: CGFloat = 32
    static let tookCardSlotRowHeight: CGFloat = 22
    static let tookCardMessageHeight: CGFloat = 36
    static let tookCardFooterHeight: CGFloat = 44
}

/// Standalone Took card. Callers own submit continuation; this view emits
/// intents through `onIntent` and keeps selection in the bound state.
@available(macOS 26.0, *)
struct CaptureTookCard: View {
    @Binding var selection: CaptureTookSelectionState
    var previewMode: Bool = false
    var focusRequest: CapturePanelFocusRequest = .init(sequence: 0, target: .editor)
    var validationMessage: String? = nil
    let onIntent: (CaptureTookIntent) -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
                .frame(height: CapturePanelLayout.tookCardHeaderHeight)
            CaptureTookRibbonView(input: selection.ribbonInput)
            Text(selection.question)
                .font(.callout.weight(.semibold))
                .frame(height: CapturePanelLayout.tookCardQuestionHeight, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            keycaps
                .frame(height: CapturePanelLayout.tookCardKeycapRowHeight)
                .disabled(previewMode || selection.isEditingRaw)
            slotRow
                .frame(height: CapturePanelLayout.tookCardSlotRowHeight)
                .disabled(previewMode || selection.isEditingRaw)
            messageRow
                .frame(height: CapturePanelLayout.tookCardMessageHeight)
            footer
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .stroke(BlockDiffCard.hairlineColor(contrast: contrast), lineWidth: 0.5)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(selection.cardAccessibilityLabel)
        .accessibilityHint(hintText)
        .onChange(of: selection.selectionAnnouncement) { _, announcement in
            guard !previewMode else { return }
            AccessibilityNotification.Announcement(announcement).post()
        }
        .focusable()
        .focusEffectDisabled()
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(selection.taskTitle)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 6) {
                    Text(selection.typeName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            PomodoroHomeColor.color(
                                for: selection.offer.hue?.hue, scheme: colorScheme))
                    clockBadge
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 6)
            if let option = selection.currentOption {
                Text("\(option.minutes)m")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .accessibilityLabel("\(option.minutes) minutes")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var clockBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .strokeBorder(Color.secondary, lineWidth: selection.isOffClock ? 1.4 : 0)
                .background {
                    if !selection.isOffClock {
                        Circle().fill(Color.secondary)
                    }
                }
                .frame(width: 7, height: 7)
            Text(selection.clockDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(selection.clockDescription)
    }

    private var keycaps: some View {
        let options = selection.currentSlot?.options ?? []
        let duration = Binding(
            get: { selection.optionN },
            set: { selection.highlight(slotIndex: selection.slotIndex, optionN: $0) }
        )
        return HStack(spacing: 5) {
            HStack(spacing: 5) {
                ForEach(options, id: \.n) { option in
                    digitKeycap(option)
                }
            }
            .accessibilityRepresentation {
                Picker("Duration", selection: duration) {
                    ForEach(options, id: \.n) { option in
                        Text("\(option.n), \(option.minutes) minutes")
                            .tag(option.n)
                            .disabled(!CaptureTookSelectionState.canSubmit(option))
                            .accessibilityHint(option.message ?? "")
                    }
                }
                .pickerStyle(.radioGroup)
            }
            skipKeycap
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func digitKeycap(_ option: CapturePastRecordOption) -> some View {
        let selected = selection.optionN == option.n
        let refused = !CaptureTookSelectionState.canSubmit(option)
        return Button {
            emit(selection.apply(.digit(option.n)))
        } label: {
            VStack(spacing: 1) {
                Text("\(option.n)")
                    .font(.callout.weight(.semibold).monospacedDigit())
                Text("\(option.minutes)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(width: 28, height: 30)
            .background(
                selected
                    ? Color.accentColor.opacity(0.18)
                    : Color.primary.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(
                        selected ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.18),
                        lineWidth: selected ? 1.4 : 0.7
                    )
            )
            .opacity(refused ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .disabled(refused)
    }

    private var skipKeycap: some View {
        Button {
            emit(selection.apply(.skip))
        } label: {
            Text("0")
                .font(.callout.weight(.semibold).monospacedDigit())
                .frame(width: 28, height: 30)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("0, skip session")
    }

    private var slotRow: some View {
        let slotIndex = Binding(
            get: { selection.slotIndex },
            set: { selection.highlight(slotIndex: $0, optionN: selection.optionN) }
        )
        return HStack(spacing: 8) {
            ForEach(Array(selection.slots.enumerated()), id: \.offset) { index, slot in
                let selected = index == selection.slotIndex
                Button {
                    slotIndex.wrappedValue = index
                } label: {
                    Text(slot.label)
                        .font(.caption.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            selected ? Color.accentColor.opacity(0.12) : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .help(slot.label)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityRepresentation {
            Picker("Slot", selection: slotIndex) {
                ForEach(Array(selection.slots.enumerated()), id: \.offset) { index, slot in
                    Text(slot.label).tag(index)
                }
            }
            .pickerStyle(.radioGroup)
        }
    }

    private var messageRow: some View {
        HStack(spacing: 8) {
            if selection.isEditingRaw {
                rawEditor
                    .frame(minWidth: 120)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    if let teaching = selection.teachingText {
                        Text(teaching)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let window = selection.currentOption?.window {
                        Text(CaptureTookHHMM.spokenWindow(window))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize()
            }
            if let warning = selection.isEditingRaw ? validationMessage : selection.warningText {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .help(warning)
                    .accessibilityLabel("Warning, \(warning)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rawEditor: some View {
        CapturePickerFilterField(
            text: selection.rawText,
            placeholder: "answer",
            accessibilityLabel: "Took answer",
            focusRequest: focusRequest,
            onTextChange: { selection.updateRawText($0) },
            fieldIdentifier: tookRawFieldAccessibilityIdentifier,
            focusTarget: .tookRawAnswer,
            fontSize: 15
        )
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            .quaternary.opacity(0.45),
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(
                selection.isEditingRaw
                    ? "Edit answer  ·  esc to return" : "1–9  ~ slots  h l  0 skip  = edit"
            )
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Button("Back  esc") {
                emit(selection.apply(.back))
            }
            .buttonStyle(CapturePullInActionButtonStyle(prominent: false))
            .disabled(previewMode)
            if let pending = selection.pendingConfirmation, pending.requiresDigit {
                Text("Press \(pending.n) again")
                    .font(.callout.weight(.semibold))
            } else {
                Button(action: { emit(selection.apply(.acceptHighlighted)) }) {
                    HStack(spacing: 4) {
                        Text(primaryLabel)
                        Text("↩").opacity(0.7)
                    }
                }
                .buttonStyle(CapturePullInActionButtonStyle(prominent: true))
                .disabled(previewMode || !selection.canAcceptHighlighted)
            }
        }
        .frame(height: CapturePanelLayout.tookCardFooterHeight)
        .accessibilityElement(children: .contain)
    }

    private var primaryLabel: String {
        if selection.isEditingRaw {
            return "Validate"
        }
        if selection.pendingConfirmation != nil {
            return "Confirm"
        }
        if let option = selection.currentOption {
            return "Record \(option.minutes)m"
        }
        return "Record"
    }

    private var hintText: String {
        if selection.isEditingRaw {
            return "Return validates the answer. Escape leaves the editor."
        }
        if let pending = selection.pendingConfirmation, pending.requiresDigit {
            return "Press \(pending.n) again to confirm."
        }
        if !selection.canRecordCurrent {
            return "Choose another duration or slot, press 0 to skip, or Escape to go back."
        }
        return "Return accepts the highlighted duration."
    }

    private func emit(_ intent: CaptureTookIntent?) {
        guard let intent else { return }
        onIntent(intent)
    }
}
