import Foundation

/// Session-only edits live outside the inspector so it can leave the view
/// hierarchy completely when the user hides it. Nothing here is persisted.
struct RecordingDraft {
    var port = String(OBSSettings.defaultPort)
    var password = ""
    var checks = Set<Int>()
    var checklistExpanded = true
    var microphone = SyncDraft()
    var iPad = SyncDraft()

    var validPort: Int? {
        guard let value = Int(port), OBSSettings.ports.contains(value) else { return nil }
        return value
    }
}

struct SyncDraft {
    var expanded = false
    var offset = ""
    private var source: UUID?
    private var reportedOffset: Int?

    var validOffset: Int? {
        guard let value = Int(offset), OBSSettings.offsets.contains(value) else { return nil }
        return value
    }

    // Reopening the inspector shouldn't overwrite a pending edit, but a new
    // source must never inherit another input's offset.
    mutating func updateOffset(input: UUID, milliseconds: Int?) {
        guard source != input || reportedOffset != milliseconds else { return }
        let switched = source != input
        if switched { expanded = false }
        // A readback from OBS may differ from the pending edit. Leave the
        // proposed value in place so the user can correct or retry it.
        if switched || milliseconds == nil || reportedOffset == nil || validOffset == reportedOffset {
            offset = milliseconds.map(String.init) ?? ""
        }
        source = input
        reportedOffset = milliseconds
    }
}
