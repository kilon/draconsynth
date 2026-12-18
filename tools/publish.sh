#!/bin/bash
# Optimize, test, build, then commit everything and push to GitHub.
#   tools/publish.sh "Commit message"
# Stops before committing if any test or the build fails.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
cd "$ROOT"
MSG="${1:-}"
[ -n "$MSG" ] || { echo 'usage: tools/publish.sh "Commit message"'; exit 1; }

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
git remote get-url origin >/dev/null || { echo "no 'origin' remote"; exit 1; }

echo "######## 1/4 optimize"; tools/optimize.sh
echo "######## 2/4 test";     tools/test.sh
echo "######## 3/4 build";    tools/build.sh
echo "######## 4/4 commit + push ($BRANCH)"

git add -A
# refuse to publish anything that looks like a secret
bad="$(git diff --cached --name-only | grep -Ei '(^|/)(\.env(\..*)?|.*\.pem|.*\.key|id_rsa.*|id_ed25519.*|credentials.*\.json|settings\.local\.json)$' || true)"
if [ -n "$bad" ]; then
  git reset -q
  echo "Refusing to commit files that may contain secrets:"; echo "$bad"; exit 1
fi

if git diff --cached --quiet; then
  echo "nothing new to commit"
else
  git diff --cached --stat
  git commit -q -m "$MSG"
  echo "committed $(git rev-parse --short HEAD)"
fi
git push origin "HEAD:$BRANCH"
echo "published: $(git remote get-url origin) ($BRANCH @ $(git rev-parse --short HEAD))"
