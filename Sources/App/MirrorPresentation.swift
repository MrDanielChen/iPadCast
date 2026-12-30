import Foundation

/// Presentation mode temporarily hides both sizes of the recording tools.
struct MirrorPresentation {
    enum Tools { case hidden, rail, expanded }
    private(set) var hidesControls = false
    private(set) var fullScreen = false
    // The ordinary window always has a left column. Focus mode, including
    // full screen, temporarily hides all chrome without losing its width.
    private(set) var folded = true
    private var previouslyHidden = false
    var details = false
    var showingCamera = false
    var pinned = false

    var showsTools: Bool { !hidesControls }
    var showsInspector: Bool { showsTools && !folded }
    var visibleTools: Tools { showsTools ? (folded ? .rail : .expanded) : .hidden }

    mutating func toggleControls() {
        details = false
        hidesControls.toggle()
    }

    mutating func toggleInspector() {
        if showsInspector { collapseInspector() }
        else { showInspector() }
    }

    mutating func collapseInspector() {
        guard showsInspector else { return }
        folded = true
        details = false
    }

    /// Saved files, recording errors and explicit open commands need the full panel.
    mutating func showInspector() {
        folded = false
        hidesControls = false
        details = false
    }

    /// A narrow window needs the editor's full width only while adjusting
    /// settings. Leave explicit expansion, idle setup and wider windows alone.
    mutating func finishedEditing(in layout: MirrorLayout, hasPicture: Bool) {
        guard showsInspector, hasPicture, layout.overlaysPicture else { return }
        collapseInspector()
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
    static let panelInset: CGFloat = 8
    static let innerInset = inset - panelInset
    // A 40 pt control, plus 8 pt clear space on each side.
    static let railRadius: CGFloat = 28
    static let railWidth = 2 * (railRadius - innerInset)
    // Keep the bottom-left contour concentric with the 28 pt window,
    // independent of the space needed to clear the native traffic lights.
    static let panelRadius: CGFloat = 28 - panelInset
    static let trafficClearance: CGFloat = 85
    static let railTop: CGFloat = 56
    var panelLeading: CGFloat { Self.panelInset }
    static let maximumEditorWidth: CGFloat = 368
    let editorWidth: CGFloat
    let inspectorWidth: CGFloat
    let overlaysPicture: Bool
    let compactEditor: Bool

    init(width: CGFloat, folded: Bool = false) {
        editorWidth = min(Self.maximumEditorWidth, max(328, (width / 3).rounded()))
        inspectorWidth = folded ? Self.railWidth : editorWidth
        compactEditor = width < Self.minimumWidth + editorWidth + Self.inset * 2
        overlaysPicture = !folded && compactEditor
    }

    // Expanded tools have narrower side margins over the preview.
    var statusEdge: CGFloat { editorWidth - (compactEditor ? Self.inset : 0) }
    var editorContentWidth: CGFloat { editorWidth - (compactEditor ? Self.panelInset : 0) }

    func pictureMargin(hasPicture: Bool, fullscreen: Bool, focus: Bool) -> CGFloat {
        hasPicture && !fullscreen && !focus ? Self.panelInset : 0
    }

    func pictureInset(hasPicture: Bool) -> CGFloat {
        if overlaysPicture { return hasPicture ? inspectorWidth + Self.panelInset : 0 }
        return max(Self.trafficClearance, inspectorWidth + 2 * Self.inset)
    }
}

/// Peak display only. Monitoring volume does not alter the recorded tracks.
/// A display preference, independent of receiver options and audio capture.
enum RailMeterMode: String {
    case off, recording, always

    static let key = "sidebarVolumeMeter"
    static let defaultValue = Self.always

    func isVisible(recording: Bool) -> Bool {
        self == .always || (self == .recording && recording)
    }
}

enum MeterDisplay {
    static func fraction(_ db: Double?) -> Double {
        guard let db, db.isFinite else { return 0 }
        return min(1, max(0, (db + 60) / 60))
    }

    static func text(_ db: Double) -> String {
        db.isFinite && db > -100 ? String(format: "%.1f dBFS", db) : "−∞ dBFS"
    }
}

/// Keep non-finite readings and silence below the visible water surface.
enum RailLevel {
    static func fraction(mic: Double?, pad: Double?, paused: Bool = false) -> CGFloat {
        guard !paused else { return 0 }
        return CGFloat(max(MeterDisplay.fraction(mic), MeterDisplay.fraction(pad)))
    }
}
