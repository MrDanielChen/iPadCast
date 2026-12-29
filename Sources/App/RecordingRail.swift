import SwiftUI

enum RecordingMode {
    case capture, markers
}

/// The rail offers non-destructive actions only. The top chevron stays
/// in the same place when switching between the rail and editor.
struct RecordingRail: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var timer: MarkerTimer
    @EnvironmentObject private var loc: Language
    @Namespace private var selection
    @Binding var mode: RecordingMode
    let canDismiss: Bool
    let toggleFold: () -> Void
    let close: () -> Void

    private var active: Bool { recorder.recording || timer.active }

    var body: some View {
        VStack(spacing: 6) {
            RailButton(loc("Expand Recording Tools"), "chevron.left", action: toggleFold)
                .disabled(recorder.checking != nil || recorder.listening != nil)
            Divider().frame(width: 26).padding(.vertical, 4)
            if active {
                shortcuts
            } else {
                VStack(spacing: 4) {
                    item(.capture, loc("Recording"), "record.circle")
                    item(.markers, loc("Start Marker Timer"), "timer")
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(loc("Recording mode"))
                .disabled(recorder.active || timer.active)
                .smoothChange(mode)
            }
            Spacer(minLength: 4)
            if active {
                let markers = recorder.recording ? recorder.markers : timer.markers
                let count = markers.count
                Text(verbatim: String(count))
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .markerCount().smoothChange(count)
                    .accessibilityLabel(loc("Markers"))
                    .accessibilityValue(String(count))
                    .help(markers.last.map { loc($0.title) + "  " + $0.timecode } ?? loc("Markers"))
            }
            RailButton(loc("Hide Recording Tools"), "xmark", hint: "⇧⌘R", action: close)
                .keyboardShortcut(canDismiss ? .cancelAction : nil)
        }
        .padding(.top, 8)
        .padding(.bottom, active ? 32 : 20)
        .frame(width: MirrorLayout.railWidth)
    }

    private func item(_ choice: RecordingMode, _ title: String, _ symbol: String) -> some View {
        let selected = mode == choice
        return RailButton(title, symbol, selected: selected) {
            if !selected { mode = choice }
            toggleFold()
        }
        .background {
            if selected {
                GlassLens(finish: .selected, radius: 12)
                    .overlay(alignment: .trailing) {
                        Capsule().fill(Color.accentColor).frame(width: 3, height: 14)
                    }
                    .matchedGeometryEffect(id: "mode", in: selection)
            }
        }
    }

    @ViewBuilder private var shortcuts: some View {
        let paused = timer.active ? timer.paused : recorder.paused
        RailButton(paused ? loc("Resume") : loc("Pause"), paused ? "play.fill" : "pause.fill",
                   hint: timer.active ? nil : "⌥⌘P") {
            if timer.active { timer.togglePause() } else { recorder.togglePause() }
        }
        .disabled(recorder.state == .pausing)
        Group {
            RailButton(loc("Mark Example"), OBSMarkKind.example.symbol, hint: "⌥⌘1") { mark(.example) }
            RailButton(loc("Mark Retake"), OBSMarkKind.retake.symbol, hint: "⌥⌘2") { mark(.retake) }
            RailButton(loc("Mark Slip"), OBSMarkKind.mistake.symbol, hint: "⌥⌘3") { mark(.mistake) }
        }
        .disabled(paused)
    }

    private func mark(_ kind: OBSMarkKind) {
        if recorder.recording { recorder.mark(kind) }
        else if timer.active { timer.mark(kind) }
    }
}

struct RailButton: View {
    fileprivate static var tile: RoundedRectangle {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
    }

    let title: String
    let symbol: String
    let selected: Bool
    let hint: String?
    let action: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(_ title: String, _ symbol: String, selected: Bool = false, hint: String? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.selected = selected
        self.hint = hint
        self.action = action
    }

    // The automatic foreground on macOS 26 can turn the trailing symbol
    // white on light material. Use its alpha mask with a fixed surface ink.
    private var ink: Color {
        let strong = contrast == .increased
        return Color(white: scheme == .dark ? (strong ? 1 : 0.94) : (strong ? 0 : 0.13))
    }

    #if INTERFACE_REVIEW
    @Environment(\.reviewRailFocus) private var reviewFocus
    private var showsFocus: Bool { focused || (reviewFocus && symbol == "chevron.left") }
    #else
    private var showsFocus: Bool { focused }
    #endif

    var body: some View {
        Button(action: action) {
            ink
                .frame(width: 40, height: 40)
                .mask {
                    Image(systemName: symbol)
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 16, weight: selected ? .semibold : .regular))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(LiquidButtonStyle(compact: true, bare: true, drawsFocus: false, radius: 12))
        .focused($focused)
        .focusEffectDisabled()
        #if INTERFACE_REVIEW
        // Ask SwiftUI for focus in the test window only. Leave the fixed
        // light and dark samples unfocused for comparison.
        .task {
            guard symbol == "chevron.left", CommandLine.arguments.contains("--window") else { return }
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { focused = true }
        }
        #endif
        .overlay {
            if showsFocus {
                Self.tile.strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor),
                                       lineWidth: contrast == .increased ? 3 : 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(hint.map { title + "  " + $0 } ?? title)
    }
}

/// Use the same -60...0 dBFS scale as the inspector. Only the small footer
/// responds to meter updates. It has no clock, animation loop or audio tap.
struct RecordingWaterline: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast != .increased, !reduceMotion, recorder.recording, !recorder.paused {
            Waterline(level: max(recorder.hasMic ? recorder.mic.db ?? -60 : -60,
                                 recorder.includePad ? recorder.iPad.db ?? -60 : -60))
        }
    }

    private struct Waterline: View {
        @Environment(\.colorScheme) private var scheme
        let level: Double

        var body: some View {
            let amount = CGFloat(min(1, max(0, (level + 60) / 60)))
            let ink = Color.primary
            let dark = scheme == .dark
            GeometryReader { bounds in
                let height = 18 + amount * 10
                ZStack {
                    Wave(crest: -3 - 3 * amount)
                        .fill(ink.opacity(0.045))
                    Wave(crest: 6 + 4 * amount)
                        .fill(ink.opacity(0.10))
                        .overlay(Wave(crest: 6 + 4 * amount)
                            .stroke(.white.opacity(dark ? 0.36 : 0.86), lineWidth: 1))
                }
                .frame(height: height)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: 36)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private struct Wave: Shape {
        var crest: CGFloat
        var animatableData: CGFloat {
            get { crest }
            set { crest = newValue }
        }

        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: 6))
            path.addCurve(to: CGPoint(x: rect.width, y: 5),
                          control1: CGPoint(x: rect.width * 0.36, y: 6 + crest),
                          control2: CGPoint(x: rect.width * 0.66, y: 5 - crest))
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
            return path
        }
    }
}
