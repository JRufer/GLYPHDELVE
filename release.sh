#!/usr/bin/env bash
# Publishes the files in dist/ as a GitHub Release (needs the gh CLI, logged in).
#
#   ./release.sh            -> tag v<VERSION>-build.<N>, marked as the latest release
#   ./release.sh v0.2       -> release for an existing or new tag v0.2
#
# CI runs this after every build on main and for every pushed v* tag, so
# https://github.com/<owner>/<repo>/releases/latest always has current downloads.
set -euo pipefail
cd "$(dirname "$0")"

FILES=(dist/glyphdelve-android.apk dist/glyphdelve-windows.zip dist/glyphdelve-linux.tar.gz dist/glyphdelve.love)
for f in "${FILES[@]}"; do [ -f "$f" ] || { echo "missing $f; run ./build.sh first" >&2; exit 1; }; done

VERSION=$(sed -n 's/^local VERSION = "\([^"]*\)".*/\1/p' main.lua)
BUILD=${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || date +%s)}
TAG=${1:-${VERSION}-build.${BUILD}}
SHA=${GITHUB_SHA:-$(git rev-parse HEAD)}
REPO=${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}
DL="https://github.com/$REPO/releases/download/$TAG"

NOTES=$(mktemp)
cat > "$NOTES" <<EOF
## Downloads

| Platform | File | How to run |
|---|---|---|
| Android | [glyphdelve-android.apk]($DL/glyphdelve-android.apk) | Open the APK on your phone and allow installs from that source. If an older build is installed, uninstall it first unless releases are signed with your own key. |
| Windows | [glyphdelve-windows.zip]($DL/glyphdelve-windows.zip) | Unzip and run \`glyphdelve.exe\`. |
| Linux | [glyphdelve-linux.tar.gz]($DL/glyphdelve-linux.tar.gz) | Extract and run \`glyphdelve-linux/glyphdelve\`. |
| Any OS with LÖVE 11.5 | [glyphdelve.love]($DL/glyphdelve.love) | \`love glyphdelve.love\` |

Commit: \`${SHA:0:7}\`
EOF

if gh release view "$TAG" -R "$REPO" > /dev/null 2>&1; then
  gh release upload "$TAG" "${FILES[@]}" -R "$REPO" --clobber
else
  gh release create "$TAG" "${FILES[@]}" -R "$REPO" --target "$SHA" \
    --title "GLYPHDELVE $TAG" --notes-file "$NOTES" --generate-notes --latest
fi
rm -f "$NOTES"
echo "Released https://github.com/$REPO/releases/tag/$TAG"
