#!/bin/bash
# Starts Dragon Sampler. Instruments are written to companion/DragonLibrary.
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
PY="$HERE/.venv/bin/python"
[ -x "$PY" ] || PY="$(command -v python3)"
exec "$PY" "$HERE/dragon_sampler.py" "$@"
