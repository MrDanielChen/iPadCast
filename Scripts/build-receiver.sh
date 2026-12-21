#!/bin/bash
# Pinned, project-local dependencies. Requires the macOS Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/receiver
cd .build/receiver
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-13.0}"
src=../../Sources/Receiver
ux=UxPlay-026f9ba0a59d41002958e32f594c50d4be12c687
ssl=openssl-openssl-3.5.10
plist=libplist-2.8.1
case "$(uname -m)" in
  arm64) target=darwin64-arm64-cc ;;
  x86_64) target=darwin64-x86_64-cc ;;
  *) echo 'Unsupported architecture' >&2; exit 1 ;;
esac
jobs="${JOBS:-6}"
fetch() {
    local dest="$1" url="$2" sha="$3"
    if [ -f "$dest" ] && [ "$(shasum -a 256 "$dest" | cut -d' ' -f1)" = "$sha" ]; then return; fi
    echo "Fetching $dest"
    curl -fLsS --proto '=https' --retry 3 --connect-timeout 15 --max-time 300 "$url" -o "$dest.part"
    printf '%s  %s\n' "$sha" "$dest.part" | shasum -a 256 -c -
    mv "$dest.part" "$dest"
}

fetch uxplay.tar.gz 'https://codeload.github.com/FDH2/UxPlay/tar.gz/026f9ba0a59d41002958e32f594c50d4be12c687' 5e9827a8b425b81725869f86c1b21612ea2a6cacdcaee3ed424a4b791ee4e93b
fetch openssl.tar.gz 'https://codeload.github.com/openssl/openssl/tar.gz/refs/tags/openssl-3.5.10' e828336126e9435ae3a2e066efc0b1c9126a3bfe253454d34d2571d998cac8c1
fetch plist.tar.bz2 'https://github.com/libimobiledevice/libplist/releases/download/2.8.1/libplist-2.8.1.tar.bz2' 2a1792e5820e1657c173735fde75baeebd6dd967d2ac47be1e3891ddc64ebefa

# The native archives are relocatable. Never reuse an unfinished or foreign build.
buildID="$target-$MACOSX_DEPLOYMENT_TARGET"
if [ ! -f "$ssl/libcrypto.a" ] || [ "$(cat openssl.done 2>/dev/null || true)" != "$buildID" ]; then
    echo 'Building OpenSSL libcrypto…'
    rm -rf "$ssl" openssl.done
    tar -xzf openssl.tar.gz
    (cd "$ssl" &&
     ./Configure "$target" no-shared no-tests no-module no-apps no-docs &&
     make -j"$jobs" build_generated && make -j"$jobs" libcrypto.a) >openssl.log 2>&1 ||
     { tail -30 openssl.log; exit 1; }
    echo "$buildID" >openssl.done
fi
if [ ! -f "$plist/src/.libs/libplist-2.0.a" ] || [ "$(cat plist.done 2>/dev/null || true)" != "$buildID" ]; then
    echo 'Building libplist…'
    rm -rf "$plist" plist.done
    tar -xf plist.tar.bz2
    (cd "$plist" &&
     ./configure --disable-shared --enable-static --without-cython --without-tests &&
     make -C libcnary -j"$jobs" &&
     # GNU libtool splits parent paths containing spaces during archive linking.
     # Build the C objects from upstream's list and archive with Apple's tool.
     printf 'c-objects: $(libplist_2_0_la_OBJECTS)\n' |
       make -C src -j"$jobs" -f Makefile -f - c-objects &&
     mkdir -p src/.libs &&
     /usr/bin/libtool -static -o src/.libs/libplist-2.0.a src/*.o libcnary/*.o) >plist.log 2>&1 ||
     { tail -30 plist.log; exit 1; }
    echo "$buildID" >plist.done
fi

checksum=$({ echo "$buildID"; shasum -a 256 "$src"/*.[ch] "$src"/*.patch ../../Scripts/build-receiver.sh; } | shasum -a 256)
if [ -d licenses ] && [ -f "$ux/lib/raop.h" ] && [ -f ../libReceiver.a ] && [ -f ../receiver-link.txt ] && [ "$(cat receiver.done 2>/dev/null || true)" = "$checksum" ]; then exit 0; fi
rm -rf "$ux" objects receiver.done
tar -xzf uxplay.tar.gz
patch -s -d "$ux" -p1 < "$src/interface.patch"
mkdir -p objects licenses
cp "$ux/LICENSE" licenses/UxPlay-GPL-3.0.txt
cp "$ux/lib/playfair/LICENSE.md" licenses/playfair-GPL-3.0.md
cp "$ux/lib/llhttp/LICENSE-MIT" licenses/llhttp-MIT.txt
sed -n '1,/^ \*\//p' "$ux/lib/srp.c" > licenses/csrp-MIT.txt
sed -n '1,/^ \*\//p' "$ux/lib/srp.h" >> licenses/csrp-MIT.txt
cp "$plist/COPYING.LESSER" licenses/libplist-LGPL-2.1.txt
cp "$plist/AUTHORS" licenses/libplist-authors.txt
sed -n '1,/^ \*\//p' "$plist/src/jsmn.c" > licenses/jsmn-MIT.txt
cp "$ssl/LICENSE.txt" licenses/OpenSSL-Apache-2.0.txt
(
    cd objects
    lib="../$ux/lib"
    clang -O2 -DNDEBUG -DPLIST_210 -DPLIST_230 -DEXTERNAL_DNS_SD -DUXPLAY_HAVE_APPLE_P2P -DNOHOLD \
      -I"../$src" -I"$lib" -I"$lib/llhttp" -I"$lib/playfair" -I"$lib/fairplay_v2" \
      -I"../$plist/include" -I"../$ssl/include" -c \
      "$lib"/*.c "$lib"/llhttp/*.c "$lib"/playfair/*.c "$lib"/fairplay_v2/*.c "$lib"/dns_sd/*.c "../$src"/*.c
)
/usr/bin/libtool -static -o libReceiver.a objects/*.o "$plist/src/.libs/libplist-2.0.a" "$ssl/libcrypto.a"
mv libReceiver.a ../libReceiver.a
: > ../receiver-link.txt
echo "$checksum" > receiver.done
