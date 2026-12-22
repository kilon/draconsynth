#!/bin/bash
# Writes the 36 demo songs (tools/make_demos.lua) with one process per song, three quarters of the CPU cores at once.
#   tools/make_demos.sh [outdir]
set -eu
cd "$(dirname "$(readlink -f "$0")")/.."
OUT="${1:-gamedata/demos}"
JOBS=$(( ($(nproc) * 3 + 3) / 4 ))
seq -w 1 36 | xargs -P "$JOBS" -I{} luajit tools/make_demos.lua "$OUT" all {} | grep -v "demo songs written" | sort
