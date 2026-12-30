#!/bin/bash
# Rebuild the checked-in kernel with Clang and LLVM's WebAssembly linker.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p ../.build/client
clang --target=wasm32 -O3 -ffreestanding -fno-builtin -Wall -Wextra -Werror -c src/kernel.c -o ../.build/client/kernel.o
link=(--no-entry --strip-all --export=__heap_base --export=ft_measure --export=ft_planar --export=ft_rgb420 --export=ft_reduce10 --export=ft_thumbnail)
if command -v wasm-ld >/dev/null; then
  wasm-ld "${link[@]}" ../.build/client/kernel.o -o public/pixels.wasm
else
  docker run --rm --network none -v "$PWD/../.build/client:/obj:ro" -v "$PWD/public:/out" \
    "${FRAMETRACE_TOOLKIT:-frametrace-local-toolkit:1}" wasm-ld "${link[@]}" /obj/kernel.o -o /out/pixels.wasm
fi
chmod 644 public/pixels.wasm
