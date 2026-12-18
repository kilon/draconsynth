#!/bin/bash
# Installs DraconSynth for your user on any Linux: ~/.local/share/dragonsynth + a menu entry (Multimedia).
# Needs no root: the LOVE 11.5 AppImage in lib/ is used when the system has no LOVE 11.
set -e
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DEST="$HOME/.local/share/dragonsynth"

mkdir -p "$DEST"
# keep songs, samples and exports that are already there
cp -r "$HERE/gamedata" "$HERE/companion" "$HERE/licenses" "$HERE/run-dragonsynth.sh" "$HERE/README.md" "$HERE/dragonsynth.png" "$DEST/"
[ -d "$HERE/lib" ] && cp -r "$HERE/lib" "$DEST/"
chmod +x "$DEST/run-dragonsynth.sh" "$DEST/companion/"*.sh "$DEST"/lib/*.AppImage 2>/dev/null || true

mkdir -p "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/256x256/apps"
cp "$HERE/dragonsynth.png" "$HOME/.local/share/icons/hicolor/256x256/apps/dragonsynth.png"
# a stale icon cache hides new icons: refresh it (the menu entries also use the icon's full path)
gtk-update-icon-cache -f -t -q "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
cat > "$HOME/.local/share/applications/dragonsynth.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=DraconSynth
GenericName=Music Tracker
Comment=Tracker and multi-sampler (same as the TrimUI Brick version)
Exec=$DEST/run-dragonsynth.sh
Icon=$DEST/dragonsynth.png
Terminal=false
Categories=AudioVideo;Audio;Music;
DESK
cat > "$HOME/.local/share/applications/dragon-sampler.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=Dragon Sampler
Comment=Autosample hardware synths for DraconSynth
Exec=$DEST/companion/run-sampler.sh
Icon=$DEST/dragonsynth.png
Terminal=true
Categories=AudioVideo;Audio;Music;
DESK
update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true

echo
echo "Installed to $DEST"
echo "Start it from the menu (Multimedia > DraconSynth) or run: $DEST/run-dragonsynth.sh"
echo "For the autosampler run once: $DEST/companion/setup-manjaro.sh (Manjaro/Arch; on other distros install"
echo "python3 with numpy, mido, python-rtmidi and sounddevice)"
