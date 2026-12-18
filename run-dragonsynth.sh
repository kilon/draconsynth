#!/bin/bash
# Dragon Synth for Manjaro / Arch (XFCE or any desktop).
# Runs the very same game files as the TrimUI Brick, in a fixed 1024x768 window (the Brick's screen).
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
cd "$HERE"

if ! command -v love >/dev/null 2>&1; then
  msg="LOVE is not installed. Install it with:  sudo pacman -S love"
  echo "$msg"
  command -v notify-send >/dev/null 2>&1 && notify-send "Dragon Synth" "$msg"
  exit 1
fi

ver="$(love --version 2>/dev/null)"
case "$ver" in
  *11.*) ;;
  *) echo "Note: Dragon Synth is made for LOVE 11.5 (found: ${ver:-unknown}). It may still work." ;;
esac

mkdir -p gamedata/songs gamedata/samples gamedata/exports
exec love "$HERE/gamedata" "$@"
