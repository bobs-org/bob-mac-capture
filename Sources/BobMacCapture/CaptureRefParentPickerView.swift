import AppKit
import CaptureCore
import SwiftUI

extension CapturePanelLayout {
    static let refParentBarHeight: CGFloat = 46
    static let refParentContextHeight: CGFloat = 34
    static let refParentRowHeight: CGFloat = 52
    static let refParentListPadding: CGFloat = 6
    static let refParentMaxVisibleRows = 6
    static let refParentMinVisibleRows = 2
}

struct CaptureRefParentPickerHeightPolicy: Equatable {
    var rowCount: Int
    var displayScale: CGFloat = 1
    /// Everything around the list.
    private var chromeHeight =
        CapturePanelLayout.refParentBarHeight + CapturePanelLayout.refParentContextHeight + 1
    private var rowHeight = CapturePanelLayout.refParentRowHeight
    private var maxVisibleRows = CapturePanelLayout.refParentMaxVisibleRows

    init(rowCount: Int, displayScale: CGFloat = 1) {
        self.rowCount = rowCount
        self.displayScale = displayScale
    }

    init(picker: CaptureRefParentPickerState, displayScale: CGFloat = 1) {
        self.init(rowCount: max(picker.orderedTargets.count, 1), displayScale: displayScale)
        guard let need = picker.agent?.need else { return }
        rowHeight = CapturePanelLayout.agentHomeRowHeight
        maxVisibleRows = CapturePanelLayout.agentHomeMaxVisibleRows
        chromeHeight =
            CapturePanelLayout.refParentBarHeight + CapturePanelLayout.agentFieldHeight
            + (need.needsName ? CapturePanelLayout.agentFieldHeight : 0)
            + CapturePanelLayout.agentStatusHeight
        // Only what is missing can be edited, so a known home has no list.
        if !need.needsHome { rowCount = 0 }
    }

    var listContentHeight: CGFloat {
        listHeight(rows: rowCount)
    }

    var maxListHeight: CGFloat {
        listHeight(rows: maxVisibleRows)
    }

    var minListHeight: CGFloat {
        listHeight(rows: CapturePanelLayout.refParentMinVisibleRows)
    }

    private func listHeight(rows: Int) -> CGFloat {
        guard rows > 0 else { return 0 }
        return roundedToPixel(
            CapturePanelLayout.refParentListPadding * 2 + CGFloat(rows) * rowHeight)
    }

    var listViewportHeight: CGFloat {
        min(listContentHeight, maxListHeight)
    }

    var idealHeight: CGFloat {
        roundedToPixel(chromeHeight + listViewportHeight)
    }

    var minimumVisibleHeight: CGFloat {
        roundedToPixel(chromeHeight + min(listContentHeight, minListHeight))
    }

    private func roundedToPixel(_ value: CGFloat) -> CGFloat {
        let scale = max(displayScale, 1)
        return (value * scale).rounded(.up) / scale
    }
}

@available(macOS 26.0, *)
struct CaptureRefParentPickerCard: View {
    @ObservedObject var model: CapturePanelModel
    let picker: CaptureRefParentPickerState
    var previewMode = false
    @Environment(\.displayScale) private var displayScale

    private var policy: CaptureRefParentPickerHeightPolicy {
        CaptureRefParentPickerHeightPolicy(picker: picker, displayScale: displayScale)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let agent = picker.agent {
                CaptureAgentHomeFields(
                    model: model, picker: picker, agent: agent, previewMode: previewMode
                ) {
                    routeList
                }
            } else {
                filterBar
                    .frame(height: CapturePanelLayout.refParentBarHeight)
                contextLine
                    .frame(height: CapturePanelLayout.refParentContextHeight)
                Divider()
                routeList
            }
        }
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: CapturePanelLayout.pickerCornerRadius))
        .capturePanelWellHairline(
            cornerRadius: CapturePanelLayout.pickerCornerRadius, inset: true
        )
        .shadow(radius: 18, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(picker.agent?.headerTitle ?? CaptureRefFileUnder.headerTitle)
        .focusable()
        .focusEffectDisabled()
    }

    @ViewBuilder
    private var routeList: some View {
        if previewMode {
            routeRows
                .frame(height: policy.listViewportHeight, alignment: .top)
                .clipped()
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 2) {
                        destinationRows
                        if picker.filteredTargets.isEmpty {
                            emptyState
                        }
                    }
                    .padding(CapturePanelLayout.refParentListPadding)
                }
                .frame(height: policy.listViewportHeight)
                .onChange(of: picker.highlightedRoute) { _, route in
                    guard let route else { return }
                    proxy.scrollTo(route, anchor: nil)
                }
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                Image(systemName: "tray.and.arrow.down")
                    .accessibilityHidden(true)
                Text(CaptureRefFileUnder.headerTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.background.opacity(0.45), in: Capsule())

            if previewMode {
                Text(picker.filterText.isEmpty ? "Where should this live?" : picker.filterText)
                    .font(.system(size: 15))
                    .foregroundStyle(picker.filterText.isEmpty ? .tertiary : .primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                CapturePickerFilterField(
                    text: picker.filterText,
                    placeholder: "Where should this live? Filter areas and projects",
                    accessibilityLabel: "Filter file-under parents",
                    focusRequest: model.focusRequest,
                    onTextChange: { model.updateRefParentPickerFilter($0) },
                    fieldIdentifier: refParentPickerFilterFieldAccessibilityIdentifier,
                    focusTarget: .refParentFilter,
                    onFocusChange: { focused in
                        if focused {
                            model.focusRefParentPickerFilter()
                        }
                    }
                )
                .frame(maxWidth: .infinity)
            }

            Text(countText)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("File-under parent filter")
    }

    private var contextLine: some View {
        HStack(spacing: 6) {
            if picker.currentIsTemplate {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
                    .accessibilityHidden(true)
            }
            Text(picker.contextLine)
                .font(.caption)
                .foregroundStyle(picker.currentIsTemplate ? Color.red : Color.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }

    private var routeRows: some View {
        VStack(spacing: 2) {
            destinationRows
            if picker.filteredTargets.isEmpty {
                emptyState
            }
        }
        .padding(CapturePanelLayout.refParentListPadding)
    }

    private var destinationRows: some View {
        ForEach(picker.filteredTargets, id: \.route) { target in
            if picker.isAgent {
                CaptureAgentHomeRow(
                    target: target, detail: picker.homeDetails[target.route] ?? target.kind,
                    isHighlighted: picker.highlightedRoute == target.route
                ) {
                    model.selectRefParentRoute(target.route)
                }
                .id(target.route)
            } else {
                destinationRow(target)
                    .id(target.route)
            }
        }
    }

    private func destinationRow(_ target: CaptureTarget) -> some View {
        let highlighted = picker.highlightedRoute == target.route
        return Button {
            model.selectRefParentRoute(target.route)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: target.kind == "project" ? "folder" : "square.stack")
                    .foregroundStyle(highlighted ? Color.accentColor : Color.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CaptureRefFileUnder.displayName(for: target))
                        .font(.callout.weight(highlighted ? .semibold : .regular))
                        .lineLimit(1)
                    Text(target.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let status = target.status, status == "wip" || status == "waiting" {
                    Text(status)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.background.opacity(0.65), in: Capsule())
                }
            }
            .padding(.horizontal, 9)
            .frame(height: CapturePanelLayout.refParentRowHeight - 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if highlighted {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.accentColor.opacity(0.14))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CaptureRefFileUnder.displayName(for: target))
        .accessibilityAddTraits(highlighted ? .isSelected : [])
        .disabled(picker.currentIsTemplate)
    }

    private var emptyState: some View {
        Text(picker.isAgent ? "No matching homes" : "No matching parents")
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(
                maxWidth: .infinity,
                minHeight: picker.isAgent
                    ? CapturePanelLayout.agentHomeRowHeight
                    : CapturePanelLayout.refParentRowHeight * 2)
    }

    private var countText: String {
        if picker.filterText.isEmpty {
            return "\(picker.orderedTargets.count) parents"
        }
        return "\(picker.filteredTargets.count) of \(picker.orderedTargets.count)"
    }
}

struct CaptureRefParentPickerFooter: View {
    @ObservedObject var model: CapturePanelModel

    static let hintItems: [(keys: String, action: String)] = [
        ("↑↓ ⌃N ⌃P", "Move"),
        ("esc q", "Back"),
        ("⇧↩", "All remaining"),
        ("⌃↩", "File & Open"),
    ]

    static func agentHintItems(
        for need: CaptureAgentNeed
    ) -> [(keys: String, action: String)] {
        let moves = need.needsHome ? "Home" : "Next name"
        return [("↑↓", moves)] + (need.needsHome && need.needsName ? [("⇥", "Next name")] : [])
            + [("esc", "Back to draft")]
    }

    static func agentAccessibilityText(for need: CaptureAgentNeed) -> String {
        var parts: [String] = []
        if need.needsHome {
            parts.append("Up, Down, Control-N, or Control-P moves the highlighted home.")
        }
        if need.needsName {
            parts.append("Tab and Shift-Tab step through Bob's names.")
        }
        if need.needsHome, need.needsName {
            parts.append("Typing ^ moves to the name, and @ moves back to the home.")
        }
        parts.append(
            "Return captures. Control-Return captures and opens the capture notes. "
                + "Escape or Control-[ goes back to the draft, which stays as it was.")
        return parts.joined(separator: " ")
    }

    static let accessibilityText =
        "Up, Down, Control-N, or Control-P moves the highlighted parent. Return files the "
        + "current URL under it and captures. Shift-Return files every remaining URL under it "
        + "and captures. Control-Return files and opens the capture notes. Escape, q outside "
        + "the filter, or Control-[ dismisses without choosing."

    var body: some View {
        Group {
            if let agent = model.refParentPicker?.agent {
                agentBar(agent)
            } else {
                fileUnderBar
            }
        }
        .onChange(of: model.statusAnnouncementTick) { _, _ in
            guard !model.statusText.isEmpty else { return }
            AccessibilityNotification.Announcement(model.statusText).post()
        }
    }

    private func agentBar(_ agent: CaptureAgentHomeState) -> some View {
        let hints = Self.agentHintItems(for: agent.need)
        return HStack(alignment: .center, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                hintRow(items: hints)
                hintRow(items: Array(hints.suffix(1)))
            }
            Spacer(minLength: 12)
            agentButton("Capture & Open", keys: "⌃↩", prominent: false) {
                model.confirmRefParentPicker(openAfterCapture: true)
            }
            agentButton("Capture", keys: "↩", prominent: true) {
                model.confirmRefParentPicker()
            }
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.agentAccessibilityText(for: agent.need))
    }

    private func agentButton(
        _ title: String, keys: String, prominent: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Text(keys)
                    .opacity(0.7)
            }
        }
        .buttonStyle(CapturePullInActionButtonStyle(prominent: prominent))
        .disabled(model.isSubmitting || agentIsHeld)
    }

    private var agentIsHeld: Bool {
        if case .held = model.refParentPicker?.agentReadiness { return true }
        return false
    }

    private var fileUnderBar: some View {
        HStack(alignment: .center, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                hintRow(items: Self.hintItems)
                hintRow(items: Array(Self.hintItems.dropLast()))
            }
            Spacer(minLength: 12)
            Button {
                model.confirmRefParentPicker(applyRemaining: true)
            } label: {
                HStack(spacing: 4) {
                    Text("All remaining")
                    Text("⇧↩")
                        .opacity(0.7)
                }
            }
            .buttonStyle(CapturePullInActionButtonStyle(prominent: false))
            .disabled(
                model.isSubmitting
                    || model.refParentPicker?.remainingPickable.isEmpty != false
            )
            Button {
                model.confirmRefParentPicker()
            } label: {
                HStack(spacing: 4) {
                    Text("File")
                    Text("↩")
                        .opacity(0.7)
                }
            }
            .buttonStyle(CapturePullInActionButtonStyle(prominent: true))
            .disabled(
                model.isSubmitting
                    || model.refParentPicker?.highlightedTarget == nil
                    || model.refParentPicker?.currentIsTemplate == true
            )
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.accessibilityText)
    }

    private func hintRow(items: [(keys: String, action: String)]) -> some View {
        HStack(spacing: 12) {
            ForEach(0..<items.count, id: \.self) { index in
                HStack(spacing: 4) {
                    Text(items[index].keys)
                        .font(.caption.monospaced())
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            .background.opacity(0.6),
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                        )
                    Text(items[index].action)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
