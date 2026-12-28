import SwiftUI

struct RecordingMarkers: View {
    @EnvironmentObject private var loc: Language
    let items: [OBSMarker]
    let file: URL?
    let active: Bool
    let paused: Bool
    let mark: (OBSMarkKind) -> Void
    var chapterAccepted = false
    @State private var copied: UUID?
    @State private var hovered: UUID?
    @State private var showHistory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(loc("Markers")).sectionHeading()
                if !items.isEmpty {
                    Text(verbatim: String(items.count))
                        .font(.callout.monospacedDigit()).foregroundStyle(.supportingLabel)
                        .padding(.horizontal, 6)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .contentTransition(.numericText()).smoothChange(items.count)
                }
                if chapterAccepted {
                    Image(systemName: "checkmark.circle")
                        .help(loc("OBS accepted the chapter"))
                        .accessibilityLabel(loc("OBS accepted the chapter"))
                }
                Spacer(minLength: 4)
                if let file {
                    SymbolButton(loc("Show CSV"), "folder", hint: loc("Markers are saved to a CSV file.")) {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    }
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
            if let latest = items.last {
                markerRow(latest)
            }
            if items.count > 1 {
                DisclosureGroup(isExpanded: $showHistory) {
                    VStack(spacing: 0) {
                        ForEach(items.dropLast().suffix(7).reversed()) { item in
                            markerRow(item)
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text(loc("Recent Markers")).fontWeight(.semibold)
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
            Text(name).fontWeight(.medium)
                .frame(maxWidth: .infinity, minHeight: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .help(name + "  ⌥⌘" + key)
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
            .padding(.horizontal, 4)
            .frame(minHeight: 28)
            .background(hovered == item.id ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = item.id }
            else if hovered == item.id { hovered = nil }
        }
        .help(action)
        .accessibilityHint(action)
    }
}
