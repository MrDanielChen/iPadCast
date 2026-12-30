import Foundation

private extension CaptureMixer {
    func render(until limit: Int = .max) -> [Float] {
        renderBlock(until: limit, separate: false).mix
    }
}

@main enum MixTests {
    static func main() throws {
        var bypass = VoiceSettings()
        bypass.bypass()
        let tone: [Float] = (0..<480).map { 0.5 * sin(Float($0) * .pi / 24) }
        let dry = VoiceStrip(bypass)
        func unexpectedLookahead() -> [Float] { fatalError("Bypass fetched future samples") }
        precondition(dry.render(tone, next: unexpectedLookahead(), following: unexpectedLookahead()) == tone)

        func rms(_ x: [Float]) -> Double {
            sqrt(x.reduce(0.0) { $0 + Double($1 * $1) } / Double(x.count))
        }
        func response(_ hz: Double, _ settings: VoiceSettings) -> Double {
            let signal = (0..<480).map { Float(0.6 * sin(2 * Double.pi * hz * Double($0) / 48_000)) }
            let strip = VoiceStrip(settings)
            var filtered = [Float]()
            for _ in 0..<100 { filtered = strip.render(signal, next: signal, following: signal) }
            return 20 * log10(rms(filtered) / rms(signal))
        }
        var eq = bypass
        eq.equalize = true
        (eq.low, eq.mid, eq.high) = (-6, 5, -4)
        precondition(response(100, eq) < -4 && response(2_200, eq) > 4 && response(12_000, eq) < -3)
        var comp = bypass
        comp.compress = true
        precondition(response(1_000, comp) < -5)
        var noise = bypass
        noise.denoise = true
        noise.isolation = 1
        let clean = VoiceStrip(noise)
        var seed: UInt32 = 0
        var processed = [Float]()
        var original = [Float](repeating: 0, count: 480)
        var next = original
        for _ in 0..<600 {
            let following = (0..<480).map { _ in
                seed = seed &* 1_664_525 &+ 1_013_904_223
                return 0.02 * Float(Int32(bitPattern: seed)) / Float(Int32.max)
            }
            processed = clean.render(original, next: next, following: following)
            original = next
            next = following
        }
        let attenuation = 20 * log10(rms(processed) / rms(original))
        precondition(attenuation < -8, "RNNoise change \(attenuation)")
        print("Voice strip bypass, 3 EQ bands, compressor and RNNoise passed. Noise change \(attenuation) dB.")

        let mixer = CaptureMixer(mic: bypass, iPadDB: 0)
        mixer.mic?.add(tone, at: 0)
        mixer.iPad?.add(Array(repeating: [Float(0.1), -0.1], count: 480).flatMap { $0 }, at: 0.01)
        let a = mixer.render()
        for i in 0..<480 { precondition(a[2*i] == tone[i] && a[2*i+1] == tone[i]) }
        let b = mixer.render()
        precondition(b[0] == 0.1 && b[1] == -0.1)
        precondition(mixer.reading(ending: false) == nil)
        let meter = mixer.reading(ending: true)!
        precondition(mixer.reading(ending: true) == nil)
        precondition(meter.mic!.peak > -7 && abs(meter.iPad!.peak + 20) < 0.1)
        mixer.mic?.add(Array(repeating: 2, count: 480), at: 0.02)
        let limited = mixer.render()
        precondition(limited.max()! < 0.795 && limited.min()! > 0.79)
        precondition(mixer.reading(ending: true)!.mic!.inputPeak! >= 0)
        precondition(mixer.render(until: 1500).count == 120)

        let short = CaptureMixer(mic: bypass, iPadDB: nil)
        for _ in 0..<5 { _ = short.render() }
        precondition(short.reading(ending: false)?.mic?.peak == -100)
        short.mic?.add(tone + tone, at: 0.05)
        for _ in 0..<2 { _ = short.render() }
        precondition(short.reading(ending: false) == nil)
        precondition(short.reading(ending: true)!.mic!.peak > -7)
        let resumed = short.resumed()
        _ = resumed.render()
        precondition(resumed.reading(ending: true)?.mic?.peak == -100)

        let track = CaptureTrack(channels: 1)
        for packet in 0..<500 where packet != 20 {
            let timestamp = (UInt32.max - 880) &+ UInt32(packet * 441)
            // A 150 ms Wi-Fi stall. Buffered samples should remain continuous
            // except for the one intentionally missing packet.
            let at = Double(packet >= 40 && packet < 55 ? 55 : packet) / 100
            track.add(tone, at: at, rtp: timestamp, sourceFrames: 441)
            if packet >= 22 {
                let expected = packet == 42 ? [Float](repeating: 0, count: 480) : tone
                precondition(track.block() == expected, "Packet \(packet - 22)")
                track.advance()
            }
        }
        precondition(track.dropped)
        print("Stereo mix, meters, limiter, last block, RTP wrap, jitter, loss and ring reuse passed.")
        for fps: Int32 in [30, 60] {
            let clock = VideoCadence(fps: fps)
            var previous = 0
            var frames = 1
            for tick in stride(from: 0, to: 480_000, by: fps == 30 ? 720 : 384) {
                if let frame = clock.next(at: tick, after: previous, changed: true) {
                    precondition(frame - previous == clock.interval)
                    previous = frame
                    frames += 1
                }
            }
            precondition(frames == fps * 10)
            // A 0.65-period phase offset once skipped a slot. Preserve
            // consecutive pictures, then re-anchor across a real gap.
            let step = clock.interval
            let early = [step / 5, step + step / 5]
            precondition(clock.buffered(early[...], at: step, after: 0, arrival: { $0 })?.index == 0)
            let late = (1...9).map { $0 * step + step * 65 / 100 }
            for j in late.indices {
                let due = clock.buffered(late[j...], at: 10 * step, after: j * step, arrival: { $0 })
                precondition(due?.slot == (j + 1) * step && due?.index == j)
            }
            precondition(clock.buffered([10 * step][...], at: 10 * step, after: step, arrival: { $0 })?.slot == 10 * step)
            // Six real frames arrive during a 200 ms stall at 30 fps.
            for rate in [1, 2] {
                var sent = 0
                let burst = (1...(6 * rate)).map { $0 * clock.interval / rate - 12 }
                var pending = burst[...]
                for i in 1...6 {
                    let due = clock.buffered(pending, at: 6 * clock.interval, after: sent, arrival: { $0 })
                    precondition(due?.slot == i * clock.interval && due?.index == i * rate - 1)
                    sent = due!.slot
                    pending = pending[(due!.index + 1)...]
                }
                precondition(pending.isEmpty)
                precondition(clock.buffered(burst[...], at: sent + 1, after: sent, arrival: { $0 }) == nil)
            }
            precondition(clock.next(at: 23_999, after: 0, changed: false) == nil)
            precondition(clock.next(at: 24_000, after: 0, changed: false) == 24_000)
        }
        print("Video cadence held 30 and 60 fps with an asynchronous timer.")
        let clock = MarkerClock()
        for segment in 0..<4 {
            let start = Double(100 + 9 * segment)
            let base = 48_001 * segment
            clock.start(at: start, base: base)
            var last = Double(base) / 48_000
            for ms in [30, 100, 200, 280, 340] {
                let t = clock.seconds(at: start + Double(ms) / 1000)
                precondition(t > last && abs(t * 48_000 - Double(base + 48 * ms)) <= 1.001)
                last = t
            }
            clock.freeze(at: base + 48_001)
            precondition(clock.seconds(at: start + 5) == Double(base + 48_001) / 48_000)
        }
        print("Sample-based markers passed at 30–340 ms across four segments and frozen pauses.")
        drift()
        pauseEdges()
        balancedResume()
        try calibration()
        try speechNoise()
    }

    // Exercise unrelated phases, blocks that straddle the taper, overlapping
    // ramps, silence and mismatched packet boundaries without a wall clock.
    static func pauseEdges() {
        for length in [1, 90, 240, 479, 480, 481, 1_520, 2_401, 4_320] {
            for phase in [0.0, 1.3, 3.14, 4.6] {
                let padDelay = length > 1_500 ? 521 : 0
                let micGap = length > 1_500 ? 81 : 0
                func signal(_ i: Int, _ hz: Double) -> Float {
                    Float(0.14 * cos(2 * Double.pi * hz * Double(i) / 48_000 + phase))
                }
                let mic = (0..<(length - micGap)).map { signal($0, 503) }
                var pad = [Float]()
                for i in padDelay..<length { pad += [signal(i, 997), signal(i, 1_499)] }
                for (resume, pause) in [(false, true), (true, false), (true, true), (false, false)] {
                    let initial = CaptureMixer(mic: .highFidelity, iPadDB: 0)
                    let mixer = resume ? initial.resumed() : initial
                    mixer.mic?.add(mic, at: 0)
                    mixer.iPad?.add(pad, at: Double(padDelay) / 48_000)
                    while mixer.frame < length {
                        let base = mixer.frame
                        let block = mixer.renderBlock(until: length, separate: true, drainingPause: pause)
                        for i in 0..<block.frames {
                            let t = base + i
                            let raw = t < mic.count ? mic[t] : 0
                            precondition(mixer.rawMic[i] == raw)
                            if (resume && t == 0) || (pause && t >= mic.count - 1) {
                                precondition(block.voice[i] == 0)
                            }
                            if (!resume || t >= 240) && (!pause || t < mic.count - 240) {
                                precondition(block.voice[i] == raw)
                            }
                            for c in 0...1 {
                                let k = 2 * i + c
                                let original = t < padDelay ? 0 : pad[2 * (t - padDelay) + c]
                                precondition(mixer.rawPad[k] == original)
                                if (resume && t <= padDelay) || (pause && t == length - 1) {
                                    precondition(block.iPad[k] == 0)
                                }
                                if (!resume || t >= padDelay + 240) && (!pause || t < length - 240) {
                                    precondition(block.iPad[k] == original)
                                }
                                precondition(block.mix[k] == block.voice[i] + block.iPad[k])
                            }
                        }
                    }
                    precondition(mixer.frame == length)
                }
            }
        }
        print("Pause edges passed 144 cases including partial blocks, delayed packets, raw PCM and three-track timing.")
    }

    // Adapt on a voiced signal, pause during a steady tone and check
    // source isolation, RMS 0.5–1.5 s from the cut, and a silent restart.
    private static func balancedResume() {
        var mixer = CaptureMixer(mic: VoiceSettings(), iPadDB: 0)
        func segment(blocks: Int, voiced: Bool) -> [Double] {
            var energies = [Double]()
            var fed = 0
            for block in 0..<blocks {
                while fed < min(blocks, block + 8) {
                    var input = [Float](repeating: 0, count: 480)
                    for i in input.indices {
                        let t = Double(fed * 480 + i) / 48_000
                        if voiced && fed < 1_200 {
                            if fed < 800 && (fed % 130) < 110 {
                                let f = 2 * Double.pi * t * Double(150 + (fed / 40) % 7 * 15)
                                let speech = sin(f) + 0.38 * sin(2 * f) + 0.17 * cos(4 * f)
                                input[i] = Float(speech * 0.09 * abs(sin(12 * t)))
                            }
                        } else {
                            input[i] = Float(0.18 * sin(2 * Double.pi * 503 * t))
                        }
                    }
                    mixer.mic?.add(input, at: Double(fed) / 100)
                    fed += 1
                }
                let audio = mixer.renderBlock(until: blocks * 480, separate: true, drainingPause: fed == blocks)
                precondition(audio.iPad.allSatisfy { $0 == 0 })
                energies.append(audio.voice.reduce(0.0) { $0 + Double($1 * $1) })
            }
            return energies
        }
        let before = segment(blocks: 1_600, voiced: true)
        mixer = mixer.resumed()
        let after = segment(blocks: 200, voiced: false)
        let db = 10 * log10(after[50..<150].reduce(0, +) / before[1450..<1550].reduce(0, +))
        print("Balanced 503 Hz A2 resume change \(db) dB")
        // Exclude the intentional 5 ms entry fade. Also catch a transient
        // jump that would disappear in the longer comparison window.
        let early = 10 * log10(after[1..<25].reduce(0, +) / before[1501..<1525].reduce(0, +))
        print("Balanced A2 10–250 ms after resume change \(early) dB")
        precondition(abs(db) < 0.5 && abs(early) < 0.5)
        mixer = mixer.resumed()
        for _ in 0..<10 {
            let block = mixer.renderBlock(until: 4_800, separate: true)
            precondition(block.mix.allSatisfy { $0 == 0 } && block.voice.allSatisfy { $0 == 0 })
        }
    }

    // Measure hiss under a voiced signal, where a gate alone cannot help.
    // Check onsets, sibilants, legacy settings, and real mixer/preview parity.
    private static func speechNoise() throws {
        var seed: UInt32 = 25
        func noise() -> Float {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return 0.004 * Float(Int32(bitPattern: seed)) / Float(Int32.max)
        }
        var raw = (0..<(48_000 * 7)).map { _ in noise() }
        let start = 96_000
        for i in start..<raw.count {
            let t = Double(i) / 48_000
            let body = 0.044 * sin(2 * Double.pi * 205 * t)
            let consonant = (i - start) % 24_000 < 2_400 ? 0.021 * sin(2 * Double.pi * 6_200 * t) : 0
            raw[i] += Float(body + consonant)
        }
        let calibration = VoiceCalibration.run(raw, style: .balanced, existing: VoiceSettings())
        precondition(calibration.adjusted && calibration.settings.roomSpectrum != nil)
        let data = try JSONEncoder().encode(calibration.settings)
        let saved = try JSONDecoder().decode(VoiceSettings.self, from: data)
        precondition(saved == calibration.settings)
        var legacy = saved
        legacy.roomSpectrum = nil
        let old = try JSONEncoder().encode(legacy)
        let loaded = try JSONDecoder().decode(VoiceSettings.self, from: old)
        precondition(loaded == legacy)
        let phrase = Array(raw[start..<(start + 96_137)])
        for preset in [saved, loaded] {
            guard let filter = VoiceNoise(preset) else { fatalError("Missing FFT setup") }
            // With a calibrated profile begin speaking immediately. Old
            // preferences get a quiet lead-in to estimate the spectrum.
            let offset = preset.roomSpectrum == nil ? 0 : start
            var cleaned = [Float]()
            for i in stride(from: offset, to: start + 96_000, by: 480) {
                cleaned += filter.render(Array(raw[i..<(i + 480)]), next: Array(raw[(i + 480)..<(i + 960)]))
            }
            var hiss = 0.0, residual = 0.0, body = 0.0, direct = 0.0, sibilant = 0.0, source = 0.0
            for i in start..<(start + 96_000) {
                let t = Double(i) / 48_000
                let a = Double(raw[i]), b = Double(cleaned[i - offset])
                let wave = sin(2 * Double.pi * 205 * t)
                body += b * wave
                direct += a * wave
                let phase = (i - start) % 24_000
                if phase < 2_400 {
                    let high = sin(2 * Double.pi * 6_200 * t)
                    sibilant += b * high
                    source += a * high
                } else if phase > 6_000 && phase < 22_000 {
                    let x = a - Double(raw[i - 1])
                    let y = b - Double(cleaned[i - offset - 1])
                    hiss += x * x
                    residual += y * y
                }
            }
            precondition(residual < 0.25 * hiss, "Hiss persisted under the voice")
            precondition((0.92...1.05).contains(body / direct) && (0.85...1.05).contains(sibilant / source))
        }
        let preview = VoiceCalibration.process(phrase, with: saved)
        let mixer = CaptureMixer(mic: saved, iPadDB: nil)
        mixer.mic?.add(phrase, at: 0)
        var captured = [Float]()
        while mixer.frame < phrase.count {
            let offset = mixer.frame
            let stereo = mixer.render(until: phrase.count)
            for j in 0..<(stereo.count / 2) {
                precondition(mixer.rawMic[j] == phrase[offset + j])
                captured.append(stereo[2 * j])
            }
        }
        precondition(captured == preview, "Recording and preview must share sample timing")
        var flat = saved
        flat.bypass()
        precondition(VoiceCalibration.process(phrase, with: flat) == phrase)
        flat.denoise = true
        flat.isolation = 0
        precondition(VoiceCalibration.process(phrase, with: flat) == phrase)
        print("Hiss during speech, consonants, old settings, first word, preview, raw track and tail passed.")
    }

    private static func drift() {
        let signal = [Float](repeating: 0.1, count: 480)
        for ppm in [-200.0, -50, 50, 200] {
            let stream = CaptureTrack(channels: 1)
            var cursor = 0
            var maximum = 0.0
            for i in 0..<360_000 {
                let media = Double(i) * 0.01 * (1 + ppm / 1_000_000)
                stream.add(signal, at: media, rtp: UInt32(i * 441), sourceFrames: 441)
                while Double(cursor + 480) / 48_000 < media - 0.2 {
                    precondition(stream.block() == signal)
                    stream.advance()
                    cursor += 480
                }
                maximum = max(maximum, abs(Double(stream.end! - 480) / 48 - media * 1_000))
            }
            precondition(!stream.dropped && maximum < 12)
            print("One hour, \(ppm) ppm, peak clock error \(maximum) ms, no missing blocks.")
        }
    }

    private static func fidelity(_ samples: [Float]) throws {
        let dry = VoiceStyle.highFidelity.preset
        precondition(dry.gain == 0 && !dry.lowCut && !dry.denoise && !dry.equalize && !dry.compress)
        precondition(VoiceCalibration.process(samples, with: dry) == samples)
        var input = samples
        // Include low rumble, quiet room noise and a transient in the note.
        for i in input.indices { input[i] += 0.001 * sin(Float(i) * .pi / 400) }
        input[200_000] = 0.63
        let tuned = VoiceCalibration.run(input, style: .highFidelity, existing: VoiceSettings())
        var reference = dry
        reference.gain = tuned.settings.gain
        precondition(tuned.adjusted && tuned.settings == reference && tuned.settings.roomSpectrum == nil)
        precondition(tuned.settings.gain < 0 && tuned.report.peak! <= -5.99)
        let gain = Float(pow(10, tuned.settings.gain / 20))
        precondition(tuned.output.count == input.count)
        for i in input.indices { precondition(abs(input[i] * gain - tuned.output[i]) < 1e-7) }
        let silent = VoiceCalibration.run([Float](repeating: 0, count: input.count),
                                           style: .highFidelity, existing: reference)
        precondition(!silent.adjusted && silent.settings == reference)
        input[200_000] = 1
        let clipped = VoiceCalibration.run(input, style: .highFidelity, existing: reference)
        precondition(!clipped.adjusted && clipped.settings == reference && clipped.report.advice == .reduceInput)
        let suite = "iPadCast.Profiles.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(VoiceStyle.restore(from: defaults) == .balanced)
        defaults.set("speech", forKey: "localStyle")
        precondition(VoiceStyle.restore(from: defaults) == .balanced)
        defaults.set("singing", forKey: "localStyle")
        var old = VoiceSettings(isolation: 0.12, expansionFloor: -50, lowCut: false,
                                low: -1, mid: 1, high: 1, threshold: -20, ratio: 2, gain: 7)
        defaults.set(try JSONEncoder().encode(old), forKey: "localVoice")
        precondition(VoiceStyle.restore(from: defaults) == .highFidelity)
        precondition(VoiceStyle.highFidelity.settings(in: defaults) == dry)
        precondition(VoiceStyle.balanced.settings(in: defaults) == VoiceSettings())
        old.gain = 4
        defaults.set("singing", forKey: "localStyle")
        defaults.set(try JSONEncoder().encode(old), forKey: "localVoice")
        precondition(VoiceStyle.restore(from: defaults) == .balanced)
        VoiceStyle.highFidelity.save(reference, in: defaults)
        precondition(VoiceStyle.highFidelity.settings(in: defaults) == reference)
        precondition(VoiceStyle.balanced.settings(in: defaults) == old)
        print("High Fidelity passed \(input.count) unchanged samples, constant gain, peak headroom and profile migration.")
    }

    private static func calibration() throws {
        let silence = [Float](repeating: 0, count: 336_000)
        func run(_ samples: [Float], _ style: VoiceStyle = .balanced) -> VoiceCalibration {
            VoiceCalibration.run(samples, style: style, existing: style.preset)
        }
        let quiet = run(silence)
        precondition(!quiet.adjusted && quiet.report.advice == .noSignal)
        var voice = silence
        for i in 96_000..<voice.count {
            let t = Double(i) / 48_000
            let amplitude = 0.047 + 0.019 * sin(2 * Double.pi * 3 * t)
            voice[i] = Float(amplitude * (sin(2 * Double.pi * 216 * t) + 0.065 * sin(2 * Double.pi * 2_400 * t)))
        }
        let speech = run(voice)
        precondition(speech.adjusted && speech.output.count == voice.count)
        try fidelity(voice)
        precondition(speech.settings.gain > 0 && speech.settings.gain <= 15 && speech.report.peak! <= -5.99)
        // The dark voiced tone needs some presence, with gentler speech compression.
        precondition(speech.settings.mid == 2 && speech.settings.threshold == -19 &&
                     speech.settings.ratio == 2, "\(speech.settings)")
        precondition(speech.output.allSatisfy { $0.isFinite })
        let matched = VoiceCalibration.match(speech.output, to: voice)
        func power(_ x: [Float]) -> Double {
            x.dropFirst(96_000).reduce(0.0) { $0 + Double($1) * Double($1) }
        }
        precondition(abs(power(matched) / power(voice) - 1) < 0.001)
        precondition(VoiceCalibration.match(voice, to: speech.output) == voice)
        var dry = speech.settings
        dry.bypass()
        precondition(VoiceCalibration.preview(voice, with: dry).output == voice)
        var noisy = voice
        for i in noisy.indices { noisy[i] += 0.009 * sin(Float(i) * .pi / 200) }
        let noise = run(noisy)
        precondition(noise.adjusted && noise.settings.isolation > speech.settings.isolation)
        voice[156_000] = Float(Int16.max) / 32_768
        let clipped = run(voice)
        precondition(!clipped.adjusted && clipped.report.advice == .reduceInput)
        let saved = try JSONEncoder().encode(speech.settings)
        let settings = try JSONDecoder().decode(VoiceSettings.self, from: saved)
        precondition(settings == speech.settings)
        print("Auto EQ, gain, ratio, noise sensitivity, silence, clipped input and persistence passed.")
    }
}
