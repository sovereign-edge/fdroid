#!/usr/bin/env bash
# Builds a signed Getaway Guide release, adds it to this F-Droid repo, signs the index, and publishes to GitHub Pages.
# Also attaches the APK and its checksum to a GitHub Release on the source repo. Same flow as publish-pocket-coach.sh.
# The app id still carries its first name, Pocket Guide.
set -euo pipefail

APP_DIR="$HOME/claude/getaway-guide"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_ID="com.sovereignedge.pocketguide"
SOURCE_REPO="frenchtoastbig7-ux/getaway-guide"

export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
AAPT2="$ANDROID_HOME/build-tools/36.0.0/aapt2"
# fdroid needs apksigner on PATH to sign and verify.
export PATH="$ANDROID_HOME/build-tools/36.0.0:$PATH"

if [[ ! -f "$REPO_DIR/config.yml" ]]; then
  echo "Run 'fdroid init' in $REPO_DIR first (creates the repo signing key)." >&2
  exit 1
fi

(cd "$APP_DIR" && ./gradlew :app:testDebugUnitTest :app:assembleRelease -q)
APK="$APP_DIR/app/build/outputs/apk/release/app-release.apk"
if [[ ! -f "$APK" ]] || ! apksigner verify "$APK" >/dev/null 2>&1; then
  echo "No signed release APK. Add the getawayguide.* signing properties to ~/.gradle/gradle.properties." >&2
  exit 1
fi

VERSION_NAME=$("$AAPT2" dump badging "$APK" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p")
VERSION_CODE=$("$AAPT2" dump badging "$APK" | sed -n "s/.*versionCode='\([^']*\)'.*/\1/p")
TARGET="$REPO_DIR/repo/${APP_ID}_${VERSION_CODE}.apk"

if [[ -f "$TARGET" ]]; then
  echo "versionCode $VERSION_CODE is already published. Bump versionCode/versionName in app/build.gradle.kts." >&2
  exit 1
fi

mkdir -p "$REPO_DIR/repo"
cp "$APK" "$TARGET"
(cd "$REPO_DIR" && fdroid update)

(cd "$REPO_DIR" && git add -A && git commit -q -m "Getaway Guide $VERSION_NAME ($VERSION_CODE)" && git push -q origin main)

OUT=$(mktemp -d)
NAMED="$OUT/getaway-guide-$VERSION_NAME.apk"
cp "$APK" "$NAMED"
(cd "$OUT" && shasum -a 256 "getaway-guide-$VERSION_NAME.apk" > "getaway-guide-$VERSION_NAME.apk.sha256")

# A signed tag, if one is not there already; the release then hangs off it.
if ! git -C "$APP_DIR" rev-parse -q --verify "refs/tags/v$VERSION_NAME" >/dev/null; then
  git -C "$APP_DIR" tag -s "v$VERSION_NAME" -m "Getaway Guide $VERSION_NAME"
fi
git -C "$APP_DIR" push -q origin "refs/tags/v$VERSION_NAME"

gh release create "v$VERSION_NAME" "$NAMED" "$NAMED.sha256" --verify-tag \
  --repo "$SOURCE_REPO" --title "Getaway Guide $VERSION_NAME" \
  --notes-file "${NOTES_FILE:-/dev/stdin}" <<NOTES
Signed release APK for Android 12 and later. Also in the F-Droid repo: https://fdroid.sovereignedgeinc.com/repo

The guide was pieced together from published write-ups and is marked where it could not be cross-checked, so parts may not match your game.

Unofficial. Not affiliated with or endorsed by Rockstar Games or Take-Two Interactive.
NOTES

echo "Published Getaway Guide $VERSION_NAME ($VERSION_CODE)."
