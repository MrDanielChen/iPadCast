import SwiftUI

struct RecordingMarkers: View {
    @EnvironmentObject private var loc: Language
    let items: [OBSMarker]
    let file: URL?
    let active: Bool
    let paused: Bool
    let mark: (OBSMarkKind) -> Void
    @State private var copied: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(items.count > 8 ? loc("Recent Markers") : loc("Markers")).sectionHeading()
                Spacer(minLength: 4)
                if let file {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    } label: {
                        Label(loc("Show CSV"), systemImage: "folder")
                            .frame(minHeight: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.link)
                }
            }
            // The file action appears on the first successful write. Keep the
            // three marker buttons stationary for consecutive clicks.
            .frame(minHeight: 28)
            if active {
                HStack(spacing: 6) {
                    marker(loc("Example"), "1", .example)
                    marker(loc("Retake"), "2", .retake)
                    marker(loc("Slip"), "3", .mistake)
                }
                .disabled(paused)
            }
            if !items.isEmpty {
                VStack(spacing: 0) {
                    ForEach(items.suffix(8).reversed()) { item in
                        markerRow(item)
                    }
                }
            }
        }
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = nil }
        }
    }

    private func marker(_ name: String, _ key: String, _ kind: OBSMarkKind) -> some View {
        Button { mark(kind) } label: {
            VStack(spacing: 2) {
                Text(name).fontWeight(.medium)
                Text(verbatim: "⌥⌘" + key).font(.callout.monospacedDigit()).foregroundStyle(.supportingLabel)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(name)
        .accessibilityHint("⌥⌘" + key)
    }

    private func markerRow(_ item: OBSMarker) -> some View {
        let didCopy = copied == item.id
        let action = didCopy ? loc("Timecode Copied") : loc("Copy Timecode")
        return Button {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            if pasteboard.setString(item.timecode, forType: .string) { copied = item.id }
        } label: {
            HStack(spacing: 6) {
                Text(loc(item.title))
                if item.source == "Estimated" {
                    Image(systemName: "clock.badge.exclamationmark")
                        .help(loc("Estimated")).accessibilityLabel(loc("Estimated"))
                }
                Spacer(minLength: 0)
                Text(verbatim: item.timecode).monospacedDigit().foregroundStyle(.supportingLabel)
                Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                    .font(.callout).foregroundStyle(.supportingLabel)
                    .frame(width: 16).accessibilityHidden(true)
            }
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(action)
        .accessibilityHint(action)
    }
}
