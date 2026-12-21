import SwiftUI

private struct CapturePanelIncreaseContrastKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var capturePanelIncreaseContrast: Bool {
        get { self[CapturePanelIncreaseContrastKey.self] }
        set { self[CapturePanelIncreaseContrastKey.self] = newValue }
    }
}

struct CapturePanelWellHairline: ViewModifier {
    @Environment(\.capturePanelIncreaseContrast) private var increaseContrast
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(
                    .primary.opacity(
                        increaseContrast || colorSchemeContrast == .increased ? 0.25 : 0.08
                    ),
                    lineWidth: 0.5
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    func capturePanelWellHairline(cornerRadius: CGFloat) -> some View {
        modifier(CapturePanelWellHairline(cornerRadius: cornerRadius))
    }
}
