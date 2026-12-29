import Foundation

/// Presentation mode temporarily hides both sizes of the recording tools.
struct MirrorPresentation {
    enum Tools { case hidden, rail, expanded }
    private(set) var hidesControls = false
    private(set) var fullScreen = false
    private(set) var wantsInspector = false
    // Retain the width during the closing slide, even when closing from the rail.
    private(set) var folded = false
    private var previouslyHidden = false
    var details = false
    var showingCamera = false
    var pinned = false

    var showsTools: Bool { wantsInspector && !hidesControls }
    var showsInspector: Bool { showsTools && !folded }
    var visibleTools: Tools { showsTools ? (folded ? .rail : .expanded) : .hidden }

    mutating func toggleControls() {
        details = false
        hidesControls.toggle()
    }

    mutating func toggleInspector() {
        if showsTools {
            wantsInspector = false
            details = false
        } else {
            showInspector()
        }
    }

    /// Saved files, recording errors and explicit open commands need the full panel.
    mutating func showInspector() {
        wantsInspector = true
        folded = false
        hidesControls = false
        details = false
    }

    mutating func toggleRail() {
        guard showsTools else { return }
        folded.toggle()
        details = false
    }

    /// A narrow window needs the editor's full width only while adjusting
    /// settings. Leave explicit expansion, idle setup and wider windows alone.
    mutating func finishedEditing(in layout: MirrorLayout, hasPicture: Bool) {
        guard showsInspector, hasPicture, layout.overlaysPicture else { return }
        toggleRail()
    }

    mutating func enterFullScreen() {
        guard !fullScreen else { return }
        previouslyHidden = hidesControls
        fullScreen = true
        details = false
        hidesControls = true
    }

    mutating func exitFullScreen() {
        guard fullScreen else { return }
        fullScreen = false
        details = false
        hidesControls = previouslyHidden
    }

    mutating func toggleDetails() {
        hidesControls = false
        details.toggle()
    }
}

/// Live video and the inspector occupy disjoint regions, even at minimum width.
/// Keep the editor at its expanded width while clipping it during a fold.
struct MirrorLayout {
    static let minimumWidth: CGFloat = 480
    static let inset: CGFloat = 12
    static let railWidth: CGFloat = 56
    let editorWidth: CGFloat
    let inspectorWidth: CGFloat
    let overlaysPicture: Bool

    init(width: CGFloat, folded: Bool = false) {
        editorWidth = min(368, max(328, (width / 3).rounded()))
        inspectorWidth = folded ? Self.railWidth : editorWidth
        overlaysPicture = !folded && width < Self.minimumWidth + inspectorWidth + Self.inset * 2
    }

    var pictureInset: CGFloat { pictureInset(hasPicture: false) }

    func pictureInset(hasPicture: Bool) -> CGFloat {
        if overlaysPicture { return hasPicture ? inspectorWidth : 0 }
        return inspectorWidth + Self.inset * 2
    }
}
