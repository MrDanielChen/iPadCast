import SwiftUI

enum RecordingMode {
    case video, audio, obs
}

/// The outer edge stays put as the editor folds away. No rail action starts
/// or ends a take. Those actions still require the expanded recording tools.
struct RecordingRail: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var obs: OBSController
    @EnvironmentObject private var loc: Language
    @Environment(\.colorScheme) private var scheme
    @Namespace private var selection
    @Binding var mode: RecordingMode
    let folded: Bool
    let canDismiss: Bool
    let toggleFold: () -> Void
    let close: () -> Void

    private var active: Bool { recorder.recording || obs.active }

    var body: some View {
        VStack(spacing: 6) {
            RailButton(folded ? loc("Expand Recording Tools") : loc("Collapse Recording Tools"),
                       folded ? "chevron.left" : "chevron.right", action: toggleFold)
                .disabled(recorder.checking != nil || recorder.listening != nil)
            Divider().frame(width: 26).padding(.vertical, 4)
            if folded && active {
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
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .padding(.horizontal, 6).frame(minWidth: 26, minHeight: 22)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .contentTransition(.numericText()).smoothChange(count)
                    .accessibilityLabel(loc("Markers"))
                    .accessibilityValue(String(count))
                    .help(markers.last.map { loc($0.title) + "  " + $0.timecode } ?? loc("Markers"))
            }
            RailButton(loc("Hide Recording Tools"), "xmark", hint: "⇧⌘R", action: close)
                .keyboardShortcut(canDismiss ? .cancelAction : nil)
        }
        .padding(.vertical, 8)
        .frame(width: MirrorLayout.railWidth)
        .background(Color.primary.opacity(folded ? 0 : 0.035))
    }

    private func item(_ choice: RecordingMode, _ title: String, _ symbol: String) -> some View {
        let selected = mode == choice
        return RailButton(title, symbol, selected: selected) {
            if !selected { mode = choice }
            if folded { toggleFold() }
        }
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(scheme == .light ? 0.88 : 0.18))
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

private struct RailButton: View {
    let title: String
    let symbol: String
    let selected: Bool
    let hint: String?
    let action: () -> Void
    @State private var hovered = false

    init(_ title: String, _ symbol: String, selected: Bool = false, hint: String? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.selected = selected
        self.hint = hint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: selected ? .semibold : .regular))
                .frame(width: 40, height: 40)
                .background(Color.primary.opacity(hovered ? 0.065 : 0),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if !reduceTransparency && contrast != .increased {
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
        let level: Double

        var body: some View {
            let amount = min(1, max(0, (level + 60) / 60))
            Canvas { context, size in
                let width = size.width
                let y = size.height - 16 - 28 * CGFloat(amount)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addCurve(to: CGPoint(x: width, y: y - 1),
                              control1: CGPoint(x: width * 0.38, y: y + 12),
                              control2: CGPoint(x: width * 0.61, y: y - 10))
                path.addLine(to: CGPoint(x: width, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: size.height))
                path.closeSubpath()
                let tint = Color(red: 0.21, green: 0.53, blue: 0.76)
                context.fill(path, with: .linearGradient(Gradient(colors: [tint.opacity(0.22), tint.opacity(0.1)]),
                                                        startPoint: CGPoint(x: 0, y: y),
                                                        endPoint: CGPoint(x: 0, y: size.height)))
            }
            .frame(height: 52)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
