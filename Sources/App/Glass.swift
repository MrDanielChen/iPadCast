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

extension RecordingColumn {
    static let rowInset: CGFloat = 10
    static let inputIcon: CGFloat = 24
    static let inputGap: CGFloat = 6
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

    // Keep text and switches on the same columns as adjacent sliders.
    // The hit area, hover capsule and keyboard ring grow into the margins.
    func settingRowLabel(height: CGFloat) -> some View {
        padding(.horizontal, RecordingColumn.rowInset)
            .frame(minHeight: height)
            .contentShape(Rectangle())
    }

    func settingRowButton(extending edges: Edge.Set = .horizontal) -> some View {
        liquidButton(compact: true, bare: true)
            #if INTERFACE_REVIEW
            .environment(\.reviewIsRow, true)
            #endif
            .padding(edges, -RecordingColumn.rowInset)
    }

    func recordingPanel(visible: Bool = false, docked: Bool = false, rail: Bool = false) -> some View {
        frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .background(alignment: .bottom) {
                if visible { RecordingWaterline() }
            }
            .modifier(InspectorSurface(docked: docked, rail: rail))
    }

    /// Let the system own the shape and title bar of sheets and popovers.
    func frostedWindow() -> some View {
        background { LiquidBackdrop(shape: Rectangle()) }
    }

    func markerCount() -> some View {
        font(.callout.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 6).frame(minWidth: 26, minHeight: 22)
            .background { GlassLens(finish: .well) }
            .contentTransition(.numericText())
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

/// macOS 26 can resolve an SF Symbol to white on light glass. Draw its
/// silhouette using the panel's appearance, including increased contrast.
struct GlassSymbol: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    let name: String
    var color: Color? = nil
    var side: CGFloat = 22

    private var ink: Color {
        let strong = contrast == .increased
        return Color(white: scheme == .dark ? (strong ? 1 : 0.94) : (strong ? 0 : 0.13))
    }

    var body: some View {
        (color ?? ink)
            .frame(width: side, height: side)
            .mask { Image(systemName: name).symbolRenderingMode(.monochrome) }
            .accessibilityHidden(true)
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
        .liquidButton(compact: true, bare: true)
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

    private var start: Bool { symbol == "circle.fill" || symbol == "timer" }

    private var ink: Color? {
        if !enabled { return nil }
        if symbol == "circle.fill" || symbol == "stop.fill" { return .red }
        if symbol == "play.fill" { return .accentColor }
        return nil
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                GlassSymbol(name: symbol, color: ink, side: start ? 18 : 22)
                    .font(.system(size: start ? 13 : 16, weight: .semibold))
                if start {
                    Text(title).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.9)
                }
            }
            .frame(minWidth: 42, maxWidth: start ? .infinity : 42, minHeight: 42)
            .contentShape(Capsule())
        }
        .liquidButton(compact: true)
        .accessibilityLabel(title)
        .help(shortcut.isEmpty ? title : title + "  " + shortcut)
    }
}

struct PanelSwitchStyle: ToggleStyle {
    var rowHeight: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 4) {
                configuration.label
                Spacer(minLength: 4)
                GlassLens(finish: configuration.isOn ? .accent : .well)
                    .frame(width: 34, height: 20)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white)
                            .overlay(Circle().strokeBorder(.black.opacity(0.14), lineWidth: 0.75))
                            .frame(width: 16, height: 16)
                            .padding(2)
                    }
                    .smoothChange(configuration.isOn)
            }
            .settingRowLabel(height: rowHeight)
        }
        .settingRowButton()
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}
