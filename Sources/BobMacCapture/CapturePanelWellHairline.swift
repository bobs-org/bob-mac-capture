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
    static let lineWidth: CGFloat = 0.5

    @Environment(\.capturePanelIncreaseContrast) private var increaseContrast
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    let cornerRadius: CGFloat
    /// Draws the whole line inside the edge, as `strokeBorder` does, instead of centering it.
    var inset = false

    static func opacity(increaseContrast: Bool, systemContrast: ColorSchemeContrast) -> Double {
        increaseContrast || systemContrast == .increased ? 0.25 : 0.08
    }

    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .inset(by: inset ? Self.lineWidth / 2 : 0)
                .stroke(
                    .primary.opacity(
                        Self.opacity(
                            increaseContrast: increaseContrast,
                            systemContrast: colorSchemeContrast
                        )
                    ),
                    lineWidth: Self.lineWidth
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    func capturePanelWellHairline(cornerRadius: CGFloat, inset: Bool = false) -> some View {
        modifier(CapturePanelWellHairline(cornerRadius: cornerRadius, inset: inset))
    }
}
