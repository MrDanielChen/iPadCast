#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
Tests/Camera/run.sh
swiftc -swift-version 5 Sources/App/UpdateChecker.swift Tests/App/UpdateTests.swift -o .build/test-updates
.build/test-updates
swiftc -swift-version 5 Sources/App/{UpdateChecker,UpdateInstaller}.swift Tests/App/InstallerTests.swift -o .build/test-installer
.build/test-installer
swiftc -swift-version 5 Sources/App/UpdateSession.swift Tests/App/UpdateSessionTests.swift -o .build/test-update-session
.build/test-update-session
Scripts/build-sparkle.sh
Scripts/build-denoiser.sh
swiftc -swift-version 5 -typecheck -target "$(uname -m)-apple-macos14.0" \
    -F .build/sparkle -framework Sparkle \
    -I .build/voice/include -import-objc-header Sources/App/Bridge.h Sources/{App,Audio,Recording,Camera}/*.swift Sources/OBS/{OBSMarker,SoundCheck}.swift
swiftc -swift-version 5 -O -import-objc-header .build/voice/include/rnnoise.h \
    Sources/Recording/{VoiceStrip,VoiceNoise,CaptureMixer,VoiceCalibration}.swift Sources/OBS/SoundCheck.swift \
    Tests/Recording/MixTests.swift .build/voice/libVoice.a -o .build/test-capture
.build/test-capture
swiftc -swift-version 5 -D CAPTURE_TEST -target "$(uname -m)-apple-macos14.0" \
    -import-objc-header .build/voice/include/rnnoise.h Sources/Recording/*.swift \
    Sources/Audio/{RecordingFeed,RecordingLevels,RecordingProbe}.swift Sources/OBS/{SoundCheck,OBSMarker}.swift \
    Sources/App/LocalRecorder.swift \
    Tests/Recording/TakeTests.swift .build/voice/libVoice.a -o .build/test-takes
.build/test-takes
swiftc -swift-version 5 Sources/App/Route.swift Tests/App/RouteTests.swift -o .build/test-route
.build/test-route
swiftc Sources/App/Pairing.swift Tests/App/PairingTests.swift -o .build/test-pairing
.build/test-pairing
swiftc -swift-version 5 Sources/App/Language.swift Tests/App/LanguageTests.swift -o .build/test-language
.build/test-language
swiftc -swift-version 5 Sources/App/{MarkerTimer,RecordingAlerts}.swift Sources/OBS/{OBSMarker,SoundCheck}.swift \
    Sources/Audio/RecordingLevels.swift Tests/App/RecordingToolsTests.swift -o .build/test-recording-tools
.build/test-recording-tools
swiftc -swift-version 5 Sources/App/GlassOption.swift Tests/App/GlassOptionTests.swift -o .build/test-glass-options
.build/test-glass-options
swiftc -swift-version 5 Sources/App/WindowFit.swift Tests/App/WindowFitTests.swift -o .build/test-window-fit
.build/test-window-fit
swiftc -swift-version 5 Sources/App/MirrorPresentation.swift Tests/OBS/RecordingDraft.swift Sources/OBS/OBSSettings.swift \
    Tests/App/PresentationTests.swift -o .build/test-presentation
.build/test-presentation
Tests/Receiver/run.sh
swiftc -swift-version 5 Sources/Audio/PlaybackBuffer.swift Tests/Audio/BufferTests.swift -o .build/test-buffer
.build/test-buffer
swiftc -swift-version 5 Sources/Audio/RecordingLevels.swift Tests/Audio/RecordingLevelsTests.swift -o .build/test-levels
.build/test-levels
swiftc -swift-version 5 Sources/OBS/{SoundCheck,RecordingTracks}.swift Tests/OBS/SoundCheckTests.swift -o .build/test-sound
.build/test-sound
swiftc -swift-version 5 Sources/OBS/OBSMicrophone.swift Tests/OBS/MicrophoneTests.swift -o .build/test-microphone
.build/test-microphone
python3 Tests/Audio/test.py
python3 Tests/OBS/test.py
# Hosted macOS runners have no Metal device. Keep the GPU checks on by default.
if [[ "${1:-}" != "--headless" ]]; then
    Tests/Audio/filters.sh
    BENCHMARK=1 Tests/Video/run.sh
    Tests/Video/obs.sh
fi
for plist in Resources/Info.plist Resources/*.lproj/InfoPlist.strings; do plutil -lint "$plist"; done
Scripts/build.sh
Scripts/build-camera.sh --check
