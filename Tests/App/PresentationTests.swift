import Foundation

@main struct PresentationTests {
    static func main() {
        checkLayout()
        checkControls()
        checkRail()
        for width: CGFloat in [480, 831, 832, 910, 1_920] {
            for live in [false, true] {
                var presentation = MirrorPresentation()
                let layout = MirrorLayout(width: width)
                presentation.showInspector()
                presentation.finishedEditing(in: layout, hasPicture: live)
                precondition(presentation.folded == (live && width < 832))
                if presentation.folded { presentation.toggleRail() }
                precondition(presentation.showsInspector)
                presentation.toggleInspector()
                presentation.finishedEditing(in: layout, hasPicture: live)
                precondition(!presentation.showsTools)
            }
        }
        checkRecordingDraft()
        print("Inspector and rail layout, presentation mode, recording drafts and input validation passed.")
    }

    static func checkLayout() {
        var previousInset: CGFloat = 0
        for width in 480...5120 {
            let layout = MirrorLayout(width: CGFloat(width))
            let rail = MirrorLayout(width: CGFloat(width), folded: true)
            precondition((328...368).contains(layout.editorWidth))
            precondition(rail.editorWidth == layout.editorWidth)
            precondition(layout.inspectorWidth == layout.editorWidth)
            precondition(!rail.overlaysPicture && rail.inspectorWidth == 56)
            precondition(rail.pictureInset == 80 && CGFloat(width) - rail.pictureInset >= 400)
            precondition(layout.inspectorWidth + MirrorLayout.inset * 2 <= CGFloat(width))
            precondition(layout.pictureInset >= previousInset)
            let liveInset = layout.pictureInset(hasPicture: true)
            precondition(liveInset >= layout.inspectorWidth && CGFloat(width) - liveInset >= 152)
            if layout.overlaysPicture {
                precondition(layout.pictureInset == 0)
            } else {
                precondition(CGFloat(width) - layout.pictureInset >= MirrorLayout.minimumWidth)
                precondition(layout.pictureInset == layout.inspectorWidth + 2 * MirrorLayout.inset)
            }
            previousInset = layout.pictureInset
        }
        precondition(MirrorLayout(width: 480).overlaysPicture)
        precondition(MirrorLayout(width: 831).overlaysPicture)
        precondition(MirrorLayout(width: 832).pictureInset == 352)
        precondition(MirrorLayout(width: 1060).pictureInset == 377)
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

    static func checkRail() {
        var state = MirrorPresentation()
        state.toggleRail()
        precondition(!state.showsTools)
        state.toggleInspector()
        state.toggleDetails()
        state.toggleRail()
        precondition(state.showsTools && !state.showsInspector && !state.details)
        state.toggleControls()
        precondition(!state.showsTools)
        state.toggleControls()
        precondition(state.visibleTools == .rail)
        state.enterFullScreen()
        precondition(!state.showsTools)
        state.exitFullScreen()
        precondition(state.visibleTools == .rail)
        state.toggleRail()
        precondition(state.showsInspector)
        state.toggleRail()
        state.toggleInspector()
        precondition(!state.showsTools)
        state.toggleInspector()
        precondition(state.showsInspector)
        state.toggleRail()
        state.showInspector()
        precondition(state.showsInspector)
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
