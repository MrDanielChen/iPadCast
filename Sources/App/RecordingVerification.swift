import SwiftUI
import UniformTypeIdentifiers

struct VerifyRecordingButton: View {
    private struct Selection: Identifiable {
        let id = UUID()
        let url: URL
    }

    @EnvironmentObject var loc: Language
    @State private var selecting = false
    @State private var file: Selection?
    @State private var failed = false

    var body: some View {
        Button { selecting = true } label: {
            Label(loc("Verify recording…"), systemImage: "doc.text.magnifyingglass")
        }
        .buttonStyle(.link)
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.movie, .audio]) { result in
            switch result {
            case .success(let url): file = Selection(url: url)
            case .failure: failed = true
            }
        }
        .alert(loc("Could not read audio. Try an MP4, MOV or WAV file."), isPresented: $failed) {
            Button(loc("OK")) {}
        }
        .sheet(item: $file) { item in RecordingVerification(url: item.url) }
    }
}

private struct RecordingVerification: View {
    @EnvironmentObject var loc: Language
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var tracks: [RecordingLevels] = []
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(loc("Recording audio")).font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle).privacySensitive()
            Text(loc("First 30 seconds of each audio track. Play the file to check clarity and sync."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            if !error.isEmpty {
                Text(loc(error)).fixedSize(horizontal: false, vertical: true)
            } else if tracks.isEmpty {
                ProgressView(loc("Checking audio…")).controlSize(.small)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(tracks.indices, id: \.self) { index in
                            let track = tracks[index]
                            HStack {
                                Text(loc("Track") + " \(index + 1)").fontWeight(.medium)
                                Spacer()
                                Text(label(track.result))
                                    .foregroundStyle(track.result == .signal ? Color.primary : Color.orange)
                            }
                            if let peak = track.peak, let rms = track.rms {
                                Text(loc("Peak") + String(format: "  %.1f dBFS     RMS  %.1f dBFS", peak, rms))
                                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(250, CGFloat(tracks.count) * 66))
            }
            HStack {
                Spacer()
                Button(loc("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
                    .buttonStyle(CapsuleActionStyle(prominent: true))
            }
        }
        .padding(24).frame(width: 430)
        .background { CastBackdrop() }
        .task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                tracks = try await RecordingProbe.analyze(url)
            } catch RecordingProbe.Failure.noTracks {
                self.error = "No readable audio tracks. Check OBS Output settings or remux MKV to MP4."
            } catch {
                self.error = "Could not read audio. Try an MP4, MOV or WAV file."
            }
        }
    }

    private func label(_ result: RecordingLevels.Result) -> String {
        switch result {
        case .empty: return loc("No samples")
        case .silent: return loc("Silent or nearly silent")
        case .brief: return loc("Very little sound")
        case .low: return loc("Low peak")
        case .hot: return loc("Near clipping")
        case .signal: return loc("Signal present")
        }
    }
}
