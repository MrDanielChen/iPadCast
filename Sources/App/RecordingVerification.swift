import SwiftUI
import UniformTypeIdentifiers

/// File selection uses the system panel. Analysis, results and retry all
/// stay in the inspector, with one task per selection (including rechecks).
struct VerifyRecordingButton<Accessory: View>: View {
    @ViewBuilder var accessory: () -> Accessory
    private struct Selection: Identifiable {
        let id = UUID()
        let url: URL
    }

    @EnvironmentObject private var loc: Language
    @State private var selecting = false
    @State private var file: Selection?
    @State private var tracks: [RecordingLevels] = []
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { selecting = true } label: {
                    Label(loc("Verify Recording…"), systemImage: "doc.text.magnifyingglass")
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .settingRowLabel(height: 28)
                }
                .settingRowButton(extending: .leading)
                if file != nil || error != nil {
                    SymbolButton(loc("Clear audio results"), "xmark.circle", action: clear)
                } else { accessory().fixedSize() }
            }
            .frame(minHeight: 28)
            if let file {
                Text(verbatim: file.url.lastPathComponent)
                    .lineLimit(1).truncationMode(.middle)
                    .privacySensitive()
            }
            if let error {
                Label(loc(error), systemImage: "exclamationmark.triangle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            } else if file != nil {
                if tracks.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).accessibilityHidden(true)
                        Text(loc("Checking audio…")).supportingText()
                    }
                    .frame(minHeight: 40)
                } else {
                    ForEach(tracks.indices, id: \.self) { index in
                        result(tracks[index], number: index + 1)
                    }
                    Text(loc("First 30 seconds of each audio track. Play the file to check clarity and sync."))
                        .supportingText()
                }
            }
        }
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.movie, .audio]) { result in
            clear()
            switch result {
            case .success(let url): file = Selection(url: url)
            case .failure: error = "Could not read audio. Try an MP4, MOV or WAV file."
            }
        }
        .task(id: file?.id) {
            if let file { await analyze(file) }
        }
    }

    private func clear() {
        file = nil
        error = nil
        tracks = []
    }

    private func analyze(_ selection: Selection) async {
        let url = selection.url
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let readings = try await RecordingProbe.analyze(url)
            guard !Task.isCancelled, file?.id == selection.id else { return }
            tracks = readings
        } catch let failure {
            guard !Task.isCancelled, file?.id == selection.id else { return }
            if case RecordingProbe.Failure.noTracks = failure {
                error = "No readable audio tracks. Choose a file with sound."
            } else {
                error = "Could not read audio. Try an MP4, MOV or WAV file."
            }
        }
    }

    private func result(_ track: RecordingLevels, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(loc("Track") + " \(number)").fontWeight(.medium)
                Spacer(minLength: 0)
                if track.result != .signal {
                    Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                }
                Text(track.result.label(loc)).multilineTextAlignment(.trailing)
            }
            if let peak = track.peak, let rms = track.rms {
                HStack {
                    Text(loc("Peak") + String(format: " %.1f dBFS", peak))
                    Spacer(minLength: 4)
                    Text(verbatim: String(format: "RMS %.1f dBFS", rms))
                }
                .monospacedDigit().supportingText()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension RecordingLevels.Result {
    func label(_ loc: Language) -> String {
        switch self {
        case .empty: return loc("No samples")
        case .silent: return loc("Silent or nearly silent")
        case .brief: return loc("Very little sound")
        case .low: return loc("Low peak")
        case .hot: return loc("Near clipping")
        case .signal: return loc("Signal present")
        }
    }
}
