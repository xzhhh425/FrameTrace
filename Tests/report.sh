#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
out=$(mktemp -d "$PWD/.build/report-tests.XXXXXX")
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -warnings-as-errors Sources/Analysis/Inputs.swift Tests/ReportTests.swift -o .build/ReportTests
./frametrace --demo --out "$out/with" --json > "$out/with.json"
./frametrace --demo --out "$out/without" --no-images --json > "$out/without.json"
for d in "$out/with" "$out/without"; do
   (cd "$d" && shasum -a 256 -c SHA256SUMS)
   test "$(wc -l < "$d/frames.csv" | tr -d ' ')" = 289
   cmp "$d.json" <(cat "$d/manifest.json"; printf '\n')
done
.build/ReportTests "$out/with"
.build/ReportTests "$out/without" --no-images
