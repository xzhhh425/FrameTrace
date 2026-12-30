#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
if [[ "${1:-}" != "--reuse" ]]; then Tests/fixtures.sh; fi
target="$(uname -m)-apple-macos14.0"
clang -O3 -target "$target" -Wall -Wextra -Werror -c Sources/Analysis/Pixels.c -o .build/tests.o
swiftc -swift-version 5 -target "$target" -j 4 -warnings-as-errors \
  -import-objc-header Sources/Analysis/Pixels.h Sources/{Analysis,Export}/*.swift \
  Tests/Contracts.swift .build/tests.o -o .build/Contracts
.build/Contracts
