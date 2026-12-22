import SwiftUI

/// The three wells whose fill steps up a level while the frost is showing.
enum CapturePanelWell: String, CaseIterable {
    case editor
    case agenda
    case preview

    func material(frosted: Bool) -> CapturePanelWellMaterial {
        switch self {
        case .editor: frosted ? .thick : .regular
        case .agenda, .preview: frosted ? .regular : .thin
        }
    }
}

/// `Material` is not `Equatable`, so the choice is a value that tests can compare.
enum CapturePanelWellMaterial: Equatable {
    case thin
    case regular
    case thick

    var fill: Material {
        switch self {
        case .thin: .thinMaterial
        case .regular: .regularMaterial
        case .thick: .thickMaterial
        }
    }
}

private struct CapturePanelFrostedKey: EnvironmentKey {
    static let defaultValue = false
}

private struct CapturePanelWellMaterialProbeKey: EnvironmentKey {
    static let defaultValue: ((CapturePanelWell, CapturePanelWellMaterial) -> Void)? = nil
}

extension EnvironmentValues {
    /// True only while `CapturePanelView` draws its behind-window backdrop. Fixtures and
    /// isolated wells keep the opaque default.
    var capturePanelFrosted: Bool {
        get { self[CapturePanelFrostedKey.self] }
        set { self[CapturePanelFrostedKey.self] = newValue }
    }

    /// Test seam: reports the material each hosted well fills with. Unset in the app.
    var capturePanelWellMaterialProbe: ((CapturePanelWell, CapturePanelWellMaterial) -> Void)? {
        get { self[CapturePanelWellMaterialProbeKey.self] }
        set { self[CapturePanelWellMaterialProbeKey.self] = newValue }
    }
}

/// Fills a well with one native material. The frosted state only changes the fill's value, so a
/// live switch keeps the well's view identity along with its caret and selection.
struct CapturePanelWellBackground: ViewModifier {
    @Environment(\.capturePanelFrosted) private var frosted
    @Environment(\.capturePanelWellMaterialProbe) private var probe
    let well: CapturePanelWell

    func body(content: Content) -> some View {
        let material = well.material(frosted: frosted)
        let _ = probe?(well, material)
        content.background(material.fill)
    }
}

extension View {
    func capturePanelWellBackground(_ well: CapturePanelWell) -> some View {
        modifier(CapturePanelWellBackground(well: well))
    }
}
