# Shared safety checks for the publish*.sh scripts. Source it after REPO_DIR, APP_DIR, APP_ID,
# SOURCE_REPO and AAPT2 are set; do not run it.

die() {
  echo "$*" >&2
  exit 1
}

# Publication commits here and pushes main, so the repo has to be on main before anything is changed.
require_repo_on_main() {
  local branch
  branch=$(git -C "$REPO_DIR" symbolic-ref --short -q HEAD || true)
  [[ "$branch" == "main" ]] || die "The F-Droid repo is on '${branch:-a detached HEAD}', not main. Switch to main before publishing."
}

# The APK must come from a committed state. Records that commit as BUILD_COMMIT so the release tag
# can be tied to it. Only APP_DIR is checked, so a project in a subfolder ignores the rest of its repo.
capture_build_commit() {
  if [[ -n "$(git -C "$APP_DIR" status --porcelain -- .)" ]]; then
    die "$APP_DIR has uncommitted changes. Commit or stash them, so the release matches a commit."
  fi
  BUILD_COMMIT=$(git -C "$APP_DIR" rev-parse HEAD)
}

# An existing tag (local or on origin) has to point at BUILD_COMMIT. Call before anything is published.
check_release_tag() {
  local tag=$1 listing line remote="" local_commit
  # Captured first, so a failed ls-remote stops the script instead of looking like "no such tag".
  listing=$(git -C "$APP_DIR" ls-remote origin "refs/tags/$tag" "refs/tags/$tag^{}")
  # A peeled line (tag^{}) is the commit of an annotated tag and is listed after the tag object's own line.
  while read -r line; do
    [[ -n "$line" ]] && remote=${line%%[[:space:]]*}
  done <<< "$listing"
  REMOTE_TAG_COMMIT=$remote
  if [[ -n "$remote" && "$remote" != "$BUILD_COMMIT" ]]; then
    die "Tag $tag on origin points at ${remote:0:12}, but this build is ${BUILD_COMMIT:0:12}. Bump the version, or check out the tagged commit."
  fi
  if local_commit=$(git -C "$APP_DIR" rev-parse -q --verify "refs/tags/$tag^{commit}"); then
    [[ "$local_commit" == "$BUILD_COMMIT" ]] || die "Local tag $tag points at ${local_commit:0:12}, but this build is ${BUILD_COMMIT:0:12}. Bump the version, or check out the tagged commit."
  fi
}

# A signed tag on BUILD_COMMIT, made if it is not there already, and pushed. The release hangs off it.
push_release_tag() {
  local tag=$1 message=$2
  check_release_tag "$tag"
  # Already on origin at this commit (checked above): nothing to make or push.
  [[ -n "$REMOTE_TAG_COMMIT" ]] && return
  if ! git -C "$APP_DIR" rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    git -C "$APP_DIR" tag -s "$tag" -m "$message" "$BUILD_COMMIT"
  fi
  git -C "$APP_DIR" push -q origin "refs/tags/$tag"
}

# Adds the built APK to the F-Droid repo, signs the index and pushes main.
#   publish_to_fdroid <tag> <commit message>
# A version counts as published only once its APK is on origin/main, so a run that failed part-way
# (index, commit or push) can simply be run again. If the APK is on origin/main but the GitHub
# release for <tag> is missing, APK is pointed at the published file so the release gets the same
# bytes. If both are there, the versionCode is taken.
publish_to_fdroid() {
  local tag=$1 message=$2
  local rel="repo/${APP_ID}_${VERSION_CODE}.apk"
  TARGET="$REPO_DIR/$rel"

  git -C "$REPO_DIR" fetch -q origin main
  if git -C "$REPO_DIR" cat-file -e "origin/main:$rel" 2>/dev/null; then
    if gh release view "$tag" --repo "$SOURCE_REPO" >/dev/null 2>&1; then
      die "versionCode $VERSION_CODE is already published. Bump versionCode/versionName in app/build.gradle.kts."
    fi
    local published published_name
    published="$(mktemp -d)/${APP_ID}_${VERSION_CODE}.apk"
    git -C "$REPO_DIR" show "origin/main:$rel" > "$published"
    # Same versionCode under another versionName is a forgotten versionCode bump, not an unfinished release.
    published_name=$("$AAPT2" dump badging "$published" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p")
    if [[ "$published_name" != "$VERSION_NAME" ]]; then
      die "versionCode $VERSION_CODE is already published as $published_name. Bump versionCode in app/build.gradle.kts."
    fi
    echo "versionCode $VERSION_CODE is already in the F-Droid repo; finishing its GitHub release." >&2
    APK=$published
    return
  fi

  # Not on origin/main: anything left in repo/ by a failed run was never published, so replace it.
  mkdir -p "$REPO_DIR/repo"
  cp "$APK" "$TARGET"
  (cd "$REPO_DIR" && fdroid update)
  (
    cd "$REPO_DIR"
    git add -A
    git diff --cached --quiet || git commit -q -m "$message"
    git push -q origin main
  )
}
