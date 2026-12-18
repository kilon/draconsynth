#!/bin/bash
# One-time setup of Dragon Sampler on Manjaro / Arch.
# Installs system libraries with pacman and the Python packages in a private virtual environment
# (Manjaro does not allow pip to install into the system Python).
set -e
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"

echo "Installing system packages (python, portaudio for audio input, alsa/jack for MIDI)..."
sudo pacman -S --needed python python-pip portaudio alsa-lib

echo "Creating Python environment in $HERE/.venv ..."
python -m venv "$HERE/.venv"
"$HERE/.venv/bin/pip" install --upgrade pip
"$HERE/.venv/bin/pip" install numpy mido python-rtmidi sounddevice

echo
echo "Done. Connect the synth (USB MIDI) and your audio interface, then run:"
echo "  $HERE/run-sampler.sh --list      (shows MIDI outputs and audio inputs)"
echo "  $HERE/run-sampler.sh             (waits for the Brick / desktop Dragon Synth)"
