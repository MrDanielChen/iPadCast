import CoreMediaIO
import Foundation
import IOKit.audio
import Security

final class CameraProvider: NSObject, CMIOExtensionProviderSource {
    private(set) var provider: CMIOExtensionProvider!
    private let camera: CameraDevice


    init(camera: CameraDevice) throws {
        self.camera = camera
        super.init()
        // Stream callbacks, the frame clock and accepted consume completions
        // all serialize here, including when the app disappears mid-request.
        provider = CMIOExtensionProvider(source: self, clientQueue: .main)
        try provider.addDevice(camera.device)
    }

    func connect(to client: CMIOExtensionClient) throws {}
    func disconnect(from client: CMIOExtensionClient) {
        if camera.producer?.clientID == client.clientID { camera.stopProducer() }
    }

    let availableProperties: Set<CMIOExtensionProperty> = [.providerManufacturer]
    func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionProviderProperties {
        let result = CMIOExtensionProviderProperties(dictionary: [:])
        if properties.contains(.providerManufacturer) { result.manufacturer = "iPadCast" }
        return result
    }
    func setProviderProperties(_ providerProperties: CMIOExtensionProviderProperties) throws {}
}

final class CameraDevice: NSObject, CMIOExtensionDeviceSource {
    private(set) var device: CMIOExtensionDevice!
    private var source: CameraStream!
    private var sink: CameraStream!
    private let relay: CameraRelay
    private var clock: DispatchSourceTimer?
    private var readers = 0
    private(set) var producer: CMIOExtensionClient?
    private var writing = false
    private var pending = false

    init(relay: CameraRelay) throws {
        self.relay = relay
        super.init()
        device = CMIOExtensionDevice(localizedName: CameraVideo.name, deviceID: CameraVideo.deviceID,
                                     legacyDeviceID: nil, source: self)
        let format = CMIOExtensionStreamFormat(formatDescription: relay.format, maxFrameDuration: CameraVideo.duration,
                                              minFrameDuration: CameraVideo.duration, validFrameDurations: nil)
        source = CameraStream(camera: self, direction: .source, format: format)
        sink = CameraStream(camera: self, direction: .sink, format: format)
        try device.addStream(source.stream)
        try device.addStream(sink.stream)
    }

    let availableProperties: Set<CMIOExtensionProperty> = [.deviceTransportType, .deviceModel]
    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionDeviceProperties {
        let result = CMIOExtensionDeviceProperties(dictionary: [:])
        if properties.contains(.deviceTransportType) { result.transportType = kIOAudioDeviceTransportTypeVirtual }
        if properties.contains(.deviceModel) { result.model = CameraVideo.name }
        return result
    }
    func setDeviceProperties(_ deviceProperties: CMIOExtensionDeviceProperties) throws {}

    func authorizeProducer(_ client: CMIOExtensionClient) -> Bool {
        if let producer { return producer.clientID == client.clientID }
        // CMIO can report an unknown signingID. Verify the running writer's
        // signature against the team and host ID in our own signed bundle.
        guard client.pid > 0, let identifier = Bundle.main.bundleIdentifier, identifier.hasSuffix(".Camera"),
              let info = Bundle.main.infoDictionary?["CMIOExtension"] as? [String: String],
              let service = info["CMIOExtensionMachServiceName"], let team = service.split(separator: ".").first
        else { return false }
        let host = identifier.dropLast(".Camera".count)
        let rule = "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(host)\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return false }
        let attributes: [String: Any] = [kSecGuestAttributePid as String: client.pid,
                                          kSecGuestAttributeDynamicCode as String: true]
        var guest: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &guest) == errSecSuccess,
              let guest, SecCodeCheckValidity(guest, [], requirement) == errSecSuccess else { return false }
        producer = client
        return true
    }

    func start(_ direction: CMIOExtensionStream.Direction) throws {
        if direction == .sink {
            guard producer != nil else { throw CocoaError(.userCancelled) }
            writing = true
        } else {
            readers += 1
        }
        guard clock == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: CameraVideo.interval, leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in self?.tick() }
        clock = timer
        timer.resume()
    }

    func stopProducer() {
        producer = nil
        writing = false
        pending = false
        relay.reset()
        cancelIfIdle()
    }

    func stopReader() {
        readers = max(0, readers - 1)
        cancelIfIdle()
    }

    private func cancelIfIdle() {
        if readers == 0 && !writing {
            clock?.cancel()
            clock = nil
        }
    }

    private func nanos(_ time: CMTime) -> UInt64 {
        UInt64(CMTimeConvertScale(time, timescale: 1_000_000_000, method: .default).value)
    }

    private func tick() {
        // Drain the sink even before the first viewer joins the call.
        if writing, !pending, let producer {
            pending = true
            let token = relay.generation
            sink.stream.consumeSampleBuffer(from: producer) { [weak self] sample, sequence, _, _, error in
                DispatchQueue.main.async {
                    guard let self, token == self.relay.generation else { return }
                    self.pending = false
                    guard let sample, error == nil else { return }
                    let now = CMClockGetTime(CMClockGetHostTimeClock())
                    self.relay.receive(sample, generation: token, at: now)
                    self.sink.stream.notifyScheduledOutputChanged(
                        CMIOExtensionScheduledOutput(sequenceNumber: sequence, hostTimeInNanoseconds: self.nanos(now)))
                }
            }
        }
        guard readers > 0 else { return }
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        if let sample = relay.sample(at: now) {
            source.stream.send(sample, discontinuity: [], hostTimeInNanoseconds: nanos(now))
        }
    }
}

private final class CameraStream: NSObject, CMIOExtensionStreamSource {
    private(set) var stream: CMIOExtensionStream!
    private unowned let camera: CameraDevice
    private let sink: Bool
    let formats: [CMIOExtensionStreamFormat]

    init(camera: CameraDevice, direction: CMIOExtensionStream.Direction, format: CMIOExtensionStreamFormat) {
        self.camera = camera
        formats = [format]
        sink = direction == .sink
        super.init()
        let id = sink ? "EAA9ACB1-FCCD-4674-8C2F-2D519F0025AD" : "DC4418CF-78CF-4649-ACB2-5ABA633DEFBB"
        stream = CMIOExtensionStream(localizedName: sink ? "iPadCast Input" : CameraVideo.name,
            streamID: UUID(uuidString: id)!, direction: direction, clockType: .hostTime, source: self)
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        var result: Set<CMIOExtensionProperty> = [.streamActiveFormatIndex, .streamFrameDuration]
        if sink { result.formUnion([.streamSinkBufferQueueSize, .streamSinkBuffersRequiredForStartup]) }
        return result
    }

    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let result = CMIOExtensionStreamProperties(dictionary: [:])
        if properties.contains(.streamActiveFormatIndex) { result.activeFormatIndex = 0 }
        if properties.contains(.streamFrameDuration) { result.frameDuration = CameraVideo.duration }
        if sink && properties.contains(.streamSinkBufferQueueSize) { result.sinkBufferQueueSize = 3 }
        if sink && properties.contains(.streamSinkBuffersRequiredForStartup) { result.sinkBuffersRequiredForStartup = 1 }
        return result
    }

    func setStreamProperties(_ streamProperties: CMIOExtensionStreamProperties) throws {}
    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool { !sink || camera.authorizeProducer(client) }
    func startStream() throws { try camera.start(stream.direction) }
    func stopStream() throws {
        if sink { camera.stopProducer() } else { camera.stopReader() }
    }
}
