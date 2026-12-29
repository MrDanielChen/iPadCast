import SwiftUI

private extension Metrics {
    var frameRate: String { String(format: "%.1f fps", fps) }
    var bitrate: String { String(format: "%.2f Mbps", mbps) }
}

struct StreamStatus: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var loc: Language

    var body: some View {
        let m = engine.metrics
        let audio = engine.audio.status
        HStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text(m.dimensions)
                    Text(m.frameRate).foregroundStyle(.supportingLabel)
                }.fixedSize()
                Text(m.dimensions).fixedSize()
            }
            Spacer(minLength: 0)
            // Keep faults visible without filling the mirror with codec or output data.
            switch audio {
            case "Unsupported audio", "Audio decode error", "Audio output unavailable":
                Label(loc(audio), systemImage: "exclamationmark.triangle")
            default:
                EmptyView()
            }
            if m.drops > 0 {
                Label(loc("Dropped") + " \(m.drops)", systemImage: "exclamationmark.triangle")
            }
        }
        .lineLimit(1)
        .monospacedDigit()
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 36)
        .contentShape(Rectangle())
    }
}

struct StreamDetails: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var loc: Language
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var obs: OBSController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let m = engine.metrics
        VStack(alignment: .leading, spacing: 14) {
            Text(loc("Stream Details")).sectionHeading()
            VStack(alignment: .leading, spacing: 8) {
                if engine.testing {
                    Text(loc("Test Card"))
                } else if engine.ready, let link = engine.link {
                    value(loc("Connection"), link.title)
                } else {
                    Text(loc(engine.status)).fixedSize(horizontal: false, vertical: true)
                }
                value(loc("Requested"), engine.options.requestedFormat)
                if m.frames > 0 {
                    value(loc("Resolution"), m.dimensions)
                    value(loc("Frame Rate"), m.frameRate)
                    value(loc("Codec"), m.codec)
                    if !engine.testing { value(loc("Bitrate"), m.bitrate) }
                    if m.drops > 0 { value(loc("Dropped"), String(m.drops)) }
                    let audio = engine.audio.status
                    if !audio.isEmpty { value(loc("Audio"), loc(audio)) }
                }
            }
            if engine.videoAvailable {
                if m.client {
                    Text(loc("Syphon connected")).font(.callout)
                } else {
                    Text(loc("Syphon ready")).font(.callout)
                        .help(loc("In OBS, add a Syphon Client and choose iPadCast."))
                        .accessibilityHint(loc("In OBS, add a Syphon Client and choose iPadCast."))
                }
            }
            if engine.canShowTestCard && !engine.testing {
                Button {
                    dismiss()
                    engine.toggleTest()
                } label: {
                    Label(loc("Show Test Card"), systemImage: "rectangle.split.3x1")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .disabled(obs.recording || recorder.usesMirror)
            }
        }
        .padding(20)
        .frame(width: 300, alignment: .leading)
        .frostedWindow()
    }

    private func value(_ label: String, _ reading: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).foregroundStyle(.supportingLabel)
            Spacer(minLength: 0)
            Text(verbatim: reading).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
