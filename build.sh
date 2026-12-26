#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
stage=$(mktemp -d "$PWD/.build.XXXXXXXX")
app="$stage/Trackedge.app"
mkdir -p "$app/Contents/MacOS"
for arch in arm64 x86_64; do
 swiftc -target "$arch-apple-macos13.0" -O -whole-module-optimization -module-name Trackedge Sources/Trackedge/*.swift Sources/Trackedge/*/*.swift -o "$stage/$arch"
done
cp Sources/Trackedge/Info.plist "$app/Contents/"
bin="$app/Contents/MacOS/Trackedge"
lipo -create "$stage/arm64" "$stage/x86_64" -output "$bin"
lipo -info "$bin"
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"
if [[ -e Trackedge.app || -L Trackedge.app ]]; then
 echo "Existing bundle left untouched. Verified app at $app"
else
 mv "$app" Trackedge.app
fi
rm -f "$stage/arm64" "$stage/x86_64"
if [[ ! -d "$app" ]]; then rmdir "$stage"; fi
