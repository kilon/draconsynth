---
name: release
description: Make a GitHub release of DraconSynth with downloadable packages for Linux/Manjaro, Windows, the TrimUI Brick (PortMaster) and a .love file. Use when the user asks for a release, a new version, or downloadable builds.
---

# Release DraconSynth

Invoking /release is the user's go-ahead to commit, push, tag and publish a GitHub release.

1. Pick the version. The argument can be `patch`, `minor`, `major` or `X.Y.Z`; with no argument use `patch`.
   Current version: `cat VERSION`. Versions starting with 0. are marked pre-release.
2. Write release notes for players (not developers) to
   `/tmp/claude-*/.../scratchpad/notes-vX.Y.Z.md` (your scratchpad), from
   `git log $(git describe --tags --abbrev=0 2>/dev/null || git rev-list --max-parents=0 HEAD)..HEAD --oneline`:
   - "What's new" bullets in plain words
   - "Downloads" table:
     | File | For |
     |---|---|
     | DraconSynth-X.Y.Z-Linux.tar.gz | Manjaro / Arch / Linux: unpack, run `./install.sh` (installs LOVE 11.5 with pacman, adds menu entries) or `./run-dragonsynth.sh` |
     | DraconSynth-X.Y.Z-Windows.zip | Windows 64-bit: unzip, run DraconSynth.exe |
     | DraconSynth-X.Y.Z-PortMaster.zip | TrimUI Brick: copy into PortMaster's autoinstall folder |
     | DraconSynth-X.Y.Z.love | any system with LOVE 11.5: `love DraconSynth-X.Y.Z.love` |
3. Run: `tools/release.sh <version> <notes-file>`
   It bumps VERSION, runs tools/publish.sh (optimize, all tests, build, commit "Release vX.Y.Z", push),
   builds the packages, tags vX.Y.Z, pushes the tag and creates the GitHub release with all packages
   and SHA256SUMS attached.
4. If tests fail, nothing is tagged or released: fix the cause and run it again.
   If it fails after the tag was pushed, re-run only the remaining step (`gh release create ...` as in
   tools/release.sh); never delete or move a published tag without asking.
5. Report the release URL and the list of attached files.
