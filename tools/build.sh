#!/bin/bash
# Builds every DraconSynth package into dist/ (dist/ is not committed: packages go to GitHub Releases).
#   tools/build.sh            # version from the VERSION file
#   tools/build.sh 0.2.0      # explicit version
#
# dist/DraconSynth-<v>-Linux.tar.gz     any Linux (Manjaro, Arch, Ubuntu, Fedora...): carries the LOVE 11.5 AppImage,
#                                       runs in place or installs per user with install.sh (no root needed)
# dist/DraconSynth-<v>-Windows.zip      Windows 64-bit: DraconSynth.exe (LOVE 11.5 fused with the game), no install needed
# dist/DraconSynth-<v>-PortMaster.zip   TrimUI Brick (CrossMix) via PortMaster
# dist/DraconSynth-<v>.love             the game alone, for anyone who already has LOVE 11.5 (`love DraconSynth.love`)
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
cd "$ROOT"
V="${1:-$(tr -d ' \n' < VERSION)}"
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.]+)?$ ]] || { echo "bad version: $V"; exit 1; }

LOVE_VER=11.5
LOVE_WIN_URL="https://github.com/love2d/love/releases/download/$LOVE_VER/love-$LOVE_VER-win64.zip"
LOVE_WIN_SHA256="ba6e56be2685e53c817749c4a5007f51137136fe5a3ab64920508babc2e74369"
LOVE_APPIMAGE_URL="https://github.com/love2d/love/releases/download/$LOVE_VER/love-$LOVE_VER-x86_64.AppImage"
LOVE_APPIMAGE_SHA256="65a673406431eff7167a15a032bf7a2e4ba50108e091eb7b176465831f9b5e00"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/dragonsynth"

# download once into the cache and check the checksum: fetch <url> <sha256> <file>
fetch() {
  if [ ! -f "$3" ] || ! echo "$2  $3" | sha256sum -c --quiet - 2>/dev/null; then
    echo "  downloading $(basename "$3")..."
    curl -sSfL -o "$3.part" "$1"
    echo "$2  $3.part" | sha256sum -c --quiet - || { echo "checksum mismatch: $1"; rm -f "$3.part"; exit 1; }
    mv "$3.part" "$3"
  fi
}

DIST="$ROOT/dist"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$DIST"
rm -f "$DIST"/DraconSynth-*
export TZ=UTC

# gamedata without the user's own songs / exports / samples (only their README.txt files)
copy_gamedata() {
  cp -r gamedata "$1"
  for d in songs exports samples; do
    mkdir -p "$1/$d"
    find "$1/$d" -mindepth 1 ! -name README.txt -exec rm -rf {} + 2>/dev/null || true
  done
}
# companion without its virtualenv, caches and downloaded library
copy_companion() {
  mkdir -p "$1"
  cp companion/dragon_sampler.py companion/*.sh "$1/"
  chmod +x "$1"/*.sh
}

echo "== DraconSynth $V"

# ---------------------------------------------------------------- .love
copy_gamedata "$STAGE/love"
( cd "$STAGE/love" && zip -q -9 -r -X "$DIST/DraconSynth-$V.love" . )
echo "  DraconSynth-$V.love"

# ---------------------------------------------------------------- Linux (any distribution)
mkdir -p "$CACHE"
fetch "$LOVE_APPIMAGE_URL" "$LOVE_APPIMAGE_SHA256" "$CACHE/love-$LOVE_VER-x86_64.AppImage"
fetch "$LOVE_WIN_URL" "$LOVE_WIN_SHA256" "$CACHE/love-$LOVE_VER-win64.zip"
L="$STAGE/linux/DraconSynth"
mkdir -p "$L/lib"
copy_gamedata "$L/gamedata"
copy_companion "$L/companion"
cp -r licenses README.md dragonsynth.png run-dragonsynth.sh install.sh "$L/"
cp docs/MANUAL.md "$L/MANUAL.md"
cp "$CACHE/love-$LOVE_VER-x86_64.AppImage" "$L/lib/"
chmod +x "$L/lib/love-$LOVE_VER-x86_64.AppImage"
unzip -p "$CACHE/love-$LOVE_VER-win64.zip" "love-$LOVE_VER-win64/license.txt" > "$L/licenses/LICENSE.LOVE.txt"
echo "$V" > "$L/VERSION"
chmod +x "$L/run-dragonsynth.sh" "$L/install.sh"
tar -C "$STAGE/linux" --owner=0 --group=0 --sort=name -czf "$DIST/DraconSynth-$V-Linux.tar.gz" DraconSynth
echo "  DraconSynth-$V-Linux.tar.gz"

# ---------------------------------------------------------------- Windows (fused LOVE)
WZ="$CACHE/love-$LOVE_VER-win64.zip"
unzip -q "$WZ" -d "$STAGE/win-love"
LW="$STAGE/win-love/love-$LOVE_VER-win64"
W="$STAGE/windows/DraconSynth"
mkdir -p "$W"
cat "$LW/love.exe" "$DIST/DraconSynth-$V.love" > "$W/DraconSynth.exe"
cp "$LW"/*.dll "$W/"
# the native DSP core: a fused exe loads it from its own folder (native.lua)
cp gamedata/native/dscore-windows-x64.dll "$W/"
copy_companion "$W/companion"
rm -f "$W/companion/"*.sh
cat > "$W/companion/run-sampler.bat" <<'BAT'
@echo off
rem Dragon Sampler for Windows. First time only:  py -m pip install numpy mido python-rtmidi sounddevice
cd /d "%~dp0"
py dragon_sampler.py %*
if errorlevel 1 pause
BAT
mkdir -p "$W/licenses"
cp licenses/* "$W/licenses/"
cp "$LW/license.txt" "$W/licenses/LICENSE.LOVE.txt"
cp README.md "$W/README.md"
cp docs/MANUAL.md "$W/MANUAL.md"
cat > "$W/README-Windows.txt" <<EOF
DraconSynth $V for Windows (64-bit)
====================================

Start:   double-click DraconSynth.exe   (no installation needed; keep the .dll files next to it)

Your songs, exports and samples live in your user folder:
   %APPDATA%\\dragonsynth\\songs      songs (.dsy)
   %APPDATA%\\dragonsynth\\exports    WAV exports
   %APPDATA%\\dragonsynth\\samples    put WAV/OGG/FLAC samples, SFZ folders and SF2 files here
(Type %APPDATA%\\dragonsynth into the Explorer address bar to open it.)

Keys: arrows = d-pad, X = A, Z = B, S = X, A = Y, Q/W = L1/R1, 1/2 = L2/R2,
      Enter = START, Tab = SELECT, Esc = MENU. A gamepad works too.

Autosampler (optional): install Python 3 from python.org, then once:
   py -m pip install numpy mido python-rtmidi sounddevice
and run companion\\run-sampler.bat

If Windows SmartScreen warns about an unknown publisher: More info > Run anyway
(the program is not code-signed).

DraconSynth runs on LOVE $LOVE_VER (zlib licence, see licenses\\LICENSE.LOVE.txt).
EOF
sed -i 's/$/\r/' "$W/README-Windows.txt" "$W/companion/run-sampler.bat"
( cd "$STAGE/windows" && zip -q -9 -r -X "$DIST/DraconSynth-$V-Windows.zip" DraconSynth )
echo "  DraconSynth-$V-Windows.zip"

# ---------------------------------------------------------------- PortMaster (TrimUI Brick)
# a fresh game-list screenshot of the current look (skipped when xvfb / LOVE are missing)
"$ROOT/tools/screenshot.sh" || echo "  (screenshot not updated)"
P="$STAGE/pm"
mkdir -p "$P"
cp "portmaster/DraconSynth.sh" "$P/"
cp -r portmaster/dragonsynth "$P/dragonsynth"
cp README.md "$P/dragonsynth/README.md"
cp docs/MANUAL.md "$P/dragonsynth/MANUAL.md"
copy_gamedata "$P/dragonsynth/gamedata"
# the Brick only needs the ARM64 core
rm -f "$P/dragonsynth/gamedata/native/"*x64*
chmod +x "$P/DraconSynth.sh"
( cd "$P" && zip -q -9 -r -X "$DIST/DraconSynth-$V-PortMaster.zip" "DraconSynth.sh" dragonsynth )
echo "  DraconSynth-$V-PortMaster.zip"

# ---------------------------------------------------------------- checks
unzip -tq "$DIST/DraconSynth-$V.love" >/dev/null
unzip -tq "$DIST/DraconSynth-$V-Windows.zip" >/dev/null
unzip -tq "$DIST/DraconSynth-$V-PortMaster.zip" >/dev/null
tar tzf "$DIST/DraconSynth-$V-Linux.tar.gz" >/dev/null
unzip -l "$DIST/DraconSynth-$V.love" | grep -q " main.lua$" || { echo "main.lua missing from .love"; exit 1; }
# every package carries the native DSP core for its platform (the game falls back to the slow Lua engine without it)
# (listings go to a variable first: grep -q would stop reading early and pipefail would count that as a failure)
has() { local list; list="$($1 "$2")"; grep "$3" <<< "$list" > /dev/null || { echo "$4"; exit 1; }; }
has "unzip -l" "$DIST/DraconSynth-$V-PortMaster.zip" "gamedata/native/libdscore-linux-arm64.so$" "ARM64 core missing from PortMaster zip"
has "unzip -l" "$DIST/DraconSynth-$V-Windows.zip" "DraconSynth/dscore-windows-x64.dll$" "Windows core missing"
has "tar tzf" "$DIST/DraconSynth-$V-Linux.tar.gz" "gamedata/native/libdscore-linux-x64.so$" "Linux core missing"
has "unzip -l" "$DIST/DraconSynth-$V.love" "native/libdscore-linux-x64.so$" "cores missing from .love"
( cd "$DIST" && sha256sum DraconSynth-"$V"* > "SHA256SUMS-$V.txt" )
echo "== built:"
ls -lh "$DIST" | tail -n +2
