#!/bin/bash
# Dragon Synth - tracker for the TrimUI Brick (PortMaster port, LOVE 11.5)

XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}

if [ -d "/opt/system/Tools/PortMaster/" ]; then
  controlfolder="/opt/system/Tools/PortMaster"
elif [ -d "/opt/tools/PortMaster/" ]; then
  controlfolder="/opt/tools/PortMaster"
elif [ -d "$XDG_DATA_HOME/PortMaster/" ]; then
  controlfolder="$XDG_DATA_HOME/PortMaster"
else
  controlfolder="/roms/ports/PortMaster"
fi

source $controlfolder/control.txt

[ -f "${controlfolder}/mod_${CFW_NAME}.txt" ] && source "${controlfolder}/mod_${CFW_NAME}.txt"

get_controls

GAMEDIR=/$directory/ports/dragonsynth
CONFDIR="$GAMEDIR/conf/"

mkdir -p "$GAMEDIR/conf"
mkdir -p "$GAMEDIR/gamedata/songs" "$GAMEDIR/gamedata/samples" "$GAMEDIR/gamedata/exports"
cd $GAMEDIR

> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1

export XDG_DATA_HOME="$CONFDIR"
export SDL_GAMECONTROLLERCONFIG="$sdl_controllerconfig"
export DRAGONSYNTH_FULLSCREEN=1

if [ ! -f "$controlfolder/runtimes/love_11.5/love.txt" ]; then
  echo "Dragon Synth: the LOVE 11.5 runtime was not found in $controlfolder/runtimes."
  echo "Update PortMaster (or install any LOVE-based port from it once) and try again."
  pm_finish
  exit 1
fi

source $controlfolder/runtimes/"love_11.5"/love.txt

$GPTOKEYB "$LOVE_GPTK" &
pm_platform_helper "$LOVE_BINARY"
$LOVE_RUN "$GAMEDIR/gamedata"

pm_finish
