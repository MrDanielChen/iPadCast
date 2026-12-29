import SwiftUI
import AppKit

/// Clear the window backing only while the desktop pane is visible. SwiftUI
/// draws an opaque sibling behind the mirror. Restore AppKit's original
/// backing on hide, fullscreen, accessibility changes and window moves.
struct SidebarWindowGround: NSViewRepresentable {
    let enabled: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    final class Anchor: NSView {
        private var previous: (opaque: Bool, color: NSColor)?
        var transparent = false { didSet { updateBacking() } }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow !== window { restore() }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updateBacking()
        }

        private func updateBacking() {
            guard let window else { return }
            guard transparent else { restore(); return }
            if previous == nil { previous = (window.isOpaque, window.backgroundColor) }
            if window.isOpaque { window.isOpaque = false }
            if window.backgroundColor != .clear { window.backgroundColor = .clear }
        }

        func restore() {
            guard let previous, let window else { return }
            window.backgroundColor = previous.color
            window.isOpaque = previous.opaque
            self.previous = nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Anchor { Anchor(frame: .zero) }
    func updateNSView(_ view: Anchor, context: Context) {
        let on = enabled && !opaque && contrast != .increased
        if view.transparent != on { view.transparent = on }
    }
    static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.restore() }
}

/// Only the inspector samples the desktop. AppKit owns the backdrop blur,
/// including transitions between active, inactive and high-contrast windows.
private struct DesktopMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .sidebar
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Keeping each material behind its content
/// prevents the system's glass vibrancy from recolouring labels and meters.
struct LiquidBackdrop<S: Shape>: View {
    let shape: S
    var panel = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            if contrast == .increased {
                shape.fill(Color(nsColor: .controlBackgroundColor))
            } else {
                if opaque {
                    shape.fill(Color(nsColor: .windowBackgroundColor))
                    shape.fill(Color.white.opacity(scheme == .light ? 0.62 : 0))
                } else if panel {
                    DesktopMaterial()
                } else {
                    material
                }
                if panel {
                    // A luminance step only. Leave the hue of the mirror untouched.
                    shape.fill(Color.primary.opacity(scheme == .light ? 0.026 : 0.042))
                }
            }
        }
        .clipShape(shape)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var material: some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.thinMaterial)
        }
        #else
        shape.fill(.thinMaterial)
        #endif
    }
}

/// Specular reflection follows the pointer only along the edge. There is
/// no animation clock or hit-testing overlay on the recording controls.
struct InspectorSurface: ViewModifier {
    var docked: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    @State private var light: CGPoint?

    @ViewBuilder func body(content: Content) -> some View {
        if docked {
            // The video and toolbar own their edges. A clipped four-point
            // stroke here used to look like an extra two-point step at the join.
            content.clipped()
                .background { LiquidBackdrop(shape: Rectangle(), panel: true) }
                .overlay(alignment: .leading) {
                    Color.primary.opacity(contrast == .increased ? 0.7 : 0.19)
                        .frame(width: 1 / max(1, scale))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                .overlay {
                    if contrast != .increased {
                        let rim = DockedRim()
                        ZStack {
                            rim.stroke(.white.opacity(scheme == .dark ? 0.32 : 0.62), lineWidth: 1.5)
                            if let light, !reduceMotion {
                                rim.stroke(.white.opacity(0.92), lineWidth: 4)
                                    .mask { Circle().frame(width: 94, height: 94).blur(radius: 13).position(light) }
                            }
                        }
                        .clipped().allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .onContinuousHover(perform: followLight)
        } else {
            floating(content)
        }
    }

    @ViewBuilder private func floating(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            surface(content, in: ConcentricRectangle(corners: .concentric(minimum: .fixed(20)), isUniform: true))
        } else {
            surface(content, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        #else
        surface(content, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        #endif
    }

    private func surface<S: Shape>(_ content: Content, in shape: S) -> some View {
        let strong = contrast == .increased
        let dark = scheme == .dark
        return content.clipShape(shape)
            .background {
                LiquidBackdrop(shape: shape, panel: true)
                    .shadow(color: .black.opacity(strong ? 0 : (dark ? 0.12 : 0.07)), radius: 3, y: 1)
            }
            .overlay {
                ZStack {
                    shape.stroke(Color.primary.opacity(strong ? 0.70 : (dark ? 0.21 : 0.19)), lineWidth: 1)
                    if !strong {
                        // Catch the light on opposite corners of the inner lip.
                        // The mask varies opacity only along the one-point rim.
                        shape.stroke(.white.opacity(dark ? 0.45 : 0.97), lineWidth: 2.5)
                            .clipShape(shape)
                            .mask {
                                LinearGradient(colors: [.white, .white.opacity(0.16), .white.opacity(0.68)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                            }
                        shape.stroke(.white.opacity(dark ? 0.055 : 0.20), lineWidth: 4)
                            .clipShape(shape)
                        if let light, !reduceMotion {
                            shape.stroke(.white.opacity(0.90), lineWidth: 4)
                                .clipShape(shape)
                                .mask { Circle().frame(width: 94, height: 94).blur(radius: 13).position(light) }
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onContinuousHover(perform: followLight)
    }

    private func followLight(_ phase: HoverPhase) {
        switch phase {
        case .active(let point) where !reduceMotion && contrast != .increased:
            let next = CGPoint(x: (point.x / 4).rounded() * 4, y: (point.y / 4).rounded() * 4)
            if next != light { light = next }
        default:
            if light != nil { light = nil }
        }
    }
}

private struct DockedRim: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
    }
}

/// A capsule is a semicircle at each end, even in the 7 pt meter.
/// An oversized continuous rectangle produces flat spots in its inset
/// stroke on macOS. Use a fixed radius only for the larger panels.
private struct LensShape: InsettableShape {
    var radius: CGFloat?
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> Self {
        Self(radius: radius, insetAmount: insetAmount + amount)
    }

    func path(in rect: CGRect) -> Path {
        guard rect.width > 2 * insetAmount, rect.height > 2 * insetAmount else { return Path() }
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard let radius else { return Capsule(style: .circular).path(in: bounds) }
        return RoundedRectangle(cornerRadius: max(0, radius - insetAmount), style: .continuous).path(in: bounds)
    }
}

/// Clear lenses on a shared sheet of glass. A fine outer line and inset
/// reflection describe thickness without casting a shadow on the sheet.
struct GlassLens: View {
    enum Finish { case well, clear, selected, accent }
    var finish: Finish = .clear
    var radius: CGFloat? = nil
    var lit = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        let strong = contrast == .increased
        let shape = LensShape(radius: radius)
        shape.fill(fill(dark: dark))
            .background {
                #if compiler(>=6.2)
                if #available(macOS 26, *), !opaque, !strong, finish == .clear || finish == .selected {
                    // The native clear variant bends the edge, leaving the
                    // broader sheet to diffuse the scene. Clip its outer glow.
                    Color.clear.glassEffect(.clear.interactive(!reduceMotion), in: shape).clipShape(shape)
                }
                #endif
            }
            .overlay {
                if lit { shape.fill(Color.accentColor.opacity(dark ? 0.20 : 0.09)) }
                shape.strokeBorder(Color.primary.opacity(strong ? 0.65 : (dark ? 0.14 : 0.13)),
                                   lineWidth: strong ? 1 : 0.65)
                if !strong && finish != .well {
                    shape.inset(by: 1).stroke(.white.opacity(dark ? 0.26 : 0.92), lineWidth: 0.8)
                        .mask {
                            // Only the sub-pixel rim fades. The fill stays neutral.
                            LinearGradient(colors: [.white, .clear, .white.opacity(0.26)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func fill(dark: Bool) -> Color {
        switch finish {
        case .well: return Color.black.opacity(dark ? 0.16 : 0.048)
        case .clear: return Color.white.opacity(dark ? 0.10 : 0.55)
        case .selected: return Color.white.opacity(dark ? 0.22 : 0.93)
        case .accent: return .accentColor
        }
    }
}

struct LiquidButtonStyle: ButtonStyle {
    var compact = false
    var bare = false
    var prominent = false
    var drawsFocus = true
    var radius: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, style: self)
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let style: LiquidButtonStyle
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @Environment(\.controlSize) private var size
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var hovered = false

        var body: some View {
            let down = configuration.isPressed
            let active = enabled && (hovered || down)
            let shape = LensShape(radius: style.radius)
            configuration.label
                .foregroundStyle(style.prominent ? Color.white : configuration.role == .destructive ? Color.red : Color.primary)
                .padding(.horizontal, style.compact ? 0 : 11)
                .frame(minHeight: style.compact ? 0 : size == .large ? 32 : 26)
                .background {
                    if !style.bare || active {
                        GlassLens(finish: style.prominent ? .accent : .clear, radius: style.radius, lit: active)
                    }
                    if down { shape.fill(.primary.opacity(0.085)) }
                }
                .contentShape(shape)
                .overlay {
                    if focused && style.drawsFocus {
                        shape.strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor),
                                           lineWidth: contrast == .increased ? 3 : 2)
                            .allowsHitTesting(false)
                    }
                }
                .opacity(enabled ? 1 : 0.48)
                .scaleEffect(down && !reduceMotion ? 0.96 : 1)
                .animation(reduceMotion ? nil : .smooth(duration: 0.12), value: down)
                .onHover { hovered = $0 }
        }
    }
}

extension View {
    func liquidButton(compact: Bool = false, bare: Bool = false,
                      prominent: Bool = false, radius: CGFloat? = nil) -> some View {
        buttonStyle(LiquidButtonStyle(compact: compact, bare: bare, prominent: prominent, radius: radius))
            .focusEffectDisabled()
    }
}

/// The meter has a different update rate from the rest of the controls.
/// A clipped, unanimated fill keeps peak positions accurate at both ends.
struct GlassMeter: ProgressViewStyle {
    var hot: Bool

    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { bounds in
            ZStack(alignment: .leading) {
                GlassLens(finish: .well)
                Capsule().fill(hot ? Color.red : Color.accentColor)
                    .frame(width: bounds.size.width * CGFloat(configuration.fractionCompleted ?? 0))
            }
            .clipShape(Capsule())
        }
        .frame(height: 7)
    }
}

extension View {
    func glassField() -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, 11)
            .frame(minHeight: 28)
            .background { GlassLens(finish: .well) }
    }
}
