#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
Scripts/build-receiver.sh
source Scripts/receiver-versions.sh
compile_fixture() {
    local name="$1"
    shift
    clang -Wall -Werror -g -I Sources/Receiver -I ".build/receiver/$ux/lib" "$@" \
        "Tests/Receiver/$name.c" .build/libReceiver.a -o ".build/$name"
}
plist_headers=".build/receiver/$plist/include"
service_flags=(-DEXTERNAL_DNS_SD -DUXPLAY_HAVE_APPLE_P2P -I "$plist_headers")
compile_fixture AudioLoss
.build/AudioLoss
compile_fixture ReceiverTests -I "$plist_headers"
.build/ReceiverTests
compile_fixture CheckBinding
if [ "$#" -gt 0 ]; then .build/CheckBinding "$@"; fi
compile_fixture Disconnect
.build/Disconnect
compile_fixture ServiceLoss "${service_flags[@]}"
.build/ServiceLoss
compile_fixture PairingCodes "${service_flags[@]}" -I ".build/receiver/$ssl/include"
.build/PairingCodes
