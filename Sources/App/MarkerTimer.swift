import Foundation
import Combine

/// A stopwatch for a take started elsewhere. Only the local CSV is written.
@MainActor final class MarkerTimer: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var paused = false
    @Published private(set) var elapsed = 0.0
    @Published private(set) var markers: [OBSMarker] = []
    @Published private(set) var markerFile: URL?
    @Published private(set) var writeFailed = false

    private let directory: URL
    private let now: () -> TimeInterval
    private var origin = 0.0
    private var examples = 0
    private var ticker: Task<Void, Never>?

    init(directory: URL = OBSMarker.defaultDirectory,
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.directory = directory
        self.now = now
    }

    var time: String {
        let seconds = Int(elapsed)
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    func start() {
        guard !active, !writeFailed else { return }
        markers = []
        markerFile = nil
        examples = 0
        elapsed = 0
        active = true
        resume()
    }

    func togglePause() {
        guard active else { return }
        if paused { resume() }
        else { freeze(); paused = true }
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

    func mark(_ kind: OBSMarkKind) {
        guard active, !paused else { return }
        let title: String
        switch kind {
        case .example: examples += 1; title = "Example \(examples)"
        case .retake: title = "Retake"
        case .mistake: title = "Slip"
        }
        markers.append(OBSMarker(title: title, seconds: position, source: "Local"))
        save()
    }

    func save() {
        guard !markers.isEmpty else { return }
        do {
            markerFile = try OBSMarker.save(markers, in: directory, file: markerFile)
            writeFailed = false
        } catch { writeFailed = true }
    }

    deinit { ticker?.cancel() }
}
