import SwiftUI
import AppKit

// Older SDKs give titled windows on macOS 26 a small-radius WindowServer
// shadow. It can extend THROUGH the transparent corners of a larger mask.
// Use one owner for the silhouette and its edge, including after full screen.
private let needsWindowContour: Bool = {
    #if compiler(>=6.2)
    return false
    #else
    return ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
    #endif
}()

/// Preserve standard window buttons, dragging, focus, and full screen.
/// A transparent title bar allows the picture to meet the window edges.
struct SidebarWindowGround: NSViewRepresentable {
    let enabled: Bool
    final class Anchor: NSView {
        private var previous: (opaque: Bool, color: NSColor, transparent: Bool,
                               separator: NSTitlebarSeparatorStyle, shadow: Bool)?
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
            if previous == nil {
                previous = (window.isOpaque, window.backgroundColor, window.titlebarAppearsTransparent,
                            window.titlebarSeparatorStyle, window.hasShadow)
                window.titlebarAppearsTransparent = true
                window.titlebarSeparatorStyle = .none
            }
            if window.isOpaque { window.isOpaque = false }
            if window.backgroundColor != .clear { window.backgroundColor = .clear }
            if needsWindowContour && window.hasShadow { window.hasShadow = false }
        }

        func restore() {
            guard let previous, let window else { return }
            window.backgroundColor = previous.color
            window.isOpaque = previous.opaque
            window.titlebarAppearsTransparent = previous.transparent
            window.titlebarSeparatorStyle = previous.separator
            if needsWindowContour { window.hasShadow = previous.shadow }
            self.previous = nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Anchor { Anchor(frame: .zero) }
    func updateNSView(_ view: Anchor, context: Context) {
        // Keep the backing stable across Spaces. Restoring the legacy title
        // bar during full screen leaves a bright strip after the toolbar returns.
        let on = enabled || needsWindowContour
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
                    // Keep the sidebar light over the window canvas while
                    // retaining a little of the desktop tint.
                    if scheme == .light {
                        shape.fill(Color.white.opacity(opaque ? 0.45 : 0.72))
                    } else {
                        shape.fill(Color(red: 0.055, green: 0.065, blue: 0.095)
                            .opacity(opaque ? 0.22 : 0.32))
                    }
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
    var rail: Bool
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
            // Preserve the same material, reflection and clipping layer as the
            // panel changes width. Changing the view type here recreated the
            // scroll view and backdrop mid-gesture.
            let radius = MirrorLayout.panelRadius
            let top = rail ? MirrorLayout.railRadius : radius
            let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: radius,
                                               bottomTrailingRadius: radius, topTrailingRadius: top,
                                               style: .continuous)
            surface(content, in: shape)
        }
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
                shape.strokeBorder(Color.primary.opacity(strong ? 0.65 : (dark ? 0.16 : 0.17)),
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
        case .well: return Color.black.opacity(dark ? 0.16 : 0.075)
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
        #if INTERFACE_REVIEW
        @Environment(\.reviewRows) private var reviewRows
        @Environment(\.reviewIsRow) private var isRow
        #endif

        var body: some View {
            let down = configuration.isPressed
            #if INTERFACE_REVIEW
            let active = enabled && (hovered || down || (isRow && reviewRows == .hover))
            let ring = focused || (isRow && reviewRows == .focus && enabled)
            #else
            let active = enabled && (hovered || down)
            let ring = focused
            #endif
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
                    if ring && style.drawsFocus {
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

/// Newer SDKs let AppKit match the outline to its unified toolbar. When
/// linked with an older SDK on Tahoe, the content supplies the larger curve.
struct MirrorOutline: ViewModifier {
    let fullScreen: Bool
    @Environment(\.displayScale) private var scale
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if needsWindowContour {
            // Keep the sample buffer display layer mounted across transitions.
            let outline = RoundedRectangle(cornerRadius: fullScreen ? 0 : 27, style: .continuous)
            let strong = contrast == .increased
            content
                .overlay {
                    if !fullScreen {
                        outline.strokeBorder(Color.primary.opacity(strong ? 0.64 : (scheme == .dark ? 0.26 : 0.20)),
                                             lineWidth: strong ? 1 : 1 / max(1, scale))
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .clipShape(outline)
        } else {
            content
        }
    }
}

struct MirrorToolStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: 32, minHeight: 32)
            .contentShape(Rectangle())
            .background {
                if configuration.isPressed { Capsule().fill(Color.primary.opacity(0.15)) }
            }
    }
}
