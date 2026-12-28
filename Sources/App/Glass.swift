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

/// Leave the native disclosure semantics in the accessibility tree. The
/// visual button extends to the end of the row, including the empty space.
struct PanelDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DisclosureButton(group: configuration)
            if configuration.isExpanded {
                configuration.content.transition(.opacity)
            }
        }
        .smoothChange(configuration.isExpanded)
    }

    private struct DisclosureButton: View {
        let group: Configuration
        @State private var hovered = false

        var body: some View {
            Button { group.isExpanded.toggle() } label: {
                HStack(spacing: 8) {
                    group.label.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.supportingLabel)
                        .rotationEffect(.degrees(group.isExpanded ? 90 : 0))
                        .frame(width: 16)
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
                .background {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(hovered ? 0.07 : 0))
                        .padding(.horizontal, -6)
                }
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .accessibilityRepresentation {
                DisclosureGroup(isExpanded: group.$isExpanded) {
                    EmptyView()
                } label: {
                    group.label.accessibilityElement(children: .combine)
                }
                .disclosureGroupStyle(.automatic)
            }
        }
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
