import CaptureCore
import SwiftUI

let gapNoteTextFieldAccessibilityIdentifier = "org.bobs.bob-mac-capture.gap-note-text"

@available(macOS 26.0, *)
struct CaptureGapNoteCard: View {
    let model: CapturePanelModel
    @ObservedObject var gapNote: CaptureGapNotePresentationState
    @Environment(\.colorSchemeContrast) private var contrast

    init(model: CapturePanelModel) {
        self.model = model
        self.gapNote = model.gapNote
    }

    private var session: GapNoteSession? { gapNote.session }

    var body: some View {
        if let session {
            VStack(alignment: .leading, spacing: 9) {
                Text(session.offer.display.kicker)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)

                neighbourRibbon(session.offer)

                if session.phase == .saved, let receipt = session.receipt {
                    Text("◦ Noted \(receipt.start)–\(receipt.end) · \(receipt.text)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(
                            "Gap Note saved: \(receipt.start) to \(receipt.end), \(receipt.text)"
                        )
                } else {
                    CapturePickerFilterField(
                        text: session.draft,
                        placeholder: session.offer.display.prompt,
                        accessibilityLabel: session.offer.display.prompt,
                        focusRequest: CapturePanelFocusRequest(sequence: 1, target: .editor),
                        onTextChange: model.updateGapNoteDraft,
                        fieldIdentifier: gapNoteTextFieldAccessibilityIdentifier,
                        focusTarget: .editor,
                        fontSize: 15
                    )
                    .frame(height: 22)
                    .allowsHitTesting(session.isEditing)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(
                        .quaternary.opacity(0.45),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )

                    if session.recall.shouldShowBand {
                        CapturePullInRecallBand(
                            recall: session.recall,
                            kind: "gap",
                            bumpSeed: 0,
                            onSelect: model.selectGapNoteRecallRow
                        )
                    }

                    if let error = session.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                            .accessibilityLabel("Gap Note was not saved: \(error)")
                    }

                    HStack(spacing: 8) {
                        Button("Note it ↵", action: model.commitGapNoteOrSkip)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .disabled(!session.isEditing)
                        Text("· Esc skip")
                            .foregroundStyle(.tertiary)
                        Spacer(minLength: 8)
                        Button {
                            model.fillInsteadOfGapNote()
                        } label: {
                            Text("Record instead · x=~\(session.offer.pin)")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .disabled(!session.isEditing)
                        .help("Use x=~\(session.offer.pin) to record the gap instead (⌘F)")
                    }
                    .font(.caption)
                }
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .stroke(BlockDiffCard.hairlineColor(contrast: contrast), lineWidth: 0.5)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Gap Note")
        }
    }

    private func neighbourRibbon(_ offer: CaptureGapNoteOffer) -> some View {
        HStack(spacing: 7) {
            if let before = offer.before {
                beadLabel(before)
            }
            Rectangle()
                .fill(BlockDiffCard.hairlineColor(contrast: contrast))
                .frame(height: 1)
                .accessibilityHidden(true)
            Text("◦")
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityLabel("Gap from \(offer.start) to \(offer.end)")
            Rectangle()
                .fill(BlockDiffCard.hairlineColor(contrast: contrast))
                .frame(height: 1)
                .accessibilityHidden(true)
            if let after = offer.after {
                beadLabel(after)
            }
        }
        .font(.caption.monospacedDigit())
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityRibbonLabel(offer))
    }

    private func beadLabel(_ bead: CaptureGapNoteBead) -> some View {
        let title = bead.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = title.flatMap { $0.isEmpty ? nil : $0 } ?? "Pomodoro"
        let now = bead.running ? " · now" : ""
        return Text("\(name) \(bead.start)–\(bead.end)\(now)")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: true, vertical: false)
            .help("\(name), \(bead.start)–\(bead.end), \(bead.clock)")
    }

    private func accessibilityRibbonLabel(_ offer: CaptureGapNoteOffer) -> String {
        let before = offer.before.map { bead in
            "before \(bead.name ?? "Pomodoro"), \(bead.start) to \(bead.end), \(bead.clock)"
        }
        let after = offer.after.map { bead in
            "after \(bead.name ?? "Pomodoro"), \(bead.start) to \(bead.end), \(bead.clock)"
        }
        return
            ([before, "gap \(offer.start) to \(offer.end)", after]
            .compactMap { $0 })
            .joined(separator: "; ")
    }
}
