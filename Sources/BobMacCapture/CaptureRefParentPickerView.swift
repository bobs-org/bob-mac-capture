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

    init(rowCount: Int, displayScale: CGFloat = 1) {
        self.rowCount = rowCount
        self.displayScale = displayScale
    }

    init(picker: CaptureRefParentPickerState, displayScale: CGFloat = 1) {
        self.init(rowCount: max(picker.orderedTargets.count, 1), displayScale: displayScale)
    }

    var listContentHeight: CGFloat {
        roundedToPixel(
            CapturePanelLayout.refParentListPadding * 2
                + CGFloat(max(rowCount, 1)) * CapturePanelLayout.refParentRowHeight
        )
    }

    var maxListHeight: CGFloat {
        roundedToPixel(
            CapturePanelLayout.refParentListPadding * 2
                + CGFloat(CapturePanelLayout.refParentMaxVisibleRows)
                    * CapturePanelLayout.refParentRowHeight
        )
    }

    var minListHeight: CGFloat {
        roundedToPixel(
            CapturePanelLayout.refParentListPadding * 2
                + CGFloat(CapturePanelLayout.refParentMinVisibleRows)
                    * CapturePanelLayout.refParentRowHeight
        )
    }

    var listViewportHeight: CGFloat {
        min(listContentHeight, maxListHeight)
    }

    var idealHeight: CGFloat {
        roundedToPixel(
            CapturePanelLayout.refParentBarHeight
                + CapturePanelLayout.refParentContextHeight
                + 1
                + listViewportHeight
        )
    }

    var minimumVisibleHeight: CGFloat {
        roundedToPixel(
            CapturePanelLayout.refParentBarHeight
                + CapturePanelLayout.refParentContextHeight
                + 1
                + min(listContentHeight, minListHeight)
        )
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
            filterBar
                .frame(height: CapturePanelLayout.refParentBarHeight)
            contextLine
                .frame(height: CapturePanelLayout.refParentContextHeight)
            Divider()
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
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: CapturePanelLayout.pickerCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: CapturePanelLayout.pickerCornerRadius)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .shadow(radius: 18, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CaptureRefFileUnder.headerTitle)
        .focusable()
        .focusEffectDisabled()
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
            destinationRow(target)
                .id(target.route)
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
        Text("No matching parents")
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: CapturePanelLayout.refParentRowHeight * 2)
            .accessibilityLabel("No matching parents")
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

    static let accessibilityText =
        "Up, Down, Control-N, or Control-P moves the highlighted parent. Return files the "
        + "current URL under it and captures. Shift-Return files every remaining URL under it "
        + "and captures. Control-Return files and opens the capture notes. Escape, q outside "
        + "the filter, or Control-[ dismisses without choosing."

    var body: some View {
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
        .onChange(of: model.statusAnnouncementTick) { _, _ in
            guard !model.statusText.isEmpty else { return }
            AccessibilityNotification.Announcement(model.statusText).post()
        }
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
