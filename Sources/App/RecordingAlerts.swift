/// The first item is the headline. Keep other actionable issues in the
/// disclosure and leave peak measurements out of the headline entirely.
enum RecordingAlert: Equatable {
    case silent(SoundSource), overload(SoundSource), dropped
    case mix(RecordingLevels.Result), notVerified, normalization

    static func live(mic: SoundMeter.Reading?, pad: SoundMeter.Reading?,
                     dropped: Bool, paused: Bool) -> [Self] {
        guard !paused else { return [] }
        let inputs: [(SoundSource, SoundMeter.Reading?)] = [(.microphone, mic), (.iPad, pad)]
        var issues: [Self] = []
        for (source, value) in inputs where value?.quiet == true { issues.append(.silent(source)) }
        if dropped { issues.append(.dropped) }
        for (source, value) in inputs {
            if let value, !value.quiet && (value.hot || value.inputHot) { issues.append(.overload(source)) }
        }
        return issues
    }

    static func saved(silent: [SoundSource], mix: RecordingLevels.Result?,
                      verifying: Bool, normalizationFailed: Bool) -> [Self] {
        var issues: [Self] = silent.map { .silent($0) }
        if !verifying {
            if let mix {
                if mix != .signal && (silent.isEmpty || (mix != .silent && mix != .empty)) {
                    issues.append(.mix(mix))
                }
            } else { issues.append(.notVerified) }
        }
        if normalizationFailed { issues.append(.normalization) }
        return issues
    }
}
