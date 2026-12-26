#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build
# No extension activation, camera access, OBS, Metal or Apple identity needed.
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
    Sources/App/VirtualCamera.swift Sources/Camera/*.swift Sources/CameraExtension/{CameraProvider,CameraRelay}.swift \
    Tests/Camera/CameraTests.swift -o .build/test-camera
.build/test-camera
