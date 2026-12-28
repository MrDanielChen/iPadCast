import SwiftUI

/// A short history of measured peaks makes pauses and clipped phrases
/// visible during a voice check. No samples are copied into SwiftUI.
struct AudioStage: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let showTime: Bool
    @State private var history: [Double] = []

    private var level: Double {
        if recorder.checking == .microphone { return recorder.mic.db ?? -100 }
        return max(recorder.mic.db ?? -100, recorder.iPad.db ?? -100)
    }

    private var levelText: String {
        level > -100 ? String(format: "%.1f dBFS", level) : "−∞ dBFS"
    }

    var body: some View {
        VStack(spacing: 18) {
            if let step = recorder.step {
                Text(step.phase == .speech && recorder.style == .singing ?
                     loc("Sing normally") : step.phase.prompt(loc))
                    .font(.title2.weight(.medium))
                Text("\(step.secondsLeft) s").font(.system(size: 54, weight: .medium, design: .rounded))
                    .monospacedDigit()
            } else {
                Label(recorder.paused ? loc("Paused") : loc("Audio only"),
                      systemImage: recorder.paused ? "pause.circle" : "waveform")
                    .font(.headline).foregroundStyle(.supportingLabel)
                if showTime {
                    Text(recorder.time).font(.system(size: 50, weight: .medium, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityLabel(loc("Elapsed time")).accessibilityValue(recorder.time)
                }
            }
            if !reduceMotion {
                Canvas { context, size in
                    let step = size.width / 60
                    for i in 0..<60 {
                        let index = history.count - 60 + i
                        let db = index >= 0 ? history[index] : -100
                        let fraction = CGFloat(min(1, max(0, (db + 60) / 60)))
                        let height = max(3, fraction * size.height)
                        let bar = CGRect(x: CGFloat(i) * step, y: (size.height - height) / 2,
                                         width: step * 0.62, height: height)
                        let color: Color = db >= -1 ? .red : db > -6 ? .orange : .accentColor
                        context.fill(Path(roundedRect: bar, cornerRadius: step / 2),
                                     with: .color(db < -60 ? .secondary.opacity(0.3) : color))
                    }
                }
                .frame(maxWidth: 380, maxHeight: 86)
                .accessibilityHidden(true)
            }
            Text(verbatim: levelText)
                .monospacedDigit().foregroundStyle(.supportingLabel)
                .accessibilityLabel(loc("Input level"))
                .accessibilityValue(levelText)
        }
        .padding(24)
        .onChange(of: recorder.elapsed) { _, _ in
            guard !reduceMotion, !recorder.paused else { return }
            history.append(level)
            if history.count > 60 { history.removeFirst() }
        }
    }
}
