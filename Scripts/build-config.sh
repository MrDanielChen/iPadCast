#!/bin/bash
# Source from the repository root. The test host replaces three app files
# with fixtures, but otherwise uses the same source list and deployment target.
minimum_macos=14.0
native_macos="${MACOSX_DEPLOYMENT_TARGET:-$minimum_macos}"
swift_target="$(uname -m)-apple-macos$minimum_macos"
app_sources=(Sources/{App,Audio,Recording,Camera}/*.swift)
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    printf '%s\n' "$swift_target" "${app_sources[@]}"
fi
