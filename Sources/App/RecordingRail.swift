import SwiftUI

enum RecordingMode {
    case capture, markers
}

/// Keep the window controls on the left, even when the editor is folded.
/// The disclosure stays fixed while short windows can scroll the tools.
struct RecordingRail<Status: View, Action: View, Stream: View>: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var timer: MarkerTimer
    @EnvironmentObject private var loc: Language
    @Binding var mode: RecordingMode
    let expand: () -> Void
    @ViewBuilder let status: () -> Status
    @ViewBuilder let record: () -> Action
    @ViewBuilder let stream: () -> Stream

    private var active: Bool { recorder.recording || timer.active }

    var body: some View {
        let inset = (MirrorLayout.railWidth - RecordingColumn.railButton) / 2
        GeometryReader { available in
            let compact = available.size.height < (active ? 350 : 270)
            let gap: CGFloat = compact ? 2 : 6
            ScrollView(.vertical) {
                VStack(spacing: gap) {
                    status()
                    if active {
                        shortcuts(compact: compact)
                        if timer.active {
                            RailButton(loc("Stop Timer"), "stop.fill", side: compact ? 32 : 40) {
                                timer.stop()
                                expand()
                            }
                        } else {
                            record()
                        }
                        if !compact {
                            Text(verbatim: String(markerCount))
                                .lineLimit(1).minimumScaleFactor(0.65)
                                .markerCount().smoothChange(markerCount)
                                .accessibilityLabel(loc("Markers"))
                                .accessibilityValue(String(markerCount))
                                .help(markerHelp)
                        }
                    } else {
                        record()
                        RailButton(loc("Markers"), "timer", selected: mode == .markers) {
                            mode = .markers
                            expand()
                        }
                        .disabled(recorder.active)
                    }
                    Spacer(minLength: compact ? 2 : 10)
                    stream()
                }
                .frame(maxWidth: .infinity)
                .padding(.top, compact ? 2 : 6)
                .frame(minHeight: available.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        // Reserve both caps outside the viewport, including while scrolling.
        .padding(.top, inset + RecordingColumn.railButton + 4)
        .padding(.bottom, inset + 5)
        // A named external mic needs discovery even before the first expand.
        // Off and system-default inputs need no scan and no permission here.
        .watchInputs(enabled: recorder.hasMic && recorder.deviceID != MicDevice.system)
    }

    private var markerCount: Int {
        recorder.recording ? recorder.markers.count : timer.markers.count
    }

    private var markerHelp: String {
        let last = recorder.recording ? recorder.markers.last : timer.markers.last
        return last.map { loc($0.title) + "  " + $0.timecode } ?? loc("Markers")
    }

    @ViewBuilder private func shortcuts(compact: Bool) -> some View {
        let paused = timer.active ? timer.paused : recorder.paused
        RailButton(paused ? loc("Resume") : loc("Pause"), paused ? "play.fill" : "pause.fill",
                   hint: timer.active ? nil : "⌥⌘P", side: compact ? 32 : 40) {
            if timer.active { timer.togglePause() } else { recorder.togglePause() }
        }
        .disabled(recorder.state == .pausing)
        if compact {
            Menu {
                Button(loc("Mark Example"), systemImage: OBSMarkKind.example.symbol) { mark(.example) }
                Button(loc("Mark Retake"), systemImage: OBSMarkKind.retake.symbol) { mark(.retake) }
                Button(loc("Mark Slip"), systemImage: OBSMarkKind.mistake.symbol) { mark(.mistake) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "bookmark")
                    Text(verbatim: String(markerCount)).font(.callout.monospacedDigit())
                }
                .frame(minWidth: 40, minHeight: 32)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(loc("Markers")).accessibilityValue(String(markerCount))
            .help(markerHelp).disabled(paused)
        } else {
            Group {
                RailButton(loc("Mark Example"), OBSMarkKind.example.symbol, hint: "⌥⌘1") { mark(.example) }
                RailButton(loc("Mark Retake"), OBSMarkKind.retake.symbol, hint: "⌥⌘2") { mark(.retake) }
                RailButton(loc("Mark Slip"), OBSMarkKind.mistake.symbol, hint: "⌥⌘3") { mark(.mistake) }
            }
            .disabled(paused)
        }
    }

    private func mark(_ kind: OBSMarkKind) {
        if recorder.recording { recorder.mark(kind) }
        else if timer.active { timer.mark(kind) }
    }
}

struct RailButton: View {
    fileprivate static var tile: Circle { Circle() }

    let title: String
    let symbol: String
    let selected: Bool
    let hint: String?
    let side: CGFloat
    let action: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    init(_ title: String, _ symbol: String, selected: Bool = false, hint: String? = nil,
         side: CGFloat = RecordingColumn.railButton, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.selected = selected
        self.hint = hint
        self.side = side
        self.action = action
    }

    #if INTERFACE_REVIEW
    @Environment(\.reviewRailFocus) private var reviewFocus
    private var showsFocus: Bool { focused || (reviewFocus && symbol == "chevron.right") }
    #else
    private var showsFocus: Bool { focused }
    #endif

    var body: some View {
        Button(action: action) {
            GlassSymbol(name: symbol, side: side)
                .font(.system(size: 16, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(LiquidButtonStyle(compact: true, bare: true, drawsFocus: false))
        .focused($focused)
        .focusEffectDisabled()
        #if INTERFACE_REVIEW
        // Ask SwiftUI for focus in the test window only. Leave the fixed
        // light and dark samples unfocused for comparison.
        .task {
            guard symbol == "chevron.right", CommandLine.arguments.contains("--window") else { return }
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

/// Read the existing recording meters, or the decoded iPad monitor when
/// there is no take. This view never opens the microphone or stores samples.
struct RecordingWaterline: View {
    @AppStorage(RailMeterMode.key) private var mode = RailMeterMode.defaultValue
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var engine: Engine

    @ViewBuilder
    var body: some View {
        // Remove the monitor timeline as well as its drawing when hidden.
        if mode.isVisible(recording: recorder.recording) { meter }
    }

    @ViewBuilder private var meter: some View {
        if recorder.recording {
            let level = RailLevel.fraction(mic: recorder.hasMic ? recorder.mic.db : nil,
                                           pad: recorder.includePad ? recorder.iPad.db : nil,
                                           paused: recorder.paused)
            WaterSurface(level: level)
        } else if engine.active && !engine.testing && !engine.muted && engine.status != "iPad paused mirroring." {
            // Restrict the monitor reader to a visible, connected rail.
            TimelineView(.periodic(from: .now, by: 1.0 / 15)) { _ in
                WaterSurface(level: RailLevel.fraction(mic: nil, pad: engine.audio.playbackDB))
            }
        }
    }
}

/// No free-running motion. Each change of the incoming level moves the
/// entire surface, with a faster rise and a more leisurely fall.
struct WaterSurface: View {
    let level: CGFloat
    @EnvironmentObject private var loc: Language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @State private var displayed: CGFloat = 0

    var body: some View {
        let strong = contrast == .increased
        let dark = scheme == .dark
        let ink = Color(nsColor: .systemBlue)
        let flat = reduceMotion || strong
        let wave = Wave(amount: displayed, back: false, flat: flat)
        ZStack {
            if !flat {
                Wave(amount: displayed, back: true, flat: false)
                    .fill(ink.opacity(dark ? 0.18 : 0.09))
            }
            wave.fill(ink.opacity(strong ? 0.12 : dark ? 0.27 : 0.15))
            Wave(amount: displayed, back: false, flat: flat, line: true)
                .stroke(strong ? Color.primary : ink.opacity(dark ? 0.95 : 0.78), lineWidth: strong ? 2 : 1.25)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loc("Volume"))
        .accessibilityValue(level <= 0 ? "−∞" : String(format: "%.0f dBFS", Double(level * 60 - 60)))
        .onChange(of: level, initial: true) { old, new in
            let motion: Animation? = reduceMotion || old == new ? nil : .smooth(duration: new > old ? 0.15 : 0.35)
            withAnimation(motion) { displayed = new }
        }
    }

    private struct Wave: Shape {
        var amount: CGFloat
        let back: Bool
        let flat: Bool
        var line = false
        var animatableData: CGFloat {
            get { amount }
            set { amount = newValue }
        }

        func path(in rect: CGRect) -> Path {
            guard amount > 0.001 else { return Path() }
            let t = min(1, amount)
            let y = rect.maxY - t * rect.height
            let height = flat ? 0 : min(1, 12 * t) * (back ? -6 : 5)
            let tilt = height * sin(t * 10 + (back ? 0.8 : 0))
            let base = y + (back ? -2 : 0)
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: base - tilt))
            path.addCurve(to: CGPoint(x: rect.maxX, y: base + tilt),
                          control1: CGPoint(x: rect.minX + rect.width * 0.32, y: base + 2 * height + tilt),
                          control2: CGPoint(x: rect.minX + rect.width * 0.68, y: base - 2 * height - tilt))
            if !line {
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
            return path
        }
    }
}
