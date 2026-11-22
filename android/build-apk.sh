#!/usr/bin/env bash
# Builds dist/glyphdelve-android.apk by embedding dist/glyphdelve.love in
# LÖVE for Android (love-android 11.5) and signing the result.
#
# Needs: git, JDK 17, an Android SDK (ANDROID_SDK_ROOT or ANDROID_HOME) with
# NDK 25.2.9519653, platform 34 and build-tools installed. ./build.sh calls this.
#
# Signing: set ANDROID_KEYSTORE (path), ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS
# and optionally ANDROID_KEY_PASSWORD to sign with your own key. Without them a
# local key is created in .cache/ and reused, which is fine for sideloading but
# means installs signed with a different key must be uninstalled first.
set -euo pipefail
cd "$(dirname "$0")/.."

LOVE_ANDROID_TAG=11.5
APP_ID=${APP_ID:-com.jrufer.glyphdelve}
APP_NAME=${APP_NAME:-GLYPHDELVE}
VERSION_NAME=${VERSION_NAME:-$(sed -n 's/^local VERSION = "v\{0,1\}\([^"]*\)".*/\1/p' main.lua)}
# Android versionCode is the commit count on every machine (local and CI), so a
# PC build and a GitHub build of the same commit match and either can be installed
# over the other. (VERSION_CODE from CI is the run number; it only stamps the title.)
ANDROID_VERSION_CODE=${ANDROID_VERSION_CODE:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}
SDK=${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}
if [ -z "$SDK" ] && [ -d "$HOME/Android/Sdk" ]; then SDK="$HOME/Android/Sdk"; fi
[ -n "$SDK" ] || { echo "ANDROID_SDK_ROOT/ANDROID_HOME is not set" >&2; exit 1; }
if [ -z "${JAVA_HOME:-}" ]; then
  for j in /usr/lib/jvm/java-17-openjdk "$HOME/.local/jdk17"; do
    if [ -x "$j/bin/java" ]; then export JAVA_HOME="$j"; break; fi
  done
fi
if [ -n "${JAVA_HOME:-}" ]; then export PATH="$JAVA_HOME/bin:$PATH"; fi
export PATH="$HOME/.local/bin:$PATH"
# Use dist/glyphdelve.love as ./build.sh made it (with its build stamp), but
# rebuild it when it is missing or older than any game file: run on its own
# after a code change, this script must never package a stale game.
if [ ! -f dist/glyphdelve.love ] || [ -n "$(find ./*.lua font.ttf fonts music -newer dist/glyphdelve.love -print -quit)" ]; then
  echo "dist/glyphdelve.love is missing or older than the sources: rebuilding it"
  mkdir -p dist .cache
  rm -f dist/glyphdelve.love
  zip -q -9 dist/glyphdelve.love ./*.lua font.ttf FONT-LICENSE.txt fonts/* music/*
fi
export ANDROID_SDK_ROOT=$SDK

LA=.cache/love-android-$LOVE_ANDROID_TAG
if [ ! -f "$LA/love/src/jni/love/src/love.cpp" ]; then
  rm -rf "$LA"
  git clone --quiet --depth 1 --branch "$LOVE_ANDROID_TAG" --recurse-submodules --shallow-submodules \
    https://github.com/love2d/love-android "$LA"
fi

# game + identity
# The game goes in loose (assets/main.lua, ...), not as assets/game.love:
# love-android 11.5's embed flavor never flags game.love for loading
# (GameActivity only sets needToCopyGameInArchive in the non-embed path), so a
# game.love-only APK boots to the "No Game" screen. Loose files are mounted
# straight from the APK by the native side instead.
rm -rf "$LA/app/src/embed/assets" && mkdir -p "$LA/app/src/embed/assets"
unzip -q dist/glyphdelve.love -d "$LA/app/src/embed/assets"
cp -r android/res/. "$LA/app/src/main/res/"
P="$LA/gradle.properties"
sed -i -e '/^#\{0,1\}app\.name=/d' -e '/^app\.name_byte_array=/d' \
       -e '/^app\.application_id=/d' -e '/^app\.orientation=/d' \
       -e '/^app\.version_code=/d' -e '/^app\.version_name=/d' "$P"
cat >> "$P" <<EOF
app.name=$APP_NAME
app.application_id=$APP_ID
app.orientation=sensorLandscape
app.version_code=$ANDROID_VERSION_CODE
app.version_name=$VERSION_NAME
EOF

# Foldables: let the activity be resized instead of letterboxed/restarted when
# the screen changes (Galaxy Fold folding/unfolding), and handle density and
# size changes in place so a run isn't lost to an activity restart.
M="$LA/app/src/main/AndroidManifest.xml"
git -C "$LA" checkout -q -- app/src/main/AndroidManifest.xml
sed -i -e 's/android:resizeableActivity="false"/android:resizeableActivity="true"/' \
       -e 's/android:configChanges="[^"]*"/android:configChanges="orientation|screenSize|smallestScreenSize|screenLayout|density|uiMode|keyboard|keyboardHidden|navigation"/' "$M"
grep -q 'resizeableActivity="true"' "$M" && grep -q 'density|uiMode' "$M" \
  || { echo "could not patch $M for foldables" >&2; exit 1; }

# Audio after backgrounding: Android closes an idle app's audio stream after a
# few minutes in the background, and OpenAL Soft's Oboe backend can't restart
# a closed stream, so the device is marked dead and the game is silent on
# return. The patch reopens the stream on resume, and also when headphones,
# Bluetooth or a route change close it mid-game.
OBOE=love/src/jni/openal-soft/alc/backends/oboe.cpp
git -C "$LA" checkout -q -- "$OBOE"
git -C "$LA" apply "$PWD/android/patches/openal-oboe-reopen-stream.patch" \
  || { echo "could not patch $OBOE" >&2; exit 1; }

(cd "$LA" && ./gradlew --no-daemon --quiet assembleEmbedNoRecordRelease)
UNSIGNED=$(find "$LA/app/build/outputs/apk/embedNoRecord/release" -name '*.apk' | head -1)
[ -n "$UNSIGNED" ] || { echo "gradle produced no apk" >&2; exit 1; }

BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)
if [ -z "${ANDROID_KEYSTORE:-}" ]; then
  ANDROID_KEYSTORE=.cache/glyphdelve-local.keystore
  if [ ! -f "$ANDROID_KEYSTORE" ]; then
    echo "No ANDROID_KEYSTORE given; creating a local signing key at $ANDROID_KEYSTORE"
    keytool -genkeypair -keystore "$ANDROID_KEYSTORE" -storepass "${ANDROID_KEYSTORE_PASSWORD:-glyphdelve}" \
      -alias "${ANDROID_KEY_ALIAS:-glyphdelve}" -keypass "${ANDROID_KEY_PASSWORD:-glyphdelve}" -keyalg RSA -keysize 2048 \
      -validity 10000 -dname "CN=GLYPHDELVE" >/dev/null 2>&1
  fi
fi
ANDROID_KEYSTORE_PASSWORD=${ANDROID_KEYSTORE_PASSWORD:-glyphdelve}
ANDROID_KEY_ALIAS=${ANDROID_KEY_ALIAS:-glyphdelve}
ANDROID_KEY_PASSWORD=${ANDROID_KEY_PASSWORD:-$ANDROID_KEYSTORE_PASSWORD}
"$BT/zipalign" -f -p 4 "$UNSIGNED" dist/glyphdelve-android-aligned.apk
"$BT/apksigner" sign --ks "$ANDROID_KEYSTORE" --ks-pass "pass:$ANDROID_KEYSTORE_PASSWORD" \
  --ks-key-alias "$ANDROID_KEY_ALIAS" --key-pass "pass:$ANDROID_KEY_PASSWORD" \
  --out dist/glyphdelve-android.apk dist/glyphdelve-android-aligned.apk
rm -f dist/glyphdelve-android-aligned.apk dist/glyphdelve-android.apk.idsig
"$BT/apksigner" verify dist/glyphdelve-android.apk
# guard against shipping an APK that boots to "No Game"
unzip -l dist/glyphdelve-android.apk | grep ' assets/main.lua$' >/dev/null \
  || { echo "APK has no assets/main.lua" >&2; exit 1; }
echo "Built dist/glyphdelve-android.apk ($APP_ID $VERSION_NAME, code $ANDROID_VERSION_CODE)"
