#!/usr/bin/env bash
# Builds a signed Shepherd's Path release, adds it to this F-Droid repo, signs the index, and publishes to GitHub Pages.
# Also attaches the APK and its checksum to a GitHub Release on the source repo. Same flow as publish-getaway-guide.sh.
set -euo pipefail

APP_DIR="$HOME/claude/shepherds-path"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_ID="com.sovereignedge.shepherdspath"
SOURCE_REPO="sovereign-edge/shepherds-path"

export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
AAPT2="$ANDROID_HOME/build-tools/36.0.0/aapt2"
# fdroid needs apksigner on PATH to sign and verify.
export PATH="$ANDROID_HOME/build-tools/36.0.0:$PATH"

if [[ ! -f "$REPO_DIR/config.yml" ]]; then
  echo "Run 'fdroid init' in $REPO_DIR first (creates the repo signing key)." >&2
  exit 1
fi

source "$REPO_DIR/publish-common.sh"
require_repo_on_main
capture_build_commit

(cd "$APP_DIR" && ./gradlew :app:testDebugUnitTest :app:assembleRelease -q)
APK="$APP_DIR/app/build/outputs/apk/release/app-release.apk"
if [[ ! -f "$APK" ]] || ! apksigner verify "$APK" >/dev/null 2>&1; then
  echo "No signed release APK. Add the shepherdspath.* signing properties to ~/.gradle/gradle.properties." >&2
  exit 1
fi

VERSION_NAME=$("$AAPT2" dump badging "$APK" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p")
VERSION_CODE=$("$AAPT2" dump badging "$APK" | sed -n "s/.*versionCode='\([^']*\)'.*/\1/p")
TAG="v$VERSION_NAME"

check_release_tag "$TAG"
publish_to_fdroid "$TAG" "Shepherd's Path $VERSION_NAME ($VERSION_CODE)"

OUT=$(mktemp -d)
NAMED="$OUT/shepherds-path-$VERSION_NAME.apk"
cp "$APK" "$NAMED"
(cd "$OUT" && shasum -a 256 "shepherds-path-$VERSION_NAME.apk" > "shepherds-path-$VERSION_NAME.apk.sha256")

push_release_tag "$TAG" "Shepherd's Path $VERSION_NAME"

gh release create "$TAG" "$NAMED" "$NAMED.sha256" --verify-tag \
  --repo "$SOURCE_REPO" --title "Shepherd's Path $VERSION_NAME" \
  --notes-file "${NOTES_FILE:-/dev/stdin}" <<NOTES
Signed release APK for Android 12 and later. Also in the F-Droid repo: https://fdroid.sovereignedgeinc.com/repo

Covers the base game, the free updates and the Woolhaven expansion. The guide is in our own words and the app contains no game artwork.

Unofficial. Not affiliated with, endorsed by or sponsored by Massive Monster or Devolver Digital.
NOTES

echo "Published Shepherd's Path $VERSION_NAME ($VERSION_CODE)."
