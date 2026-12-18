#!/bin/bash
# Installs Dragon Synth for your user: ~/.local/share/dragonsynth + a menu entry (Multimedia).
set -e
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DEST="$HOME/.local/share/dragonsynth"

if ! command -v love >/dev/null 2>&1; then
  echo "Installing LOVE (game framework) with pacman..."
  sudo pacman -S --needed love
fi

mkdir -p "$DEST"
# keep songs, samples and exports that are already there
cp -r "$HERE/gamedata" "$HERE/companion" "$HERE/licenses" "$HERE/run-dragonsynth.sh" "$HERE/README.md" "$DEST/"
chmod +x "$DEST/run-dragonsynth.sh" "$DEST/companion/"*.sh

mkdir -p "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/256x256/apps"
cp "$HERE/dragonsynth.png" "$HOME/.local/share/icons/hicolor/256x256/apps/dragonsynth.png"
cat > "$HOME/.local/share/applications/dragonsynth.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Dragon Synth
GenericName=Music Tracker
Comment=Tracker and multi-sampler (same as the TrimUI Brick version)
Exec=$DEST/run-dragonsynth.sh
Icon=dragonsynth
Terminal=false
Categories=AudioVideo;Audio;Music;
EOF
cat > "$HOME/.local/share/applications/dragon-sampler.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Dragon Sampler
Comment=Autosample hardware synths for Dragon Synth
Exec=$DEST/companion/run-sampler.sh
Icon=dragonsynth
Terminal=true
Categories=AudioVideo;Audio;Music;
EOF
update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true

echo
echo "Installed to $DEST"
echo "Start it from the menu (Multimedia > Dragon Synth) or run: $DEST/run-dragonsynth.sh"
echo "For the autosampler run once: $DEST/companion/setup-manjaro.sh"
