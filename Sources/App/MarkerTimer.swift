import Foundation
import Combine

/// A stopwatch for a take started elsewhere. Only the local CSV is written.
@MainActor final class MarkerTimer: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var paused = false
    @Published private(set) var elapsed = 0.0
    @Published private var log: MarkerLog
    var markers: [RecordingMarker] { log.markers }
    var markerFile: URL? { log.file }
    var writeFailed: Bool { log.writeFailed }

    private let directory: URL
    private let now: () -> TimeInterval
    private var origin = 0.0
    private var ticker: Task<Void, Never>?

    init(directory: URL = RecordingMarker.defaultDirectory,
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        log = MarkerLog(directory: directory)
        self.directory = directory
        self.now = now
    }

    var time: String { RecordingMarker.clock(Int(elapsed)) }

    func start() {
        guard !active, !writeFailed else { return }
        log = MarkerLog(directory: directory)
        elapsed = 0
        active = true
        resume()
    }

    func togglePause() {
        guard active else { return }
        if paused { resume() }
        else {
            freeze()
            paused = true
        }
    }

    private func resume() {
        paused = false
        origin = now() - elapsed
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { break }
                guard let self, self.active, !self.paused, !Task.isCancelled else { break }
                self.elapsed = self.position
            }
        }
    }

    private var position: Double { max(0, now() - origin) }

    private func freeze() {
        if !paused { elapsed = position }
        ticker?.cancel()
        ticker = nil
    }

    func stop() {
        guard active else { return }
        freeze()
        active = false
        paused = false
        if writeFailed { save() }
    }

    func mark(_ kind: MarkerKind) {
        guard active, !paused else { return }
        log.append(kind, seconds: position, source: "Local")
        save()
    }

    func save() { log.save() }

    deinit { ticker?.cancel() }
}
