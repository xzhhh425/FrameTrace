#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun clang++ -std=c++17 -O3 -Wall -Wextra Tools/Ridge.cpp -framework ImageIO -framework CoreGraphics -framework CoreFoundation -o .build/ridge
.build/ridge "$@"
