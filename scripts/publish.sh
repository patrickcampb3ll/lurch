#!/bin/bash
# Puts dist/Lurch-<version>.dmg on GitHub as the newest release, with its part of CHANGELOG.md.
# Commit and push the tag v<version> first.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1; repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
git ls-remote --exit-code --tags origin "v$version" >/dev/null || { echo "push the tag v$version first"; exit 1; }
hdiutil verify -quiet "dist/Lurch-$version.dmg" || { echo "the disk image is damaged, or still being written"; exit 1; }
cp "dist/Lurch-$version.dmg" dist/Lurch.dmg
awk -v v="## $version" '$0==v{on=1;next} /^## /{on=0} on' CHANGELOG.md > dist/notes.md
printf '\nmacOS 13 or later. Signed and notarized. This is a beta: tell us about false alarms.\n' >> dist/notes.md
id=$(gh api "repos/$repo/releases" -f tag_name="v$version" -f name="Lurch $version" -F draft=true -F body=@dist/notes.md --jq .id)
gh release upload "v$version" dist/Lurch.dmg
gh api -X PATCH "repos/$repo/releases/$id" -F draft=false -f make_latest=true --jq .html_url
