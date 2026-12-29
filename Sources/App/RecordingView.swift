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

    var prominent = false

    var body: some View {
        if recorder.recording || timer.active {
            let paused = timer.active ? timer.paused : recorder.paused
            let time = timer.active ? timer.time : recorder.time
            let state = timer.active ? loc("Timer Only") : loc("Recording")
            let label = paused ? state + " · " + loc("Paused") : state
            let size: CGFloat = prominent ? 12 : 8
            HStack(spacing: prominent ? 9 : 6) {
                if timer.active {
                    Image(systemName: "timer")
                }
                if paused {
                    Image(systemName: "pause.fill")
                        .font(.system(size: size, weight: .bold))
                } else if !timer.active {
                    Circle().fill(.red).frame(width: size, height: size)
                }
                Text(verbatim: time)
                    .font(prominent ? .largeTitle.weight(.medium) : .callout.weight(.semibold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(time)
            .help(label)
        }
    }
}

struct RecordingView: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var timer: MarkerTimer
    @EnvironmentObject private var loc: Language
    @Binding var markerTools: Bool
    @State private var menuOpen = false
    var visible = true
    var folded = false
    var toggleFold: () -> Void = {}
    var finishedEditing: () -> Void = {}
    let close: () -> Void

    private var expanded: Bool { visible && !folded }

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
        ZStack(alignment: .trailing) {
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
                .transition(.identity)
            } else if visible {
                RecordingRail(mode: mode, canDismiss: visible, toggleFold: toggleFold, close: close)
                    .transition(.identity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .onPreferenceChange(GlassMenuOpen.self) { menuOpen = $0 }
        .onExitCommand { if visible && !menuOpen { close() } }
    }

    private var header: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                RailButton(loc("Hide Recording Tools"), "xmark", hint: "⇧⌘R", action: close)
                    .keyboardShortcut(expanded && !menuOpen ? .cancelAction : nil)
                if timer.active || recorder.recording {
                    RecordingStatus(prominent: true)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    GlassSegments(title: loc("Recording mode"), selection: mode, options: [
                        GlassOption(.capture, loc("Recording"), symbol: "record.circle"),
                        GlassOption(.markers, loc("Markers"), hint: loc("Start Marker Timer"), symbol: "timer")
                    ])
                    .frame(width: 112).frame(maxWidth: .infinity)
                    .disabled(recorder.active)
                }
                RailButton(loc("Collapse Recording Tools"), "chevron.right", action: toggleFold)
                    .disabled(recorder.checking != nil || recorder.listening != nil)
            }
            .padding(.horizontal, RecordingColumn.headerMargin)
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
