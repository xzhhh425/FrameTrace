#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swiftc -typecheck -swift-version 5 -target "$(uname -m)-apple-macos14.0" -import-objc-header Sources/Analysis/Pixels.h $(find Sources -name '*.swift' | sort)
