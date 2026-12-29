import SwiftUI

/// Expanded rows share the centre of the 26 pt utility button, even where
/// the title bar uses a larger hit target or an alert includes a count.
enum RecordingColumn {
    static let margin: CGFloat = 20
    static let button: CGFloat = 26
    static let railButton: CGFloat = 40
    static let headerMargin = margin + (button - railButton) / 2
    static let gap: CGFloat = 8
}

struct RecordingStatus: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var timer: MarkerTimer
    @EnvironmentObject private var loc: Language

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var prominent = false
    var compact = false

    var body: some View {
        if recorder.recording || timer.active {
            let paused = timer.active ? timer.paused : recorder.paused
            let time = timer.active ? timer.time : recorder.time
            let state = timer.active ? loc("Timer Only") : loc("Recording")
            let label = paused ? state + " · " + loc("Paused") : state
            let size: CGFloat = prominent ? 12 : compact ? 6 : 8
            let short = compact && time.hasPrefix("00:")
            let stack = compact && (!short || (timer.active && paused))
            let arrangement = stack ? AnyLayout(VStackLayout(spacing: 2))
                                    : AnyLayout(HStackLayout(spacing: prominent ? 9 : compact ? 3 : 6))
            arrangement {
                if timer.active {
                    Image(systemName: "timer")
                }
                if !timer.active || paused {
                    Group {
                        if paused {
                            Image(systemName: "pause.fill")
                                .font(.system(size: size, weight: .bold))
                        } else {
                            Circle().fill(.red).frame(width: size, height: size)
                        }
                    }
                    .frame(width: size + 2)
                }
                Text(verbatim: short ? String(time.dropFirst(3)) : time)
                    .font(prominent ? .title2.weight(.medium) : compact ? .system(size: 11, weight: .semibold) : .callout.weight(.semibold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: false))
                    .animation(reduceMotion || paused ? nil : .smooth(duration: 0.16), value: time)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(label)
            .accessibilityValue(time)
            .help(label)
        }
    }
}

struct RecordingView<LiveTools: View, Rail: View>: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var timer: MarkerTimer
    @EnvironmentObject private var loc: Language
    @Binding var markerTools: Bool
    @State private var menuOpen = false
    var visible = true
    var folded = false
    var detailsOpen = false
    var toggleFold: () -> Void = {}
    var finishedEditing: () -> Void = {}
    var editorWidth: CGFloat? = nil
    @ViewBuilder let liveTools: () -> LiveTools
    @ViewBuilder let rail: (Binding<RecordingMode>) -> Rail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var expanded: Bool { visible && !folded }
    private var canFold: Bool { !expanded || (recorder.checking == nil && recorder.listening == nil) }
    private var canDismiss: Bool { expanded && canFold && !menuOpen && !detailsOpen }

    private var swap: AnyTransition {
        reduceMotion ? .identity : .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.14).delay(0.07)),
            removal: .opacity.animation(.easeOut(duration: 0.09)))
    }

    private var mode: Binding<RecordingMode> {
        Binding(get: {
            markerTools ? .markers : .capture
        }, set: { selection in
            guard !recorder.active, !timer.active else { return }
            markerTools = selection == .markers
            if markerTools { recorder.clearCheck() }
        })
    }

    var body: some View {
        // Mount one set of controls. Hiding the other with opacity still
        // leaves duplicate disabled actions in the macOS accessibility tree.
        ZStack(alignment: .topLeading) {
            if expanded {
                VStack(spacing: 0) {
                    header
                    if markerTools {
                        markerPanel.transition(.opacity)
                    } else {
                        LocalRecordingView(finishedEditing: finishedEditing).transition(.opacity)
                    }
                }
                .padding(.bottom, 12)
                .buttonStyle(LiquidButtonStyle())
                .smoothChange(mode.wrappedValue)
                .frame(width: editorWidth)
                .transition(swap)
            } else if visible {
                rail(mode)
                    .frame(width: MirrorLayout.railWidth)
                    .transition(swap)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            if visible {
                // A single control travels with the edge. Its position and
                // hit target survive a reversal while the two contents fade.
                let inset = (MirrorLayout.railWidth - RecordingColumn.railButton) / 2
                RailButton(folded ? loc("Expand Recording Tools") : loc("Collapse Recording Tools"),
                           "chevron.right", hint: "⇧⌘R", action: toggleFold)
                    .rotationEffect(.degrees(folded ? 0 : 180))
                    .keyboardShortcut(canDismiss ? .cancelAction : nil)
                    .disabled(!canFold)
                    .padding(.trailing, folded ? inset : RecordingColumn.headerMargin)
                    .padding(.top, folded ? inset : 8)
            }
        }
        .onPreferenceChange(GlassMenuOpen.self) { menuOpen = $0 }
    }

    private var header: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                if timer.active || recorder.recording {
                    // The clock stays with the source in the window toolbar.
                    liveTools().frame(maxWidth: .infinity)
                } else {
                    GlassSegments(title: loc("Recording mode"), selection: mode, options: [
                        GlassOption(.capture, loc("Recording"), symbol: "record.circle"),
                        GlassOption(.markers, loc("Markers"), hint: loc("Start Marker Timer"), symbol: "timer")
                    ])
                    .frame(width: 112).frame(maxWidth: .infinity)
                    .disabled(recorder.active)
                }
            }
            .frame(height: RecordingColumn.railButton)
            .padding(.horizontal, RecordingColumn.headerMargin + RecordingColumn.railButton)
            if !markerTools, let gb = recorder.freeGB, gb < 5 {
                let amount = String(format: "%.1f GB", gb)
                Label(amount, systemImage: "exclamationmark.triangle")
                    .font(.callout.monospacedDigit())
                    .help(loc("Recording space available"))
                    .accessibilityLabel(loc("Recording space available"))
                    .accessibilityValue(amount)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var markerPanel: some View {
        VStack(spacing: 12) {
            if timer.active {
                TakeActions(paused: timer.paused, timerOnly: true, toggle: timer.togglePause,
                            stop: timer.stop, mark: timer.mark)
            } else {
                let hint = loc("The timer saves markers without recording video.")
                TransportButton(title: loc("Start Marker Timer"), symbol: "timer", action: timer.start)
                    .disabled(timer.writeFailed || recorder.active).help(hint).accessibilityHint(hint)
                Text(hint).supportingText()
                if timer.elapsed > 0 {
                    Text(verbatim: timer.time).monospacedDigit()
                        .accessibilityLabel(loc("Elapsed time")).accessibilityValue(timer.time)
                }
            }
            SettingsScroll {
                VStack(spacing: 8) {
                    if timer.writeFailed {
                        Label(loc("CSV write failed. Check space and Movies access."), systemImage: "exclamationmark.triangle")
                            .font(.callout)
                        Button(loc("Try Again"), action: timer.save)
                    }
                    RecordingMarkers(items: timer.markers, file: timer.markerFile)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }
}
