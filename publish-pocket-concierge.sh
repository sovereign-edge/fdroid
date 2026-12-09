#!/usr/bin/env bash
# Builds a signed Pocket Concierge release, adds it to this F-Droid repo, signs the index, and publishes to GitHub Pages.
# Also attaches the APK to a GitHub Release on the source repo. Same flow as publish.sh (Pocket Agent).
set -euo pipefail

APP_DIR="$HOME/claude/pocket-concierge"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_ID="com.pocketconcierge"
SOURCE_REPO="sovereign-edge/pocket-concierge"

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

(cd "$APP_DIR" && ./gradlew :app:assembleRelease -q)
APK="$APP_DIR/app/build/outputs/apk/release/app-release.apk"
if [[ ! -f "$APK" ]]; then
  echo "No signed release APK. Add the pocketconcierge.* signing properties to ~/.gradle/gradle.properties." >&2
  exit 1
fi

VERSION_NAME=$("$AAPT2" dump badging "$APK" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p")
VERSION_CODE=$("$AAPT2" dump badging "$APK" | sed -n "s/.*versionCode='\([^']*\)'.*/\1/p")
TAG="v$VERSION_NAME"

check_release_tag "$TAG"
publish_to_fdroid "$TAG" "Pocket Concierge $VERSION_NAME ($VERSION_CODE)"

push_release_tag "$TAG" "Pocket Concierge $VERSION_NAME"

gh release create "$TAG" "$APK#pocket-concierge-$VERSION_NAME.apk" --verify-tag \
  --repo "$SOURCE_REPO" --title "Pocket Concierge $VERSION_NAME" \
  --notes "Signed release APK. Also available in the F-Droid repo: https://fdroid.sovereignedgeinc.com/repo"

echo "Published Pocket Concierge $VERSION_NAME ($VERSION_CODE)."
