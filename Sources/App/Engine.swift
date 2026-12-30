import Foundation
import SwiftUI

// The worker owns this object through the entire lifetime of the C receiver,
// including stop(). Network callbacks never synchronously call the UI thread.
private final class Stream: @unchecked Sendable {
    let video: UnsafeMutableRawPointer
    let audio: CastAudio
    let report: (Int32, String) -> Void
    let usb: Bool
    private let lock = NSLock()
    private var bytes = 0
    private var codec = ""
    init(video: UnsafeMutableRawPointer, audio: CastAudio, usb: Bool, report: @escaping (Int32, String) -> Void) {
        self.usb = usb
        self.video = video
        self.audio = audio
        self.report = report
    }
    func accept(_ data: UnsafePointer<UInt8>, _ n: Int, _ hevc: Bool) {
        lock.withLock {
            bytes += n
            codec = hevc ? "HEVC" : "H.264"
        }
        LCVideoPush(video, data, n, hevc)
    }
    func sample() -> (Int, String) {
        lock.withLock {
            defer { bytes = 0 }
            return (bytes, codec)
        }
    }
}

private final class Worker: @unchecked Sendable {
    let queue = DispatchQueue(label: "iPadCast.receiver", qos: .userInitiated)
    var current: Stream?
    var timer: DispatchSourceTimer?
    func close() {
        timer?.cancel()
        timer = nil
        if current != nil { lc_receiver_stop() }
        current?.audio.reset()
        current = nil
    }
    func start(_ stream: Stream, options: Options, on link: Link, name: String) {
        current = stream
        do {
            let store = PairingStore.shared
            let address = try store.prepare()
            address.withUnsafeBytes { bytes in
                lc_receiver_identity(bytes.bindMemory(to: UInt8.self).baseAddress, store.key.path,
                    { key in
                        guard let key else { return }
                        do { try PairingStore.shared.register(String(cString: key)) }
                        catch { DispatchQueue.main.async { NotificationCenter.default.post(name: .pairingSaveFailed, object: nil) } }
                    }, { key in
                        guard let key else { return 0 }
                        return PairingStore.shared.trusted(String(cString: key)) ? 1 : 0
                    })
            }
        } catch {
            current = nil
            stream.report(Int32(LC_ERROR), "Could not save this Mac’s pairing identity.")
            return
        }
        lc_receiver_set_audio { ctx, data, length, ct, time in
            guard let ctx else { return }
            let source = Unmanaged<Stream>.fromOpaque(ctx).takeUnretainedValue()
            guard let data else {
                source.audio.reset()
                return
            }
            let start = RecordingFeed.presentation(usb: source.usb, codec: Int(ct), at: ProcessInfo.processInfo.systemUptime)
            source.audio.push(data, length: Int(length), ct: Int(ct), timestamp: time, presentation: start)
        }
        let code = lc_receiver_start(name, options.size.width, options.size.rawValue, options.fps, options.hevc ? 1 : 0, {
            ctx, data, length, hevc in
            guard let ctx, let data, length > 0 else { return }
            Unmanaged<Stream>.fromOpaque(ctx).takeUnretainedValue().accept(data, Int(length), hevc != 0)
        }, { ctx, event, message in
            guard let ctx else { return }
            Unmanaged<Stream>.fromOpaque(ctx).takeUnretainedValue().report(event, message.map(String.init(cString:)) ?? "")
        }, Unmanaged.passUnretained(stream).toOpaque(), link.index, link.wifi ? 1 : 0)
        if code != 0 { current = nil }
    }
    func chart(_ stream: Stream, options: Options) {
        // Keep the 60 Hz test generator independent of coalesced UI timers.
        // Mirroring continues to use the sender's own frames.
        let fast = options.fps == 60
        let clock = DispatchSource.makeTimerSource(flags: fast ? .strict : [], queue: queue)
        // One distinct position per generated image, at the selected rate.
        // Dispatch wake-up jitter must not round adjacent ticks to the same index.
        var index: UInt64 = 0
        clock.schedule(deadline: .now(), repeating: 1.0 / Double(options.fps),
                       leeway: fast ? .microseconds(250) : .milliseconds(1))
        clock.setEventHandler {
            LCVideoTest(stream.video, options.size.width, options.size.rawValue, index)
            index &+= 1
        }
        timer = clock
        clock.resume()
    }
}

@MainActor
final class Engine: ObservableObject {
    let mirror: MirrorLayer
    let audio: CastAudio
    lazy var camera = VirtualCamera(frames: mirror.cameraFrames)
    var canSharePicture: Bool {
        metrics.frames > 0 && (testing || (active && ready && pin.isEmpty && status != .paused))
    }

    init(feed: RecordingFeed) {
        mirror = MirrorLayer(feed: feed)
        audio = CastAudio(feed: feed)
    }

    @Published private(set) var name = macName()
    @Published private(set) var options = Options.load()
    @Published private(set) var link: Link?
    @Published private(set) var status = ReceiverStatus.starting
    @Published private(set) var pin = ""
    @Published private(set) var pairingWait = 0
    @Published private(set) var metrics = Metrics()
    @Published private(set) var testing = false
    @Published private(set) var enabled = true
    @Published private(set) var ready = false
    @Published private(set) var active = false
    @Published private(set) var fallback = false
    @Published var muted = false { didSet { audio.muted = muted } }
    private var timer: Timer?
    private let worker = Worker()
    private var video: UnsafeMutableRawPointer?
    private var stream: Stream?
    private var generation = 0
    private var links: [Link] = []
    private var scanning = false
    private var started = false
    private var retry: TimeInterval?
    private var clearPin: TimeInterval?
    private var waitEnds: TimeInterval = 0
    private var lastTick: TimeInterval = 0
    private var lastFrame: TimeInterval = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var videoAvailable: Bool { video != nil }
    var canShowTestCard: Bool { videoAvailable && !active && pin.isEmpty }

    func launch() {
        guard !started else { return }
        started = true
        video = LCVideoCreate("iPadCast", { ctx, image in
            guard let ctx else { return }
            Unmanaged<MirrorLayer>.fromOpaque(ctx).takeUnretainedValue().show(image)
        }, Unmanaged.passUnretained(mirror).toOpaque())
        guard video != nil else {
            status = .message("Metal or Syphon could not start")
            enabled = false
            return
        }
        let args = CommandLine.arguments
        if args.contains("--test-card") { testing = true }
        if args.contains("--idle") { enabled = false }
        // Stay in the starting state until discovery finishes. An empty list
        // before the first scan doesn't mean the Mac is offline.
        if testing || !enabled { restart() }
        else { name = displayName(options.customName) }
        let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(clock, forMode: .common)
        timer = clock
        scan()
    }

    func apply(_ next: Options) {
        guard options != next else { return }
        options = next
        next.save()
        restart()
    }
    func toggle() {
        enabled.toggle()
        testing = false
        fallback = false
        restart()
    }
    func toggleTest() {
        testing.toggle()
        fallback = false
        restart()
    }
    private func scan() {
        guard !scanning, enabled, !testing else { return }
        scanning = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = Link.scan()
            DispatchQueue.main.async {
                guard let self else { return }
                self.scanning = false
                self.links = found
                guard self.enabled, !self.testing else { return }
                let next = self.options.policy.choose(found, current: self.link, streaming: self.active || !self.pin.isEmpty)
                if self.stream == nil || next != self.link || (self.retry.map { self.now >= $0 } ?? false) {
                    self.restart(to: next)
                }
            }
        }
    }
    func restart() {
        restart(to: enabled && !testing ? options.policy.choose(links) : nil)
    }
    private func restart(to next: Link?) {
        guard let video else { return }
        camera.sourceEnded()
        generation += 1
        let token = generation
        if link?.wifi == false && next?.wifi != false && options.policy == .auto && enabled && !testing { fallback = true }
        if next?.wifi == false || options.policy != .auto { fallback = false }
        name = displayName(options.customName)
        link = next
        ready = false
        active = false
        metrics = Metrics()
        pin = ""
        retry = nil
        clearPin = nil
        lastTick = now
        lastFrame = now
        if testing { status = .message("Test card") }
        else if !enabled { status = .message("Receiver off") }
        else if next == nil {
            switch options.policy {
            case .usb: status = .message("Connect your iPad by USB")
            case .wifi: status = .message("Connect this Mac to Wi-Fi")
            case .auto: status = .message("Connect by USB or Wi-Fi")
            }
        } else {
            status = .starting
        }
        let source = Stream(video: video, audio: audio, usb: next?.wifi == false) { [weak self] code, message in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                self.event(code, message)
            }
        }
        stream = source
        worker.queue.async { [worker, testing, options, mirror, name] in
            worker.close()
            LCVideoReset(source.video)
            mirror.clear()
            if testing { worker.chart(source, options: options) }
            else if let next { worker.start(source, options: options, on: next, name: name) }
        }
    }

    private func event(_ code: Int32, _ message: String) {
        switch Int(code) {
        case LC_NAME:
            name = message
        case LC_READY:
            ready = true
            status = .message("Ready to mirror")
        case LC_CONNECTED:
            active = true
            pin = ""
            status = .receiving
            fallback = false
            lastFrame = now
        case LC_DISCONNECTED:
            camera.sourceEnded()
            active = false
            pin = ""
            status = .message("Waiting for iPad")
            metrics = Metrics()
            if let stream {
                worker.queue.async { [mirror] in
                    stream.audio.reset()
                    LCVideoReset(stream.video)
                    mirror.clear()
                }
            }
        case LC_PIN:
            camera.sourceEnded()
            pin = message
            clearPin = now + TimeInterval(LC_PIN_SECONDS)
            status = .message("Enter this code on your iPad")
        case LC_PIN_WAIT:
            // Too many wrong codes. The last one no longer works.
            if !pin.isEmpty {
                pin = ""
                status = .message("Ready to mirror")
            }
            pairingWait = Int(message) ?? 0
            waitEnds = now + TimeInterval(pairingWait)
        case LC_ERROR:
            camera.sourceEnded()
            ready = false
            pin = ""
            status = .message(message)
            retry = now + 6
        case LC_PAUSED:
            camera.sourceEnded()
            status = .paused
        case LC_RESUMED:
            status = .receiving
        default: break
        }
    }

    private func tick() {
        scan()
        if ready { worker.queue.async { lc_receiver_poll() } }
        if let clearPin, now >= clearPin, !pin.isEmpty {
            pin = ""
            status = .message("Ready to mirror")
        }
        if pairingWait > 0 { pairingWait = max(0, Int((waitEnds - now).rounded(.up))) }
        guard let stream, let video, testing || ready else { return }
        let stats = LCVideoGetStats(video)
        let interval = max(now - lastTick, 0.001)
        let (bytes, codec) = stream.sample()
        let frames = stats.decoded
        let delta = frames >= metrics.frames ? frames - metrics.frames : frames
        if delta > 0 {
            lastFrame = now
            if !testing && !active { event(Int32(LC_CONNECTED), "") }
        }
        lastTick = now
        metrics = Metrics(pictureSize: frames > 0 ? CGSize(width: Int(stats.width), height: Int(stats.height)) : .zero,
                          codec: testing ? "BGRA" : codec,
                          fps: Double(delta) / interval, mbps: Double(bytes) * 8 / interval / 1e6,
                          drops: stats.dropped, errors: stats.errors, client: stats.hasClients,
                          frames: frames, stale: active && now - lastFrame > 6)
    }

    func shutdown() {
        camera.sourceEnded()
        timer?.invalidate()
        generation += 1
        enabled = false
        worker.queue.sync { worker.close() }
        LCVideoDestroy(video)
        video = nil
        stream = nil
    }
}
