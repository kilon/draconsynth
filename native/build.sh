#!/bin/bash
# Builds the native DSP core (native/dscore.c) for every platform into gamedata/native/ with clang + lld alone:
#   libdscore-linux-x64.so    desktop Linux
#   libdscore-linux-arm64.so  TrimUI Brick (KNULLI / PortMaster, aarch64)
#   dscore-windows-x64.dll    Windows 64-bit
# Freestanding (no libc / libm), so no cross sysroots are needed. The game falls back to the Lua engine when the
# library for its platform is missing. Run after changing dscore.c (tools/test.sh does it when the source is newer).
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
SRC="$ROOT/native/dscore.c"
OUT="$ROOT/gamedata/native"
mkdir -p "$OUT"
CC="${CC:-clang}"
FLAGS=(-std=c99 -O2 -ffreestanding -fno-builtin -fno-math-errno -fno-stack-protector -fno-exceptions
       -fno-asynchronous-unwind-tables -fvisibility=hidden -nostdlib -fuse-ld=lld -Wall -Wno-unused-function)

"$CC" --target=x86_64-linux-gnu "${FLAGS[@]}" -fPIC -shared -Wl,--build-id=none -Wl,-s -o "$OUT/libdscore-linux-x64.so" "$SRC"
"$CC" --target=aarch64-linux-gnu "${FLAGS[@]}" -fPIC -shared -Wl,--build-id=none -Wl,-s -o "$OUT/libdscore-linux-arm64.so" "$SRC"
"$CC" --target=x86_64-pc-windows-msvc "${FLAGS[@]}" -shared -Wl,/noentry -Wl,/nodefaultlib -o "$OUT/dscore-windows-x64.dll" "$SRC"
rm -f "$OUT"/*.lib "$OUT"/*.exp "$OUT"/*.pdb

# a freestanding library must not need anything from outside
for f in "$OUT"/*.so; do
  if llvm-nm -D --undefined-only "$f" 2>/dev/null | grep -q .; then
    echo "undefined symbols in $f:"; llvm-nm -D --undefined-only "$f"; exit 1
  fi
done
ls -l "$OUT"
