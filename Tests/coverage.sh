#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
target="$(uname -m)-apple-macos14.0"
clang -O1 -target "$target" -Wall -Wextra -Werror -fprofile-instr-generate -fcoverage-mapping \
  -c Sources/Analysis/Pixels.c -o .build/coverage.o
swiftc -swift-version 5 -target "$target" -j 4 -warnings-as-errors -profile-generate -profile-coverage-mapping \
  -import-objc-header Sources/Analysis/Pixels.h Sources/Analysis/*.swift Sources/Export/Report.swift \
  Tests/Contracts.swift .build/coverage.o -o .build/Coverage
LLVM_PROFILE_FILE="$PWD/.build/contract.profraw" .build/Coverage
xcrun llvm-profdata merge -sparse .build/contract.profraw -o .build/contract.profdata
xcrun llvm-cov report .build/Coverage -instr-profile .build/contract.profdata -ignore-filename-regex='Tests/.*|.*/usr/.*'
