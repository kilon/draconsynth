#!/bin/bash
# Safe, lossless clean-ups before publishing. Never changes how the app behaves.
#   tools/optimize.sh
# - PNG images recompressed losslessly (oxipng if installed, else Pillow; pixels are verified identical)
# - trailing whitespace removed and a final newline ensured in .lua/.py/.sh/.md files
# - Python caches and editor junk removed
set -eu
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
cd "$ROOT"

echo "== PNG (lossless)"
mapfile -t pngs < <(git ls-files '*.png')
if command -v oxipng >/dev/null 2>&1; then
  oxipng -q -o 4 --strip safe "${pngs[@]}"
  echo "  oxipng: ${#pngs[@]} files"
else
  python3 -I - "${pngs[@]}" <<'PY'
import os, sys, io
try:
    from PIL import Image
except ImportError:
    print("  skipped: install oxipng (sudo pacman -S oxipng) or python-pillow"); sys.exit(0)
saved = 0
for p in sys.argv[1:]:
    with Image.open(p) as im:
        im.load(); src = im.copy(); info = {k: v for k, v in im.info.items() if k in ("transparency", "dpi", "gamma")}
    buf = io.BytesIO(); src.save(buf, "PNG", optimize=True, **info)
    with Image.open(io.BytesIO(buf.getvalue())) as chk:
        same = chk.convert("RGBA").tobytes() == src.convert("RGBA").tobytes()
    if same and buf.tell() < os.path.getsize(p):
        saved += os.path.getsize(p) - buf.tell()
        open(p, "wb").write(buf.getvalue())
print("  pillow: %d files, %d bytes saved (install oxipng for better results)" % (len(sys.argv) - 1, saved))
PY
fi

echo "== whitespace"
n=0
while IFS= read -r f; do
  [ -f "$f" ] || continue
  before="$(md5sum < "$f")"
  sed -i -e 's/[ \t]*$//' "$f"
  [ -n "$(tail -c1 "$f")" ] && echo >> "$f"
  [ "$before" != "$(md5sum < "$f")" ] && { echo "  fixed $f"; n=$((n+1)); }
done < <(git ls-files '*.lua' '*.py' '*.sh' '*.md' 'tools/*' 'portmaster/*.sh')
echo "  $n files changed"

echo "== junk"
find . -path ./.git -prune -o \( -name '__pycache__' -o -name '*.pyc' -o -name '.DS_Store' -o -name '*~' \) -print -exec rm -rf {} + 2>/dev/null || true
echo "  done"
