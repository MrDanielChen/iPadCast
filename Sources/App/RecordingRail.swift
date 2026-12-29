import SwiftUI

enum RecordingMode {
    case video, audio, obs
}

/// The rail offers non-destructive actions only. The top chevron stays
/// in the same place when switching between the rail and editor.
struct RecordingRail: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var obs: OBSController
    @EnvironmentObject private var loc: Language
    @Environment(\.colorScheme) private var scheme
    @Namespace private var selection
    @Binding var mode: RecordingMode
    let canDismiss: Bool
    let toggleFold: () -> Void
    let close: () -> Void

    private var active: Bool { recorder.recording || obs.active }

    var body: some View {
        VStack(spacing: 6) {
            RailButton(loc("Expand Recording Tools"), "chevron.left", action: toggleFold)
                .disabled(recorder.checking != nil || recorder.listening != nil)
            Divider().frame(width: 26).padding(.vertical, 4)
            if active {
                shortcuts
            } else {
                VStack(spacing: 4) {
                    item(.video, loc("iPad video"), "ipad.landscape")
                    item(.audio, loc("Audio only"), "mic")
                    item(.obs, loc("OBS & Timer"), "timer")
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(loc("Recording mode"))
                .disabled(recorder.active || obs.active || obs.busy)
                .smoothChange(mode)
            }
            Spacer(minLength: 4)
            if active {
                let markers = recorder.recording ? recorder.markers : obs.markers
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
                RailButton.tile
                    .fill(Color.white.opacity(scheme == .light ? 0.94 : 0.18))
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                    .overlay(alignment: .trailing) {
                        Capsule().fill(Color.accentColor).frame(width: 3, height: 14)
                    }
                    .matchedGeometryEffect(id: "mode", in: selection)
            }
        }
    }

    @ViewBuilder private var shortcuts: some View {
        let local = recorder.recording
        let paused = local ? recorder.paused : obs.paused
        if local || obs.recording {
            RailButton(paused ? loc("Resume") : loc("Pause"), paused ? "play.fill" : "pause.fill",
                       hint: local ? "⌥⌘P" : nil) {
                if local { recorder.togglePause() } else { obs.togglePause() }
            }
            .disabled(local ? recorder.state == .pausing : obs.busy)
        }
        Group {
            RailButton(loc("Mark Example"), "bookmark", hint: "⌥⌘1") { mark(.example) }
            RailButton(loc("Mark Retake"), "arrow.counterclockwise", hint: "⌥⌘2") { mark(.retake) }
            RailButton(loc("Mark Slip"), "text.bubble", hint: "⌥⌘3") { mark(.mistake) }
        }
        .disabled(paused)
    }

    private func mark(_ kind: OBSMarkKind) {
        if recorder.recording { recorder.mark(kind) }
        else if obs.active { obs.mark(kind) }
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
    @State private var hovered = false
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
                .background(Color.primary.opacity(hovered ? 0.065 : 0), in: Self.tile)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        .onHover { hovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(hint.map { title + "  " + $0 } ?? title)
    }
}

/// Use the same -60...0 dBFS scale as the inspector. Only the small footer
/// responds to meter updates. It has no clock, animation loop or audio tap.
struct RecordingWaterline: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var obs: OBSController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast != .increased {
            if reduceMotion || (!recorder.recording && !obs.recording) || recorder.paused || obs.paused {
                Waterline(level: -60)
            } else if recorder.recording {
                Waterline(level: max(recorder.hasMic ? recorder.mic.db ?? -60 : -60,
                                     recorder.includePad ? recorder.iPad.db ?? -60 : -60))
            } else {
                OBSWaterline(mic: obs.microphone, pad: obs.iPadAudio)
            }
        }
    }

    private struct OBSWaterline: View {
        @ObservedObject var mic: OBSAudioInput
        @ObservedObject var pad: OBSAudioInput

        var body: some View {
            Waterline(level: max(mic.available && !mic.muted ? mic.reading.db ?? -60 : -60,
                                 pad.available && !pad.muted ? pad.reading.db ?? -60 : -60))
        }
    }

    private struct Waterline: View {
        @Environment(\.colorScheme) private var scheme
        let level: Double

        var body: some View {
            let amount = min(1, max(0, (level + 60) / 60))
            let dark = scheme == .dark
            let crest = Color(red: 0.42, green: 0.78, blue: 0.99)
            let depth = Color(red: 0.12, green: 0.38, blue: 0.65)
            Wave()
                .fill(LinearGradient(colors: [crest.opacity(dark ? 0.32 : 0.50),
                                              depth.opacity(dark ? 0.48 : 0.32)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Wave().stroke(.white.opacity(dark ? 0.32 : 0.65), lineWidth: 1))
                .frame(height: 30 + 18 * CGFloat(amount))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private struct Wave: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: 8))
            path.addCurve(to: CGPoint(x: rect.width, y: 6),
                          control1: CGPoint(x: rect.width * 0.38, y: 23),
                          control2: CGPoint(x: rect.width * 0.61, y: -6))
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
            return path
        }
    }
}
