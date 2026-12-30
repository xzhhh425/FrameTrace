#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build dist
mode=${1:-release}
options=(-O -whole-module-optimization)
sources=(Sources/Analysis/*.swift Sources/Export/*.swift Sources/App/*.swift Sources/Views/*.swift)
bundle="dist/帧探.app"
if [ "$mode" = "ui" ]; then
  options=(-Onone -j 4 -D UITEST)
  sources+=(Tests/WindowTests.swift)
  bundle=".build/UITest.app"
fi
dir="$bundle/Contents"
mkdir -p "$dir/MacOS" "$dir/Resources"
cp Resources/Info.plist "$dir/"
cp -R Resources/Example "$dir/Resources/"
cp Resources/Report.html "$dir/Resources/"
if [ -f Resources/FrameTrace.icns ]; then cp Resources/FrameTrace.icns "$dir/Resources/"; fi
if [ "$mode" = "ui" ]; then
  plutil -replace CFBundleIdentifier -string local.think.test.FrameTrace "$dir/Info.plist"
fi
architectures=(arm64 x86_64)
if [ "$mode" = "ui" ]; then architectures=("$(uname -m)"); fi
binaries=()
for cpu in "${architectures[@]}"; do
  target="$cpu-apple-macos14.0"
  prefix=".build/$mode-$cpu"
  clang -target "$target" -O3 -Wall -Wextra -Werror -c Sources/Analysis/Pixels.c -o "$prefix.o"
  swiftc -warnings-as-errors -swift-version 5 -target "$target" "${options[@]}" -import-objc-header Sources/Analysis/Pixels.h \
     "${sources[@]}" "$prefix.o" -o "$prefix"
  binaries+=("$prefix")
done
lipo -create "${binaries[@]}" -output "$dir/MacOS/FrameTrace"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
plutil -lint "$dir/Info.plist"
if [ "$mode" = "ui" ]; then
  "$dir/MacOS/FrameTrace"
fi
