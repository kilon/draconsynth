#!/bin/bash
# Makes a GitHub release with the Linux (any distribution), Windows, TrimUI Brick (PortMaster) and .love packages.
#   tools/release.sh patch|minor|major|X.Y.Z [notes-file]
# Steps: bump VERSION -> tools/publish.sh (optimize, test, build, commit, push)
#        -> build packages for that version -> tag vX.Y.Z -> gh release create with the packages.
# Without a notes file GitHub writes the notes from the commits since the last release.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
cd "$ROOT"
ARG="${1:-}"; NOTES="${2:-}"
[ -n "$ARG" ] || { echo "usage: tools/release.sh patch|minor|major|X.Y.Z [notes-file]"; exit 1; }
command -v gh >/dev/null || { echo "GitHub CLI missing: sudo pacman -S github-cli && gh auth login"; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "not logged in: gh auth login"; exit 1; }

CUR="$(tr -d ' \n' < VERSION)"
IFS=. read -r MA MI PA <<< "${CUR%%-*}"
case "$ARG" in
  patch) V="$MA.$MI.$((PA+1))" ;;
  minor) V="$MA.$((MI+1)).0" ;;
  major) V="$((MA+1)).0.0" ;;
  *)     V="${ARG#v}" ;;
esac
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.]+)?$ ]] || { echo "bad version: $V"; exit 1; }
TAG="v$V"
git fetch -q --tags origin
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then echo "tag $TAG already exists"; exit 1; fi
[ -z "$NOTES" ] || [ -f "$NOTES" ] || { echo "notes file not found: $NOTES"; exit 1; }

echo "== releasing $TAG (was $CUR)"
echo "$V" > VERSION
tools/publish.sh "Release $TAG"
tools/build.sh "$V"

git tag -a "$TAG" -m "DraconSynth $V"
git push origin "$TAG"

PRE=(); [[ "$V" == 0.* || "$V" == *-* ]] && PRE=(--prerelease)
NOTE_ARGS=(--generate-notes); [ -n "$NOTES" ] && NOTE_ARGS=(--notes-file "$NOTES")
gh release create "$TAG" --title "DraconSynth $V" "${PRE[@]}" "${NOTE_ARGS[@]}" \
  "dist/DraconSynth-$V-Linux.tar.gz#Linux 64-bit, any distribution incl. Manjaro (tar.gz, LOVE included)" \
  "dist/DraconSynth-$V-Windows.zip#Windows 64-bit (zip)" \
  "dist/DraconSynth-$V-PortMaster.zip#TrimUI Brick (PortMaster / CrossMix, zip)" \
  "dist/DraconSynth-$V.love#LOVE 11.5 game file (.love)" \
  "dist/SHA256SUMS-$V.txt#SHA256 checksums"
gh release view "$TAG" --json url -q .url
