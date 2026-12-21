import AppKit
import SwiftUI

extension View {
    /// Let the window determine the curvature of the floating inspector.
    /// Keep the mask and material concentric even when the toolbar resizes.
    @ViewBuilder func recordingPanel() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            let shape = ConcentricRectangle(corners: .concentric(minimum: .fixed(16)), isUniform: true)
            clipShape(shape).glassEffect(.regular, in: shape)
        } else {
            legacyPanel()
        }
        #else
        legacyPanel()
        #endif
    }

    private func legacyPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return clipShape(shape).background(.regularMaterial, in: shape)
    }
}

// Draw the backdrop behind the window's controls. Keeping the mirror in
// the foreground prevents blur, tint or transition effects on live frames.
struct WindowMaterial: NSViewRepresentable {
    private final class Backdrop: NSVisualEffectView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
        }
    }
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = Backdrop()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct CastBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            WindowMaterial()
            let day = scheme == .light
            let blue = day ? Color(red: 0.78, green: 0.90, blue: 1.0)
                           : Color(red: 0.055, green: 0.16, blue: 0.31)
            let base = day ? Color.white : Color(red: 0.015, green: 0.035, blue: 0.085)
            if contrast == .increased {
                base
            } else {
                LinearGradient(stops: [.init(color: blue, location: 0),
                                       .init(color: base, location: 0.76)],
                               startPoint: .top, endPoint: .bottom)
                    .opacity(opaque ? 1 : day ? 0.88 : 0.92)
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct CastButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    var radius: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .foregroundStyle(.primary)
            .opacity(enabled ? 1 : 0.44)
            .background {
                shape.fill(.primary.opacity(pressed ? 0.18 : hover && enabled ? 0.10 : 0))
            }
            .contentShape(shape)
            .onHover { hover = $0 }
            .scaleEffect(pressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.13), value: pressed)
            .animation(.easeOut(duration: 0.12), value: hover)
    }
}

struct CapsuleActionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .padding(.horizontal, 13)
            .foregroundStyle(prominent ? Color.white : .primary)
            .frame(minHeight: prominent ? 30 : 33)
            .background(prominent ? Color.accentColor : Color.primary.opacity(0.085), in: Capsule())
            .overlay {
                Capsule().fill(.primary.opacity(configuration.isPressed ? 0.15 : hovering && enabled ? 0.06 : 0))
            }
            .opacity(enabled ? 1 : 0.5)
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.14), value: configuration.isPressed)
    }
}
