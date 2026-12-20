#!/bin/bash
# Renders DraconSynth off-screen (xvfb) and writes the game-list screenshot shown by the Brick / PortMaster:
#   portmaster/dragonsynth/screenshot.png   (Brick layout, 1024x768, demo 01 playing on the pattern screen)
#   tools/screenshot.sh [outdir] [shots]    other screens: shots = "instrument:A.screens.instrument.setPage(2),..."
# Needs xvfb-run and LOVE 11.5 (`love`, or the AppImage tools/build.sh caches). tools/build.sh runs it.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/dragonsynth"
LOVE=""
if [ -x "$CACHE/love-11.5-x86_64.AppImage" ]; then LOVE="$CACHE/love-11.5-x86_64.AppImage --appimage-extract-and-run"
elif command -v love >/dev/null; then LOVE="love"; fi
if [ -z "$LOVE" ] || ! command -v xvfb-run >/dev/null; then echo "screenshot: needs xvfb-run and LOVE 11.5, skipped"; exit 2; fi
OUT="${1:-}"
DEFAULT_SHOTS="pattern:A.engine:play(unpack({'song'; 3}))"     # demo 01 playing, order 3
SHOTS="${2:-$DEFAULT_SHOTS}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cp -r "$ROOT/gamedata" "$TMP/game"
rm -rf "$TMP/game/songs/"* "$TMP/game/exports/"* 2>/dev/null || true
sed -i 's/t.identity = "dragonsynth"/t.identity = "dragonsynth-shots"/' "$TMP/game/conf.lua"
mv "$TMP/game/main.lua" "$TMP/game/main_real.lua"
cp "$ROOT/tools/shot/main.lua" "$TMP/game/main.lua"
mkdir -p "$TMP/out"
DS_OUT="$TMP/out" DS_BIG=1 DS_SHOTS="$SHOTS" DRACONSYNTH_DEV= timeout 120 \
  xvfb-run -a -s "-screen 0 1024x768x24" $LOVE "$TMP/game" > "$TMP/log" 2>&1 || { tail -5 "$TMP/log"; true; }
if [ -n "$OUT" ]; then mkdir -p "$OUT"; cp "$TMP/out/"*.png "$OUT/"; ls "$OUT"; exit 0; fi
[ -f "$TMP/out/1_pattern.png" ] || { echo "screenshot: rendering failed"; exit 1; }
cp "$TMP/out/1_pattern.png" "$ROOT/portmaster/dragonsynth/screenshot.png"
echo "  screenshot: portmaster/dragonsynth/screenshot.png"
