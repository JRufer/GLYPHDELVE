#!/usr/bin/env bash
# Builds dist/glyphdelve.love, a Windows zip (fused exe), a Linux tarball and,
# when an Android SDK is available, an Android APK (see android/build-apk.sh).
# Needs: zip, unzip, curl, and squashfs-tools (unsquashfs) for the Linux bundle.
# BUILD_ANDROID=1 forces the APK step, BUILD_ANDROID=0 skips it.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.local/bin:$PATH"
if [ -z "${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}" ] && [ -d "$HOME/Android/Sdk" ]; then
  export ANDROID_SDK_ROOT="$HOME/Android/Sdk"
fi
V=11.5
mkdir -p dist .cache
rm -rf dist/*
# Stamp the build: CI passes its run number as VERSION_CODE (the same number as the
# release tag, v0.1-build.N); a local build is stamped with the commit instead.
# main.lua shows it on the title screen. buildinfo.lua is generated, not committed.
if [ -n "${VERSION_CODE:-}" ]; then STAMP="build $VERSION_CODE"
else STAMP="local $(git rev-parse --short HEAD 2>/dev/null || echo build)"; fi
printf 'return "%s"\n' "$STAMP" > buildinfo.lua
trap 'rm -f buildinfo.lua' EXIT
# every Lua module in the repo root, so a new file can never be left out of a build
zip -q -9 dist/glyphdelve.love ./*.lua font.ttf FONT-LICENSE.txt fonts/* music/*

fetch() { [ -f ".cache/$1" ] || curl -sSL -o ".cache/$1" "https://github.com/love2d/love/releases/download/$V/$1"; }

# Windows: love.exe with the game appended, plus LÖVE's DLLs
fetch love-$V-win64.zip
rm -rf .cache/win && unzip -q .cache/love-$V-win64.zip -d .cache/win
W=dist/glyphdelve-windows
mkdir -p $W
cat .cache/win/love-$V-win64/love.exe dist/glyphdelve.love > $W/glyphdelve.exe
cp .cache/win/love-$V-win64/*.dll .cache/win/love-$V-win64/license.txt $W/
(cd dist && zip -q -r glyphdelve-windows.zip glyphdelve-windows && rm -rf glyphdelve-windows)

# Linux: LÖVE's official AppImage contents plus a launcher script
fetch love-$V-x86_64.AppImage
L=dist/glyphdelve-linux
mkdir -p $L
OFF=$(LC_ALL=C grep -aobm1 'hsqs' .cache/love-$V-x86_64.AppImage | tail -1 | cut -d: -f1)
for off in $(LC_ALL=C grep -aob 'hsqs' .cache/love-$V-x86_64.AppImage | cut -d: -f1); do
  if unsquashfs -q -o "$off" -d $L/love .cache/love-$V-x86_64.AppImage >/dev/null 2>&1; then break; fi
  rm -rf $L/love
done
cp dist/glyphdelve.love $L/
cat > $L/glyphdelve <<'S'
#!/bin/sh
# Runs the bundled LÖVE runtime; falls back to a system-wide `love` if needed.
D="$(cd "$(dirname "$0")" && pwd)"
if [ -x "$D/love/AppRun" ]; then exec "$D/love/AppRun" "$D/glyphdelve.love" "$@"; fi
exec love "$D/glyphdelve.love" "$@"
S
chmod +x $L/glyphdelve
tar -C dist -czf dist/glyphdelve-linux.tar.gz glyphdelve-linux && rm -rf $L

# Android: LÖVE for Android with the game embedded
A=${BUILD_ANDROID:-}
if [ "$A" = 1 ] || { [ -z "$A" ] && [ -n "${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}" ]; }; then
  ./android/build-apk.sh
else
  echo "Skipping Android APK (no Android SDK; set BUILD_ANDROID=1 to force)"
fi
ls -la dist
