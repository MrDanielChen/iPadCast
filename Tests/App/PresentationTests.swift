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
                if presentation.folded { presentation.toggleInspector() }
                precondition(presentation.showsInspector)
                presentation.toggleInspector()
                presentation.finishedEditing(in: layout, hasPicture: live)
                precondition(presentation.visibleTools == .rail)
            }
        }
        checkLevel()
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
            precondition(!rail.overlaysPicture && rail.inspectorWidth == 48)
            precondition(rail.editorContentWidth == layout.editorContentWidth)
            precondition(rail.statusEdge == layout.statusEdge)
            precondition(rail.panelLeading == MirrorLayout.panelInset)
            precondition(rail.panelLeading + MirrorLayout.panelRadius == 28)
            precondition(layout.panelLeading == 8)
            precondition(MirrorLayout.railRadius == 28)
            precondition(rail.pictureInset == 85 && rail.pictureInset > 80)
            precondition(rail.pictureInset - (rail.panelLeading + 2 * MirrorLayout.railRadius) >= 8)
            precondition(CGFloat(width) - rail.pictureInset - 8 >= 387)
            for mode in [rail, layout] {
                for active in [false, true] {
                    for full in [false, true] {
                        for focus in [false, true] {
                            let margin = mode.pictureMargin(hasPicture: active, fullscreen: full, focus: focus)
                            precondition(margin == (active && !full && !focus ? 8 : 0))
                        }
                    }
                }
            }
            precondition(layout.inspectorWidth + MirrorLayout.inset * 2 <= CGFloat(width))
            precondition(layout.pictureInset >= previousInset)
            let liveInset = layout.pictureInset(hasPicture: true)
            precondition(liveInset >= layout.inspectorWidth && CGFloat(width) - liveInset - 8 >= 136)
            let panelEnd = layout.overlaysPicture ? layout.inspectorWidth : layout.inspectorWidth + 16
            precondition(liveInset - panelEnd == 8)
            if layout.overlaysPicture {
                precondition(layout.pictureInset == 0)
            } else {
                precondition(CGFloat(width) - layout.pictureInset >= MirrorLayout.minimumWidth)
                precondition(layout.pictureInset == layout.inspectorWidth + 2 * MirrorLayout.inset)
            }
            previousInset = layout.pictureInset
        }
        precondition(MirrorLayout(width: 480).statusEdge == 316)
        precondition(MirrorLayout(width: 910).statusEdge == 328)
        precondition(MirrorLayout(width: 1120).statusEdge == 368)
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
        precondition(state.visibleTools == .rail && state.showsTools)
        state.collapseInspector()
        precondition(state.visibleTools == .rail)
        state.toggleInspector()
        state.toggleDetails()
        state.collapseInspector()
        precondition(state.showsTools && !state.showsInspector && !state.details)
        state.toggleControls()
        precondition(state.visibleTools == .hidden)
        state.toggleControls()
        precondition(state.visibleTools == .rail)
        state.enterFullScreen()
        precondition(!state.showsTools)
        state.exitFullScreen()
        precondition(state.visibleTools == .rail)
        for i in 0..<100 {
            state.toggleInspector()
            precondition(state.visibleTools == (i.isMultiple(of: 2) ? .expanded : .rail))
        }
        state.showInspector()
        precondition(state.showsInspector)
    }

    static func checkLevel() {
        precondition(RailMeterMode.defaultValue == .always)
        for recording in [false, true] {
            precondition(!RailMeterMode.off.isVisible(recording: recording))
            precondition(RailMeterMode.recording.isVisible(recording: recording) == recording)
            precondition(RailMeterMode.always.isVisible(recording: recording))
        }
        precondition(RailLevel.fraction(mic: nil, pad: nil) == 0)
        precondition(RailLevel.fraction(mic: -.infinity, pad: .nan) == 0)
        precondition(RailLevel.fraction(mic: -100, pad: -60) == 0)
        precondition(RailLevel.fraction(mic: -45, pad: -50) == 0.25)
        precondition(RailLevel.fraction(mic: nil, pad: -30) == 0.5)
        precondition(RailLevel.fraction(mic: -50, pad: -15) == 0.75)
        precondition(RailLevel.fraction(mic: 3, pad: nil) == 1)
        precondition(RailLevel.fraction(mic: -5, pad: 0, paused: true) == 0)
        for i in -60..<0 {
            precondition(RailLevel.fraction(mic: Double(i), pad: nil) <
                         RailLevel.fraction(mic: Double(i+1), pad: nil))
        }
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
