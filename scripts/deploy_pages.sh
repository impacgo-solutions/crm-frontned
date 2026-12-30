#!/usr/bin/env bash
# Build the web app and publish it to GitHub Pages (the gh-pages branch of this repo).
#
#   bash scripts/deploy_pages.sh
#
# Needs Flutter 3.47.x on PATH (or FLUTTER=/path/to/flutter) and push rights to the repo.
# The site is served at https://<owner>.github.io/<repo>/ , so the build uses that folder as its base.
set -euo pipefail

cd "$(dirname "$0")/.."
FLUTTER="${FLUTTER:-flutter}"
REMOTE="$(git remote get-url origin)"
REPO="$(basename -s .git "$REMOTE")"
OUT="$(pwd)/build/pages"

# MSYS_NO_PATHCONV stops Git Bash on Windows from turning "/repo/" into a Windows path. The output folder is given
# relative to the repo, because Flutter's shader compiler on Windows cannot use a Git Bash path such as /c/Users/...
MSYS_NO_PATHCONV=1 "$FLUTTER" build web --release --no-web-resources-cdn --base-href "/$REPO/" -o build/pages
touch "$OUT/.nojekyll"   # serve every file as it is

# Publish the build folder as the only content of gh-pages (a fresh commit each time).
TMP="$(mktemp -d)"
cp -r "$OUT/." "$TMP/"
cd "$TMP"
git init -q -b gh-pages
git add -A
git -c commit.gpgsign=false commit -q -m "Deploy $(date -u +%Y-%m-%dT%H:%MZ)"
git push -f "$REMOTE" gh-pages
cd - >/dev/null
rm -rf "$TMP"
echo "Published. Live in a minute or two at the GitHub Pages address of this repo."
