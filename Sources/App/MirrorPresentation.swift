import Foundation

/// Hiding the controls temporarily hides the inspector. Its visibility preference
/// survives presentation mode and transitions into and out of a full-screen Space.
struct MirrorPresentation {
    private(set) var hidesControls = false
    private(set) var fullScreen = false
    private(set) var wantsInspector = false
    private var previouslyHidden = false
    var details = false
    var showingCamera = false
    var pinned = false

    var showsInspector: Bool { wantsInspector && !hidesControls }

    mutating func toggleControls() {
        details = false
        hidesControls.toggle()
    }

    mutating func toggleInspector() {
        wantsInspector = !showsInspector
        hidesControls = false
        details = false
    }

    mutating func toggleDetails() {
        hidesControls = false
        details.toggle()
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
}

/// Keep at least the window's normal minimum width for the picture. In a
/// narrower window, float the inspector over it instead of squeezing the image.
struct MirrorLayout {
    static let minimumWidth: CGFloat = 480
    static let inset: CGFloat = 12
    let inspectorWidth: CGFloat
    let overlaysPicture: Bool

    init(width: CGFloat) {
        inspectorWidth = min(368, max(328, (width / 3).rounded()))
        overlaysPicture = width < Self.minimumWidth + inspectorWidth + Self.inset * 2
    }

    var pictureInset: CGFloat { overlaysPicture ? 0 : inspectorWidth + Self.inset * 2 }
}
