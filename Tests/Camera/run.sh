#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source Scripts/build-config.sh
mkdir -p .build
# No extension activation, camera access, OBS, Metal or Apple identity needed.
swiftc -swift-version 5 -target "$swift_target" \
    Sources/App/VirtualCamera.swift Sources/Camera/*.swift Sources/CameraExtension/{CameraProvider,CameraRelay}.swift \
    Tests/Camera/CameraTests.swift -o .build/test-camera
.build/test-camera
