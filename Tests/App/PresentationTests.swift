import Foundation

@main struct PresentationTests {
    static func main() {
        checkLayout()
        checkControls()
        checkRecordingDraft()
        print("Inspector layout, presentation mode, recording drafts and input validation passed.")
    }

    static func checkLayout() {
        var previousInset: CGFloat = 0
        for width in 480...5120 {
            let layout = MirrorLayout(width: CGFloat(width))
            precondition((328...368).contains(layout.inspectorWidth))
            precondition(layout.inspectorWidth + MirrorLayout.inset * 2 <= CGFloat(width))
            precondition(layout.pictureInset >= previousInset)
            if layout.overlaysPicture {
                precondition(layout.pictureInset == 0)
            } else {
                precondition(CGFloat(width) - layout.pictureInset >= MirrorLayout.minimumWidth)
                precondition(layout.pictureInset == layout.inspectorWidth + 2 * MirrorLayout.inset)
            }
            previousInset = layout.pictureInset
        }
        precondition(MirrorLayout(width: 480).overlaysPicture)
        precondition(!MirrorLayout(width: 1060).overlaysPicture)
    }

    static func checkControls() {
        for hidden in [false, true] {
            for inspector in [false, true] {
                var state = MirrorPresentation()
                if inspector { state.toggleInspector() }
                if hidden { state.toggleControls() }
                state.pinned = true
                state.enterFullScreen()
                state.enterFullScreen()
                precondition(state.fullScreen && state.hidesControls && !state.showsInspector)
                state.toggleControls()
                precondition(state.showsInspector == inspector)
                state.exitFullScreen()
                state.exitFullScreen()
                precondition(!state.fullScreen && state.hidesControls == hidden)
                precondition(state.showsInspector == (inspector && !hidden))
                precondition(state.pinned)
            }
        }

        var state = MirrorPresentation()
        state.toggleInspector()
        state.toggleControls()
        // The menu command must reveal an inspector hidden with the toolbar.
        state.toggleInspector()
        precondition(state.showsInspector && !state.hidesControls)
        state.toggleDetails()
        precondition(state.details)
        state.toggleControls()
        precondition(!state.details && state.hidesControls)
        state.toggleDetails()
        precondition(state.details && !state.hidesControls)
        state.enterFullScreen()
        precondition(!state.details)
    }

    static func checkRecordingDraft() {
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
        draft.checks = [0, 3]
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
        precondition(draft.microphone.validOffset == 0 && draft.checks == [0, 3])
    }
}
