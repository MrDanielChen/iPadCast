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
        HStack(spacing: 12) {
            Text(m.dimensions).foregroundStyle(.primary)
            // Drop whole groups at compact widths instead of truncating numbers or units.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    video
                    if !engine.testing { Text(m.bitrate).frame(minWidth: 72, alignment: .leading) }
                    if !engine.audio.status.isEmpty { Text(loc(engine.audio.status)) }
                }.fixedSize()
                video.fixedSize()
                Text(m.frameRate).fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
            Spacer(minLength: 0)
            if m.drops > 0 {
                Label(loc("Dropped") + " \(m.drops)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.primary)
            }
            Image(systemName: m.client ? "checkmark.circle" : "display")
                .accessibilityLabel(m.client ? loc("Syphon connected") : loc("Syphon ready"))
                .help(m.client ? loc("Syphon connected") : loc("Syphon ready"))
        }
        .lineLimit(1)
        .monospacedDigit()
        .foregroundStyle(.supportingLabel)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 36)
        .contentShape(Rectangle())
    }

    private var video: some View {
        HStack(spacing: 12) {
            Text(engine.metrics.codec)
            Text(engine.metrics.frameRate).frame(minWidth: 50, alignment: .leading)
        }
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
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(loc("Stream Details")).sectionHeading()
                if engine.testing {
                    Text(loc("Test Card"))
                } else if engine.ready, let link = engine.link {
                    value(loc("Connection"), link.title)
                } else {
                    Text(loc(engine.status)).supportingText()
                }
                value(loc("Requested"), "\(engine.options.size.title), \(engine.options.fps) fps")
            }
            if m.frames > 0 {
                VStack(spacing: 8) {
                    value(loc("Resolution"), m.dimensions)
                    value(loc("Codec"), m.codec)
                    value(loc("Frame Rate"), m.frameRate)
                    if !engine.testing { value(loc("Bitrate"), m.bitrate) }
                    value(loc("Dropped"), String(m.drops))
                    if !engine.audio.status.isEmpty { value(loc("Audio"), loc(engine.audio.status)) }
                }
            }
            if engine.videoAvailable {
                VStack(alignment: .leading, spacing: 4) {
                    Label(m.client ? loc("Syphon connected") : loc("Syphon ready"),
                          systemImage: m.client ? "checkmark.circle" : "display")
                    if !m.client {
                        Text(loc("In OBS, add a Syphon Client and choose iPadCast.")).supportingText()
                    }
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
        .frame(width: 300)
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
