import SwiftUI

private extension Metrics {
    var frameRate: String { String(format: "%.1f fps", fps) }
    var bitrate: String { String(format: "%.2f Mbps", mbps) }
}

/// Show the actual source, never a guessed route when the receiver is off.
struct StreamSource: View {
    @EnvironmentObject private var engine: Engine

    @ViewBuilder var body: some View {
        if engine.testing {
            HStack(spacing: 0) {
                ForEach([Color.white, .yellow, .cyan, .green, Color(nsColor: .magenta), .red, .blue, .black], id: \.self) {
                    $0.frame(width: 2.5, height: 14)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.primary.opacity(0.55), lineWidth: 1) }
        } else if engine.ready, let link = engine.link {
            if link.wifi {
                // The broad upper arcs pull the visual centre above the
                // clock. Align the ink, keeping a fixed source slot.
                Image(systemName: "wifi").offset(y: 0.5)
            } else {
                // The USB trident fits the same optical box as the Wi-Fi symbol.
                Canvas { context, _ in
                    var path = Path()
                    path.move(to: CGPoint(x: 10, y: 17))
                    path.addLine(to: CGPoint(x: 10, y: 3))
                    for (x, y): (CGFloat, CGFloat) in [(5, 9), (15, 6)] {
                        path.move(to: CGPoint(x: 10, y: y + 5))
                        path.addCurve(to: CGPoint(x: x, y: y),
                                      control1: CGPoint(x: 10, y: y + 2),
                                      control2: CGPoint(x: x, y: y + 4))
                    }
                    context.stroke(path, with: .foreground, lineWidth: 1.5)
                    var tips = Path()
                    tips.addEllipse(in: CGRect(x: 7.5, y: 15, width: 5, height: 5))
                    tips.addEllipse(in: CGRect(x: 3, y: 6, width: 4, height: 4))
                    tips.addRect(CGRect(x: 13, y: 3, width: 4, height: 4))
                    tips.move(to: CGPoint(x: 7.5, y: 4))
                    tips.addLine(to: CGPoint(x: 10, y: 0))
                    tips.addLine(to: CGPoint(x: 12.5, y: 4))
                    tips.closeSubpath()
                    context.fill(tips, with: .foreground)
                }.frame(width: 20, height: 20)
            }
        } else {
            Image(systemName: "airplayvideo")
        }
    }
}

/// The toolbar has one consistent source target before, during and after
/// a take. StreamDetails owns the format, rate and diagnostics.
struct StreamStatus: View {
    var body: some View {
        StreamSource()
            .font(.system(size: 15, weight: .medium))
            .frame(width: 20, height: 20)
    }
}

struct StreamDetails: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var loc: Language
    @EnvironmentObject private var recorder: LocalRecorder
    @Environment(\.dismiss) private var dismiss
    var warning: String? = nil

    var body: some View {
        let m = engine.metrics
        VStack(alignment: .leading, spacing: 14) {
            Text(loc("Stream Details")).sectionHeading()
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(.titleAndIcon).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                if engine.testing {
                    Text(loc("Test Card"))
                } else if engine.ready, let link = engine.link {
                    value(loc("Connection"), link.title)
                } else {
                    Text(loc(engine.status.title)).fixedSize(horizontal: false, vertical: true)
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
                .disabled(recorder.usesMirror)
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
