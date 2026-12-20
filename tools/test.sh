#!/bin/bash
# Runs every DraconSynth test. Exit code 0 = all passed.
#   tools/test.sh
# 1. companion (Python): note helpers, trim/loop, WAV/SFZ/SF2 writers, HTTP API in --simulate mode
# 2. Lua: syntax of every file, no accidental globals, song model, engine, effects, SFZ/SF2 loading
#    (of the files the companion just wrote), and the whole app run headless through every screen.
set -u
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
cd "$ROOT"
FIX="$(mktemp -d)"
trap 'rm -rf "$FIX"' EXIT
fail=0

PY="$ROOT/companion/.venv/bin/python"; [ -x "$PY" ] || PY="$(command -v python3)"
LUA="$(command -v luajit || true)"
if [ -z "$LUA" ]; then echo "luajit is needed for the tests: sudo pacman -S luajit"; exit 1; fi

echo "== companion tests"
"$PY" -I "$ROOT/tests/test_companion.py" "$FIX" || fail=1

echo "== test modules (MOD, S3M, XM, IT) for the importer"
"$PY" -I "$ROOT/tests/make_modules.py" "$FIX/songs" && echo "  ok   written" || fail=1

echo "== native DSP core"
if [ native/dscore.c -nt gamedata/native/libdscore-linux-x64.so ] || [ ! -f gamedata/native/libdscore-linux-x64.so ]; then
  if command -v clang >/dev/null; then native/build.sh >/dev/null && echo "  ok   rebuilt" || { echo "  FAIL native/build.sh"; fail=1; }
  else echo "  FAIL native/dscore.c changed but clang is missing (sudo pacman -S clang lld)"; fail=1; fi
else echo "  ok   up to date"; fi

echo "== accidental globals (gamedata/*.lua)"
g=0
for f in gamedata/*.lua; do
  out="$("$LUA" -bl "$f" | grep -o 'GSET.*' || true)"
  if [ -n "$out" ]; then echo "  FAIL $f writes a global: $out"; g=1; fi
done
[ $g = 0 ] && echo "  ok   none" || fail=1

echo "== lua tests"
"$LUA" tests/run.lua "$FIX" || fail=1

echo
if [ $fail = 0 ]; then echo "ALL TESTS PASSED"; else echo "TESTS FAILED"; fi
exit $fail
