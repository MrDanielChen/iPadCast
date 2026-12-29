import SwiftUI

extension SoundCheck.Phase {
    func prompt(_ loc: Language) -> String {
        switch self {
        case .room: return loc("Stay quiet")
        case .speech: return loc("Use your normal voice")
        case .playback: return loc("Play iPad audio")
        }
    }
}

extension SoundCheck.Advice {
    func message(_ loc: Language) -> String {
        switch self {
        case .noMeter, .noSignal: return loc("No sound detected. Check the input.")
        case .tooBrief: return loc("Too little sound. Test again.")
        case .reduceInput: return loc("Input at full scale. Lower the mic gain.")
        case .noisyRoom: return loc("Voice close to room level. Move nearer the mic and retest.")
        case .background: return loc("Background audible. Try noise reduction and retest.")
        case .low: return loc("Low peak. Check the source level.")
        case .high: return loc("High peak. Leave more headroom.")
        case .inRange: return loc("Peak in range")
        }
    }
}

extension RecordingAlert {
    var sourceSymbol: String? {
        switch self {
        case .silent(let source), .overload(let source): return source == .microphone ? "mic.fill" : "ipad.landscape"
        default: return nil
        }
    }

    func shortTitle(_ loc: Language, live: Bool) -> String {
        switch self {
        case .silent: return live ? loc("No sound for 8 seconds.") : loc("No sound detected")
        case .overload: return loc("Near clipping")
        default: return title(loc, live: live)
        }
    }

    func title(_ loc: Language, live: Bool = false) -> String {
        switch self {
        case .silent(let source):
            let name = source == .microphone ? loc("Microphone silent") : loc("iPad audio silent")
            return live ? name + " · 8 s" : name
        case .overload(let source):
            return (source == .microphone ? loc("Microphone") : loc("iPad audio")) + " · " + loc("Near clipping")
        case .dropped: return loc("Audio packets dropped. Check the connection.")
        case .mix(.silent): return loc("No sound detected")
        case .mix(let result): return result.label(loc)
        case .notVerified: return loc("Couldn’t verify audio. Play the file to check.")
        case .normalization: return loc("Saved the original mix. Loudness adjustment could not finish.")
        }
    }

    func guidance(_ loc: Language) -> String? {
        switch self {
        case .silent(.microphone): return loc("Check the microphone input.")
        case .silent(.iPad): return loc("Check the iPad volume and connection.")
        case .overload(.microphone): return loc("Lower the mic gain.")
        case .overload(.iPad): return loc("Lower the iPad volume.")
        case .mix(.silent), .mix(.empty): return loc("No sound detected. Check the input.")
        default: return nil
        }
    }
}

extension LocalRecorder {
    var liveAlerts: [RecordingAlert] {
        guard recording else { return [] }
        return RecordingAlert.live(mic: hasMic ? mic : nil, pad: includePad ? iPad : nil,
                                   dropped: dropped, paused: paused)
    }

    var savedAlerts: [RecordingAlert] {
        RecordingAlert.saved(silent: silent, mix: verified?.result,
                             verifying: verifying, normalizationFailed: normalizationFailed)
    }
}

/// A single headline is visible at rest. Opening it reveals the other
/// affected sources, action hints and, for a saved take, its measurements.
struct SoundSummary<Details: View>: View {
    @EnvironmentObject private var loc: Language
    let alerts: [RecordingAlert]
    var live = false
    @ViewBuilder let details: () -> Details
    @State private var open = false

    var body: some View {
        let title = alerts.first?.title(loc, live: live) ?? loc("Signal present")
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(spacing: 8) {
                    Group {
                        if alerts.isEmpty {
                            Image(systemName: "checkmark.circle").foregroundStyle(.supportingLabel)
                        } else {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .symbolRenderingMode(.palette).foregroundStyle(.black, .orange)
                        }
                    }
                    .frame(width: RecordingColumn.button)
                    if let symbol = alerts.first?.sourceSymbol { Image(systemName: symbol) }
                    Text(alerts.first?.shortTitle(loc, live: live) ?? title).font(.callout.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if alerts.count > 1 {
                        Text(verbatim: "+\(alerts.count - 1)").markerCount()
                    }
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(.supportingLabel)
                        .frame(width: RecordingColumn.button)
                }
                .padding(.vertical, 5)
                .frame(minHeight: 28).contentShape(Rectangle())
            }
            .liquidButton(compact: true, bare: true, radius: 10)
            .background {
                if !alerts.isEmpty {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.orange.opacity(0.10))
                }
            }
            .accessibilityLabel(title)
            .accessibilityHint(loc("Audio details"))
            .accessibilityAddTraits(open ? .isSelected : [])
            .help(loc("Audio details"))
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(alerts.indices, id: \.self) { index in
                        let issue = alerts[index]
                        if index != 0 {
                            HStack {
                                if let symbol = issue.sourceSymbol { Image(systemName: symbol) }
                                Text(issue.shortTitle(loc, live: live)).fontWeight(.medium)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(issue.title(loc, live: live))
                        }
                        if let hint = issue.guidance(loc) { Text(hint).supportingText() }
                    }
                    details()
                }
                .font(.callout).padding(.horizontal, 6)
            }
        }
    }
}

struct SoundSourceMeter: View {
    @EnvironmentObject private var loc: Language
    let source: SoundSource
    let reading: SoundMeter.Reading

    var body: some View {
        let title = source == .microphone ? loc("Microphone") : loc("iPad audio")
        let value = reading.db.flatMap { $0 > -100 ? String(format: "%.1f", $0) : nil } ?? "−∞"
        let unit = value + " dBFS"
        HStack(spacing: 10) {
            Image(systemName: source == .microphone ? "mic.fill" : "ipad.landscape")
                .font(.system(size: 15, weight: .medium)).frame(width: 20)
            ProgressView(value: min(1, max(0, ((reading.db ?? -60) + 60) / 60)))
                .progressViewStyle(GlassMeter(hot: reading.hot || reading.inputHot))
            Text(verbatim: value).monospacedDigit().font(.callout)
                .foregroundStyle(.supportingLabel).frame(width: 44, alignment: .trailing)
        }
        .frame(minHeight: 26)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title).accessibilityValue(unit)
        .help(title + "  " + unit)
    }
}
