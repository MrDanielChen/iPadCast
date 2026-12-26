import SwiftUI

/// On the light macOS window background, the default secondary label
/// rendered below 4.5:1 for small text. Keep the system foreground hue.
struct SupportingLabelStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        Color.primary.opacity(environment.colorSchemeContrast == .increased ? 1 : 0.72)
    }
}

extension ShapeStyle where Self == SupportingLabelStyle {
    static var supportingLabel: Self { .init() }
}

extension View {
    func sectionHeading() -> some View {
        font(.body.weight(.semibold)).accessibilityAddTraits(.isHeader)
    }

    func supportingText() -> some View {
        font(.callout)
            .foregroundStyle(.supportingLabel)
            .lineSpacing(1)
            .fixedSize(horizontal: false, vertical: true)
    }

    func recordingPanel() -> some View { modifier(InspectorSurface()) }
}

/// The inspector is the only custom material. Never blur, mask, or tint the picture.
private struct InspectorSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            let shape = ConcentricRectangle(corners: .concentric(minimum: .fixed(16)), isUniform: true)
            if reduceTransparency || contrast == .increased {
                opaque(content, in: shape)
            } else {
                content.clipShape(shape).glassEffect(.regular, in: shape)
            }
        } else {
            legacyPanel(content)
        }
        #else
        legacyPanel(content)
        #endif
    }

    @ViewBuilder private func legacyPanel(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if reduceTransparency || contrast == .increased {
            opaque(content, in: shape)
        } else {
            content.clipShape(shape).background(.regularMaterial, in: shape)
        }
    }

    private func opaque<S: Shape>(_ content: Content, in shape: S) -> some View {
        content
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(shape)
            .overlay(shape.stroke(Color(nsColor: .separatorColor)))
    }
}
