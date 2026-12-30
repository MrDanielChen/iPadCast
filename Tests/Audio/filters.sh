#!/bin/bash
# Probe the filters bundled with OBS 33.0.3 in an isolated libobs process.
set -euo pipefail
cd "$(dirname "$0")/../.."
obs=/Applications/OBS.app/Contents
plugin="$obs/PlugIns/obs-filters.plugin/Contents"
mkdir -p .build/filter-probe/config
xcrun swiftc -swift-version 5 -O -import-objc-header Tests/Audio/FilterProbe.h \
    Sources/Audio/RecordingLevels.swift Tests/OBS/Support/OBSMicrophone.swift Tests/Audio/FilterProbe.swift \
    -F "$obs/Frameworks" -framework libobs -Xlinker -rpath -Xlinker "$obs/Frameworks" -o .build/filter-probe/check
cd .build/filter-probe
./check "$plugin/MacOS/obs-filters" "$plugin/Resources"
