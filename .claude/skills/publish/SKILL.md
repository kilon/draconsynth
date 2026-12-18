---
name: publish
description: Publish DraconSynth to GitHub - run all optimizations and all tests, build the packages, then git commit and git push. Use when the user says "publish", "push this", or "commit and push".
---

# Publish DraconSynth

Invoking /publish is the user's go-ahead to commit and push to `origin` (github.com/kilon/draconsynth).

1. Look at what changed: `git status --short` and `git diff --stat` (also `git diff` for small changes).
2. Write a commit message: a short imperative subject (under 70 characters) that says what changed,
   plus a body if several things changed. End it with the commit attribution lines from the system prompt.
   If the user passed text after /publish, use it as the subject.
3. Run, from the repo root (it takes about a minute):
   `tools/publish.sh "<message>"`
   It runs, in order, stopping at the first failure:
   - `tools/optimize.sh`: lossless PNG recompression, trailing whitespace, junk files
   - `tools/test.sh`: companion (Python) tests, accidental-global check, Lua tests including the whole app headless
   - `tools/build.sh`: builds all packages into dist/ (not committed) to prove packaging works
   - `git add -A`, a secrets check, commit, `git push origin <branch>`
4. If a test fails: do not commit. Show the failing lines, find the cause, fix it (or ask if the fix
   is not obvious), then run step 3 again. Never skip or weaken a test to get through.
5. If the push is rejected (remote has new commits): `git pull --rebase origin main`, re-run `tools/test.sh`, then `git push`.
6. Report: the commit hash, what was in it, the test summary line, and anything optimize.sh changed.
