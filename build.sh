#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build/universal Trackedge.app/Contents/MacOS
for arch in arm64 x86_64; do
 swiftc -module-cache-path "$PWD/.build/universal/cache" -target "$arch-apple-macos13.0" -O -whole-module-optimization -module-name Trackedge Sources/Trackedge/*.swift Sources/Trackedge/*/*.swift -o ".build/universal/$arch"
done
cp Sources/Trackedge/Info.plist Trackedge.app/Contents/
bin=Trackedge.app/Contents/MacOS/Trackedge
lipo -create .build/universal/arm64 .build/universal/x86_64 -output "$bin"
lipo -info "$bin"
codesign --force --sign - Trackedge.app
codesign --verify --strict Trackedge.app
