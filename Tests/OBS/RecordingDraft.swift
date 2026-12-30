import Foundation

/// Legacy controller fixture. The app has no OBS connection editor.
struct RecordingDraft {
    var port = String(OBSSettings.defaultPort)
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

@main enum RecordingDraftTests {
    static func main() {
        var draft = RecordingDraft()
        precondition(draft.validPort == 4455 && draft.microphone.validOffset == nil)
        for port in ["", "-1", "0", "65536", "1.5", "port", String(repeating: "9", count: 50)] {
            draft.port = port
            precondition(draft.validPort == nil)
        }
        for port in [1, 4455, 65535] {
            draft.port = String(port)
            precondition(draft.validPort == port)
        }
        for offset in ["", "-", "2.5", "-951", "20001", "NaN"] {
            draft.microphone.offset = offset
            precondition(draft.microphone.validOffset == nil)
        }
        for offset in [-950, -1, 0, 20000] {
            draft.microphone.offset = String(offset)
            precondition(draft.microphone.validOffset == offset)
        }

        let a = UUID(), b = UUID()
        draft.microphone.updateOffset(input: a, milliseconds: -20)
        precondition(draft.microphone.validOffset == -20)
        draft.microphone.expanded = true
        draft.iPad.updateOffset(input: UUID(), milliseconds: -180)
        draft.microphone.offset = "83"
        draft.microphone.updateOffset(input: a, milliseconds: -20)
        precondition(draft.microphone.validOffset == 83 && draft.microphone.expanded)
        draft.microphone.updateOffset(input: a, milliseconds: -21)
        precondition(draft.microphone.validOffset == 83)
        draft.microphone.updateOffset(input: a, milliseconds: 83)
        draft.microphone.updateOffset(input: a, milliseconds: 80)
        precondition(draft.microphone.validOffset == 80)
        draft.microphone.updateOffset(input: b, milliseconds: -20)
        precondition(draft.microphone.validOffset == -20)
        precondition(!draft.microphone.expanded && draft.iPad.validOffset == -180)
        draft.microphone.updateOffset(input: b, milliseconds: nil)
        precondition(draft.microphone.validOffset == nil && draft.microphone.offset.isEmpty)
        draft.microphone.updateOffset(input: b, milliseconds: 0)
        precondition(draft.microphone.validOffset == 0 && draft.iPad.validOffset == -180)
    }
}
