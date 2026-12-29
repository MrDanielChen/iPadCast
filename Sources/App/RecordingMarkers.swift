import SwiftUI

extension OBSMarkKind {
    var symbol: String {
        switch self {
        case .example: return "bookmark"
        case .retake: return "arrow.counterclockwise"
        case .mistake: return "text.bubble"
        }
    }
}

/// One fixed row. No button moves when a timecode arrives or a take pauses.
struct TakeActions: View {
    @EnvironmentObject private var loc: Language
    let paused: Bool
    var pausing = false
    var timerOnly = false
    let toggle: () -> Void
    let stop: () -> Void
    let mark: (OBSMarkKind) -> Void

    var body: some View {
        HStack(spacing: 10) {
            TransportButton(title: paused ? loc("Resume") : loc("Pause"),
                            symbol: paused ? "play.fill" : "pause.fill",
                            shortcut: timerOnly ? "" : "⌥⌘P", action: toggle)
                .disabled(pausing)
            TransportButton(title: timerOnly ? loc("Stop Timer") : loc("Stop and save"),
                            symbol: "stop.fill", shortcut: timerOnly ? "" : "⇧⌘S", action: stop)
            Divider().frame(height: 22).padding(.horizontal, 4)
            Group {
                marker(loc("Mark Example"), "1", .example)
                marker(loc("Mark Retake"), "2", .retake)
                marker(loc("Mark Slip"), "3", .mistake)
            }.disabled(paused || pausing)
        }
        .frame(maxWidth: .infinity)
    }

    private func marker(_ name: String, _ key: String, _ kind: OBSMarkKind) -> some View {
        TransportButton(title: name, symbol: kind.symbol, shortcut: "⌥⌘" + key) { mark(kind) }
    }
}

struct RecordingMarkers: View {
    @EnvironmentObject private var loc: Language
    let items: [OBSMarker]
    let file: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied: UUID?
    @State private var showHistory = false

    var body: some View {
        if let latest = items.last {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if items.count > 1 {
                        Button { showHistory.toggle() } label: {
                            HStack(spacing: 4) {
                                count
                                Image(systemName: showHistory ? "chevron.up" : "chevron.down")
                                    .font(.caption.weight(.medium))
                            }.frame(minHeight: 28)
                        }
                        .liquidButton(compact: true, bare: true)
                        .help(loc("Recent Markers"))
                        .accessibilityLabel(loc("Recent Markers"))
                        .accessibilityValue(String(items.count))
                        .accessibilityAddTraits(showHistory ? .isSelected : [])
                    } else { count }
                    markerRow(latest)
                    if let file {
                        SymbolButton(loc("Show CSV"), "folder", hint: loc("Markers are saved to a CSV file.")) {
                            NSWorkspace.shared.activateFileViewerSelecting([file])
                        }
                    }
                }
                if showHistory && items.count > 1 {
                    ForEach(items.dropLast().suffix(7).reversed()) { item in
                        markerRow(item)
                    }
                }
            }
            .task(id: copied) {
                guard copied != nil else { return }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { copied = nil }
            }
        }
    }

    private var count: some View {
        Text(verbatim: String(items.count)).markerCount().smoothChange(items.count)
            .accessibilityLabel(loc("Markers")).accessibilityValue(String(items.count))
            .help(loc("Markers"))
    }

    private func markerRow(_ item: OBSMarker) -> some View {
        let didCopy = copied == item.id
        let action = didCopy ? loc("Timecode Copied") : loc("Copy Timecode")
        let kind: OBSMarkKind = item.title == "Slip" ? .mistake : item.title == "Retake" ? .retake : .example
        return Button {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            if pasteboard.setString(item.timecode, forType: .string) { copied = item.id }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: kind.symbol).frame(width: 16)
                Text(verbatim: item.timecode).monospacedDigit().foregroundStyle(.supportingLabel)
                Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(didCopy ? AnyShapeStyle(.tint) : AnyShapeStyle(.supportingLabel))
                    .frame(width: 16)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: didCopy)
            }
            .frame(maxWidth: .infinity, minHeight: 28)
            .contentShape(Rectangle())
        }
        .liquidButton(compact: true, bare: true, radius: 9)
        .help(loc(item.title) + " · " + action)
        .accessibilityLabel(loc(item.title))
        .accessibilityValue(item.timecode)
        .accessibilityHint(action)
    }
}
