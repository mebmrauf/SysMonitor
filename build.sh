#!/bin/bash
# Builds a universal (Apple Silicon + Intel) SysMonitor.app into ./build
set -euo pipefail
cd "$(dirname "$0")"

APP=build/SysMonitor.app
rm -rf build
mkdir -p "$APP/Contents/MacOS"

for arch in arm64 x86_64; do
  swiftc -parse-as-library -O -target "$arch-apple-macos14.0" Sources/*.swift -o "build/SysMonitor-$arch"
done

lipo -create build/SysMonitor-arm64 build/SysMonitor-x86_64 -output "$APP/Contents/MacOS/SysMonitor"
rm build/SysMonitor-arm64 build/SysMonitor-x86_64
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"

echo "Built $APP"
