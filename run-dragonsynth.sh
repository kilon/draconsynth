#!/bin/bash
# DraconSynth for Linux (any distribution: Manjaro, Arch, Ubuntu, Debian, Fedora, openSUSE, Mint, ...).
# Runs the very same game files as the TrimUI Brick, in a 1024x768 window (the Brick's screen; resizable).
# LOVE 11 from the system is used when it is installed, otherwise the LOVE 11.5 AppImage in lib/.
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
cd "$HERE"
mkdir -p gamedata/songs gamedata/samples gamedata/exports

say() {
  echo "$1"
  command -v notify-send >/dev/null 2>&1 && notify-send "DraconSynth" "$1"
}

if command -v love >/dev/null 2>&1; then
  case "$(love --version 2>/dev/null)" in
    *11.*) exec love "$HERE/gamedata" "$@" ;;
  esac
fi

APP="$HERE/lib/love-11.5-x86_64.AppImage"
if [ -f "$APP" ] && [ "$(uname -m)" = "x86_64" ]; then
  chmod +x "$APP" 2>/dev/null
  # without FUSE an AppImage can still run by unpacking itself first
  if "$APP" --version >/dev/null 2>&1; then exec "$APP" "$HERE/gamedata" "$@"; fi
  exec "$APP" --appimage-extract-and-run "$HERE/gamedata" "$@"
fi

if command -v love >/dev/null 2>&1; then
  echo "Note: DraconSynth is made for LOVE 11.5 (found: $(love --version 2>/dev/null)). Trying anyway."
  exec love "$HERE/gamedata" "$@"
fi
say "LOVE 11.5 is needed. Install it with your package manager (package 'love'), e.g.
  Manjaro/Arch: sudo pacman -S love      Debian/Ubuntu: sudo apt install love      Fedora: sudo dnf install love"
exit 1
