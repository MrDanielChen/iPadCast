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

    func recordingPanel(visible: Bool = true) -> some View {
        frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .background(alignment: .bottom) {
                if visible { RecordingWaterline() }
            }
            .modifier(InspectorSurface())
    }

    /// Let the system own the shape and title bar of sheets and popovers.
    func frostedWindow() -> some View {
        background { FrostedLight(windowMaterial: true) }
    }

    func markerCount() -> some View {
        font(.callout.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 6).frame(minWidth: 26, minHeight: 22)
            .background(Color.primary.opacity(0.08), in: Capsule())
            .contentTransition(.numericText())
    }
}

/// A soft reflection gives the glass some colour even beside a mirror, where
/// the window behind it is flat. Keep this layer out of the video path.
struct FrostedLight: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var panel = false
    var windowMaterial = false

    var body: some View {
        let dark = scheme == .dark
        let ice = Color(red: 0.47, green: 0.80, blue: 0.99)
        let blue = Color(red: 0.21, green: 0.48, blue: 0.84)
        if contrast == .increased {
            Color(nsColor: .windowBackgroundColor)
        } else {
            ZStack {
                // Reduce Transparency needs a completely opaque backing.
                // Retain the same colour cues without sampling the window.
                if reduceTransparency {
                    Color(nsColor: panel ? .controlBackgroundColor : .windowBackgroundColor)
                } else if windowMaterial {
                    Rectangle().fill(.thinMaterial)
                }
                reflection(dark: dark, ice: ice, blue: blue)
                    .opacity(panel ? 1 : 0.55)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func reflection(dark: Bool, ice: Color, blue: Color) -> some View {
        ZStack {
            LinearGradient(colors: [.white.opacity(dark ? 0.09 : 0.50),
                                    ice.opacity(dark ? 0.05 : 0.08),
                                    blue.opacity(dark ? 0.12 : 0.17)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            EllipticalGradient(colors: [ice.opacity(dark ? 0.24 : 0.43), .clear],
                               center: UnitPoint(x: 1.03, y: 0.43), endRadiusFraction: 0.54)
            EllipticalGradient(colors: [blue.opacity(dark ? 0.22 : 0.16), .clear],
                               center: UnitPoint(x: 0.02, y: 0.94), endRadiusFraction: 0.55)
        }
    }
}

/// Draw the material behind the controls so native picker labels and symbols
/// don't inherit glass vibrancy on top of the white selection highlight.
private struct InspectorSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            let shape = ConcentricRectangle(corners: .concentric(minimum: .fixed(20)), isUniform: true)
            surface(content, in: shape) { Color.clear.glassEffect(.regular, in: shape) }
        } else {
            legacyPanel(content)
        }
        #else
        legacyPanel(content)
        #endif
    }

    private func legacyPanel(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return surface(content, in: shape) { shape.fill(.thinMaterial) }
    }

    private func surface<S: Shape, Backdrop: View>(_ content: Content, in shape: S,
                                                   @ViewBuilder backdrop: () -> Backdrop) -> some View {
        let highContrast = contrast == .increased
        let dark = scheme == .dark
        let rim = LinearGradient(colors: [.white.opacity(dark ? 0.42 : 0.96),
                                          .white.opacity(dark ? 0.09 : 0.35),
                                          .white.opacity(dark ? 0.25 : 0.67)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing)
        return content
            .clipShape(shape)
            .background {
                if highContrast {
                    shape.fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    if !reduceTransparency { backdrop() }
                    FrostedLight(panel: true).clipShape(shape)
                        .shadow(color: .black.opacity(dark ? 0.46 : 0.23), radius: 7, y: 4)
                }
            }
            .overlay {
                if highContrast {
                    shape.stroke(Color(nsColor: .separatorColor)).allowsHitTesting(false)
                } else {
                    shape.stroke(rim, lineWidth: 1).allowsHitTesting(false)
                }
            }
    }
}

/// Animate user-driven layout changes only. Meter and timer ticks must not
/// restart transitions or introduce interpolation into live readings.
private struct SmoothChange<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .smooth(duration: 0.22), value: value)
    }
}

extension View {
    func smoothChange<Value: Equatable>(_ value: Value) -> some View {
        modifier(SmoothChange(value: value))
    }
}

/// Preserve a real Button, focus ring, tooltip and spoken name even where
/// the symbol alone is sufficient visually.
struct SymbolButton: View {
    let title: String
    let symbol: String
    let hint: String?
    let action: () -> Void

    init(_ title: String, _ symbol: String, hint: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.hint = hint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(minWidth: 26, minHeight: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .accessibilityHint(hint ?? "")
        .help(hint.map { title + "\n" + $0 } ?? title)
    }
}

struct TransportButton: View {
    @Environment(\.isEnabled) private var enabled
    let title: String
    let symbol: String
    var shortcut: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: symbol == "circle.fill" ? 13 : 11, weight: .semibold))
                    .foregroundStyle(symbol == "circle.fill" && enabled ? Color.red : Color.primary)
                Text(title).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.9)
            }
            .frame(maxWidth: .infinity, minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(title)
        .help(shortcut.isEmpty ? title : title + "  " + shortcut)
    }
}

struct PanelSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) {
            HStack {
                configuration.label
                Spacer(minLength: 4)
            }
            .frame(minHeight: 26)
            .contentShape(Rectangle())
        }
        .toggleStyle(.switch).controlSize(.small)
    }
}
