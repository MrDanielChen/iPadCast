import SwiftUI
import AVFoundation

// A single display layer survives layout, full screen and route changes. The
// SwiftUI view tree never carries individual video frames.
final class MirrorLayer: @unchecked Sendable {
    let layer = AVSampleBufferDisplayLayer()
    let cameraFrames = CameraFrames()
    // During a Spaces transition NSApp.mainWindow can change or be nil.
    @MainActor weak var surface: NSView?
    private var format: CMVideoFormatDescription?
    private let feed: RecordingFeed
    init(feed: RecordingFeed) {
        self.feed = feed
        layer.videoGravity = .resizeAspect
        // Only the image is opaque. MainView supplies the same solid window
        // colour under the aspect-fit margins and around the floating sidebar.
        layer.backgroundColor = NSColor.clear.cgColor
    }

    // Called on the serial video queue.
    func show(_ image: CVPixelBuffer) {
        cameraFrames.set(image)
        feed.show(image)
        let renderer = layer.sampleBufferRenderer
        if renderer.requiresFlushToResumeDecoding || renderer.status == .failed { renderer.flush() }
        guard renderer.isReadyForMoreMediaData else { return }
        if format == nil || !CMVideoFormatDescriptionMatchesImageBuffer(format!, imageBuffer: image) {
            guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: image,
                                                                formatDescriptionOut: &format) == noErr else { return }
        }
        guard let format else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: image, formatDescription: format,
                                                        sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
              let sample else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            attachments.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        renderer.enqueue(sample)
    }
    // Called after LCVideoReset has drained the video queue.
    func clear() {
        cameraFrames.set(nil)
        feed.clear()
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
    }
}

struct MirrorSurface: NSViewRepresentable {
    let mirror: MirrorLayer
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = mirror.layer
        view.wantsLayer = true
        mirror.surface = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
