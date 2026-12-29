import SwiftUI

struct ReceiverWelcome: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var loc: Language

    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var obs: OBSController
    var showAudio = false
    var openAudio: () -> Void = {}

    private var starting: Bool { engine.status == "Starting receiver" }

    var body: some View {
        VStack(spacing: 12) {
            if !engine.pin.isEmpty {
                pairing
            } else if engine.testing || (engine.active && engine.ready) {
                if engine.status == "iPad paused mirroring." {
                    Label(loc(engine.status), systemImage: "pause.circle")
                } else {
                    ProgressView().accessibilityLabel(loc(engine.status))
                }
            } else if starting || engine.ready {
                ready
            } else {
                unavailable
            }
            if engine.pin.isEmpty && !engine.active && !engine.testing &&
                !recorder.active && !obs.connected && !obs.connecting && !obs.active {
                // Reserve the same height to avoid a vertical jump as tools slide in.
                ZStack {
                    if showAudio && !starting {
                        Button(action: openAudio) {
                            Label(loc("Audio only…"), systemImage: "mic")
                                .padding(.horizontal, 5)
                        }
                        .liquidButton()
                        .controlSize(.large)
                        .help(loc("Open audio recording settings"))
                        .transition(.opacity)
                    }
                }
                .frame(height: 40)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var pairing: some View {
        VStack(spacing: 8) {
            Text(loc("Enter this code on your iPad"))
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: engine.pin)
                .font(.system(size: 52, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .tracking(5)
                .textSelection(.enabled)
                .speechSpellsOutCharacters()
                .privacySensitive()
        }
    }

    private var ready: some View {
        VStack(spacing: 8) {
            DeviceArtwork()
                .frame(maxHeight: 112)
                .padding(.bottom, 8)
            // Use the very same layout during discovery. Don't offer a name
            // to select until the receiver has actually started.
            if starting {
                instructions.redacted(reason: .placeholder).disabled(true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(loc("Starting receiver"))
            } else {
                instructions
            }
        }
        .frame(maxWidth: 540)
    }

    private var instructions: some View {
        VStack(spacing: 8) {
            SettingsLink {
                Text(verbatim: engine.name)
                    .font(.title.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(loc("Receiver Settings…"))
            .accessibilityHint(loc("Open receiver settings"))
            .accessibilityAddTraits(.isHeader)
            Text(guidance)
                .monospacedDigit()
                .font(.body)
                .foregroundStyle(.supportingLabel)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380, minHeight: 20)
        }
    }

    private var guidance: String {
        let wait = engine.pairingWait
        if wait > 0 {
            return loc("Too many incorrect codes. Try again in") + String(format: " %d:%02d", wait / 60, wait % 60)
        }
        return engine.fallback ? loc("USB disconnected. Select this Mac again in Screen Mirroring.") :
            loc("On your iPad, select this Mac in Control Center → Screen Mirroring.")
    }

    private var unavailable: some View {
        VStack(spacing: 12) {
            Image(systemName: engine.enabled ? "rectangle.on.rectangle.slash" : "power")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(loc(engine.status))
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            if engine.enabled {
                SettingsLink { Text(loc("Receiver Settings…")) }
            } else if engine.videoAvailable {
                Button(loc("Start Receiver")) { engine.toggle() }
                    .liquidButton(prominent: true)
                    .disabled(recorder.usesMirror)
            }
        }
        .controlSize(.large)
        .frame(maxWidth: 380)
    }
}
