#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
Scripts/build-receiver.sh
clang -Wall -Werror -g -I .build/receiver/UxPlay-026f9ba0a59d41002958e32f594c50d4be12c687/lib \
    Tests/Receiver/AudioLoss.c .build/libReceiver.a -o .build/AudioLoss
.build/AudioLoss
clang -Wall -Werror -g -I Sources/Receiver -I .build/receiver/UxPlay-026f9ba0a59d41002958e32f594c50d4be12c687/lib \
    -I .build/receiver/libplist-2.8.1/include Tests/Receiver/ReceiverTests.c \
    .build/libReceiver.a -o .build/ReceiverTests
.build/ReceiverTests
clang -Wall -Werror -g -I Sources/Receiver -I .build/receiver/UxPlay-026f9ba0a59d41002958e32f594c50d4be12c687/lib \
    Tests/Receiver/CheckBinding.c .build/libReceiver.a -o .build/CheckBinding
if [ "$#" -gt 0 ]; then .build/CheckBinding "$@"; fi
clang -Wall -Werror -g -I Sources/Receiver -I .build/receiver/UxPlay-026f9ba0a59d41002958e32f594c50d4be12c687/lib \
    Tests/Receiver/Disconnect.c .build/libReceiver.a -o .build/Disconnect
.build/Disconnect
clang -Wall -Werror -g -DEXTERNAL_DNS_SD -DUXPLAY_HAVE_APPLE_P2P \
    -I Sources/Receiver -I .build/receiver/UxPlay-026f9ba0a59d41002958e32f594c50d4be12c687/lib \
    -I .build/receiver/libplist-2.8.1/include Tests/Receiver/ServiceLoss.c \
    .build/libReceiver.a -o .build/ServiceLoss
.build/ServiceLoss
clang -Wall -Werror -g -DEXTERNAL_DNS_SD -DUXPLAY_HAVE_APPLE_P2P \
    -I Sources/Receiver -I .build/receiver/UxPlay-026f9ba0a59d41002958e32f594c50d4be12c687/lib \
    -I .build/receiver/libplist-2.8.1/include -I .build/receiver/openssl-openssl-3.5.10/include \
    Tests/Receiver/PairingCodes.c .build/libReceiver.a -o .build/PairingCodes
.build/PairingCodes
