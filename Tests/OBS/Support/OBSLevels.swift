// OBS sends magnitude, post-fader peak and pre-fader peak per channel.
extension SoundLevel {
    init?(_ channels: [[Double]]) {
        func maximum(_ index: Int) -> Double? {
            channels.compactMap { channel -> Double? in
                guard channel.indices.contains(index), channel[index].isFinite, channel[index] >= 0 else { return nil }
                return channel[index]
            }.max()
        }
        self.init(magnitude: maximum(0), peak: maximum(1), inputPeak: maximum(2))
    }
}
