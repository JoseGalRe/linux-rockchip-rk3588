#!/usr/bin/env bash
# Only the protected publish job may change a release.

set -euo pipefail
export LC_ALL=C

fail() {
  echo "$1" >&2
  exit 1
}

case ${SERIES:?} in
  6.1|6.12) ;;
  *) fail 'Invalid kernel selection.' ;;
esac

: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}" "${GITHUB_SHA:?}"
root=$(realpath "$(dirname "$0")/..")
targets="$root/packages/targets"
read -r series upstream name version commit source_digest revision <<< "${RELEASE_TARGETS:?Missing kernel source}"
expected=$(awk -v s="$SERIES" '$1 == s {print $1, $2, $3}' "$targets")

if [[ $RELEASE_TARGETS == *$'\n'* || "$series $upstream $name" != "$expected" ||
      $version != "$SERIES".* || ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ||
      ! $commit =~ ^[a-f0-9]{40}$ || ! $source_digest =~ ^(-|[a-f0-9]{64})$ || ! $revision =~ ^[1-9][0-9]*$ ]]; then
  fail "Invalid release target for $SERIES."
fi

# Use the same pkgver and pkgrel as the packages built from this pinned Makefile.
tag="$version-$revision"
repo="repos/$GITHUB_REPOSITORY"
ref="refs/tags/$tag"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Bind the signed packaging tree to the exact source archive resolved by Actions.
tag_type=commit
tag_sha=$GITHUB_SHA

case ${REQUIRE_SIGNED_TAG:-false} in
  true)
    pin=$(awk -v s="$series" '$1 == s {print $4, $5, $6}' "$targets")

    if [[ $source_digest == - || $pin != "$version $commit $source_digest" ]]; then
      fail "Resolved $series.y source differs from the signed packages/targets pin."
    fi

    printf '%s\n' "${ALLOWED_SIGNERS:?Missing trusted SSH signers}" > "$work/allowed_signers"

    git -C "$root" fetch --quiet --no-tags --depth=1 origin "$ref"
    tag_type=tag
    tag_sha=$(git -C "$root" rev-parse FETCH_HEAD)
    git -C "$root" cat-file tag "$tag_sha" > "$work/tag"

    # A valid signature on a different name or on a nested tag is insufficient.
    if ! head -n 3 "$work/tag" | cmp -s - <(printf 'object %s\ntype commit\ntag %s\n' "$GITHUB_SHA" "$tag"); then
      fail "Signed tag must be named $tag and point directly to $GITHUB_SHA."
    fi

    if ! git -C "$root" -c "gpg.ssh.allowedSignersFile=$work/allowed_signers" \
      -c gpg.openpgp.program=false -c gpg.x509.program=false verify-tag "$tag_sha"; then
      fail "Expected a trusted SSH signature on $tag."
    fi
    ;;
  false) ;;
  *) fail 'Invalid signed tag selection.' ;;
esac

check_tag() {
  # Matching refs returns an empty array for an unused name. Ignore longer tag names.
  tag_exists=$(
    gh api "$repo/git/matching-refs/tags/$tag" |
      jq -er --arg ref "$ref" --arg sha "$tag_sha" --arg type "$tag_type" '
        if type != "array" then error("Invalid tag lookup") end |
        map(select(.ref == $ref)) |
        if length == 0 then "no"
        elif length == 1 and .[0].object.type == $type and .[0].object.sha == $sha then "yes"
        else error("Release tag conflicts with the signed commit")
        end
      '
  )

  if [[ $tag_exists == no && ( $tag_type == tag || $state == published || ${1:-} == required ) ]]; then
    fail 'Expected a tag pointing to the signed commit.'
  fi
}

read_release() {
  # The list includes drafts for writers. Never treat a failed lookup as a missing tag.
  gh api --paginate --slurp "$repo/releases?per_page=100" |
    jq -er --arg tag "$tag" --arg sha "$GITHUB_SHA" --arg type "$tag_type" '
      def state:
        # GitHub defaults target_commitish to main when the tag already exists.
        # The verified tag object, not this default, identifies the signed commit.
        if .draft == true and .target_commitish != $sha and
           ($type != "tag" or .target_commitish != "main") then error("Draft targets a different commit")
        elif .draft == true then "draft"
        elif .draft == false and .immutable == true then "published"
        else error("Published release is not immutable")
        end;

      def checksum:
        if (.name | test("^[a-zA-Z0-9._-]+\\z") | not) then error("Invalid asset name")
        elif .state == "uploaded" and (.digest // "" | test("^sha256:[0-9a-f]{64}\\z")) then
          (.digest | ltrimstr("sha256:")) + "  " + .name
        else "incomplete  " + .name
        end;

      if type != "array" or length == 0 or any(.[]; type != "array") or
         any(.[][]; (.tag_name | type) != "string") then error("Invalid release list")
      else [.[][] | select(.tag_name == $tag)]
      end |
      if length == 0 then "missing"
      elif length != 1 then error("Ambiguous release tag")
      elif (.[0].assets | type) != "array" then error("Invalid release assets")
      else .[0] | state, (.assets[] | checksum)
      end
    ' > "$work/release"

  read -r state < "$work/release"
  tail -n +2 "$work/release" | sort > "$work/remote"
}

check_manifests() {
  local archive="linux-rockchip-rk3588-$commit.tar.gz"
  local manifest="SHA256SUMS-$series"

  if ! cmp -s release-targets.txt - <<< "$RELEASE_TARGETS"; then
    fail "Release $tag contains different kernel revisions. Increment EXTRAVERSION for a new build."
  fi

  if [[ ! -f $manifest || -L $manifest ]]; then
    fail "Missing regular file $manifest."
  fi

  # Check the exact paths before letting sha256sum open any of them.
  local release="$version-josegalre.$revision"
  printf '%s\n' \
    "$name-$tag-aarch64.pkg.tar.zst" \
    "$name-headers-$tag-aarch64.pkg.tar.zst" \
    "linux-image-${release}_${tag}_arm64.deb" \
    "linux-headers-${release}_${tag}_arm64.deb" \
    "$archive" "recipe-$series.tar.gz" "config-$series" | sort > "$work/names"

  if ! awk '
    length($1) == 64 && /^[a-f0-9]+  [a-zA-Z0-9._-]+$/ {print $2; next}
    {exit 1}
  ' "$manifest" | sort | cmp -s "$work/names" -; then
    fail "Unexpected assets in $manifest."
  fi

  if ! grep -Fxq "$source_digest  $archive" "$manifest"; then
    fail "Unexpected source digest in $manifest."
  fi

  if [[ $state != published ]]; then
    sha256sum --strict --quiet --check "$manifest"
  fi

  cat "$manifest"
  sha256sum "$manifest" release-targets.txt
}

verify_uploads() {
  if ! cmp -s "$work/expected" "$work/remote"; then
    fail "Incomplete or mismatched assets for $tag ($state). Published assets require a new version."
  fi
}

if [[ ${1:-} == inspect ]]; then
  read_release
  check_tag
  published=false

  if [[ $state == published ]]; then
    published=true
  fi

  echo "published=$published" >> "${GITHUB_OUTPUT:?}"
  exit 0
fi

if [[ ${1:-} != publish || $# != 2 ]]; then
  fail 'Usage: release.sh inspect | publish ASSETS_DIRECTORY'
fi

read_release
check_tag

# Only unpinned automatic releases defer the digest until the download.
# A retry of an immutable release skips the build and uses GitHub's asset digest.
if [[ $source_digest == - ]]; then
  source_digest=${BUILT_DIGEST:-}
  if [[ $state == published && -z $source_digest ]]; then
    source_digest=$(awk -v file="linux-rockchip-rk3588-$commit.tar.gz" '$2 == file {print $1}' "$work/remote")
  fi

  if [[ ! $source_digest =~ ^[a-f0-9]{64}$ ]]; then
    fail "Missing or invalid archive SHA-256 for $commit."
  fi

  RELEASE_TARGETS="$series $upstream $name $version $commit $source_digest $revision"
fi

options=("$tag" --repo "$GITHUB_REPOSITORY")
target=(--target "$GITHUB_SHA")

# Only automatic tags need a creation target. A signed tag already fixes the
# commit, which may be behind main by the time the ARM64 build finishes.
if [[ $tag_type == tag ]]; then
  target=()
fi

if [[ $state == published ]]; then
  # Rebuilds can differ. Compare GitHub's asset digests with the original manifests.
  mkdir "$work/published"
  cd "$work/published"
  gh release download "${options[@]}" --pattern release-targets.txt --pattern "SHA256SUMS-$series"
  check_manifests | sort > "$work/expected"
  verify_uploads

  if [[ -n ${RELEASE_NOTES:-} ]]; then
    check_tag
    gh release edit "${options[@]}" --notes="$RELEASE_NOTES"
  fi

  echo "Verified immutable release $tag."
  exit 0
fi

cd "$2"
shopt -s nullglob dotglob
files=(*)

if (( ${#files[@]} != 8 )); then
  fail "Expected eight build assets for $series."
fi

for file in "${files[@]}"; do
  if [[ $file == release-targets.txt || ! -s $file || ! -f $file || -L $file ]]; then
    fail 'Expected nonempty regular build assets.'
  fi
done

printf '%s\n' "$RELEASE_TARGETS" > release-targets.txt
trap 'rm -f -- release-targets.txt; rm -rf -- "$work"' EXIT
check_manifests | sort > "$work/expected"
check_tag

if [[ $state == missing ]]; then
  notes=${RELEASE_NOTES:-}

  if [[ -z $notes ]]; then
    notes=$(bash "$root/scripts/release-notes.sh" "$tag")
  fi

  if [[ -z $notes ]]; then
    notes="ARM64 test build from $GITHUB_SHA. Packages are unsigned. Review device tests before use."
  fi

  create=()

  if [[ $tag_type == tag ]]; then
    create+=(--verify-tag)
  fi

  gh release create "${options[@]}" "${create[@]}" "${target[@]}" --draft --prerelease \
    --title "Orange Pi 5 Plus · $tag" --notes="$notes" ./*
else
  # Do not mix an offline signing session or obsolete files into an unsigned release.
  if grep -q '  release-targets.txt$' "$work/remote" &&
     ! grep -Fxq "$(sha256sum release-targets.txt)" "$work/remote"; then
    fail 'Draft contains different kernel revisions. Review it before retrying.'
  fi

  cut -d ' ' -f3 "$work/remote" | sort > "$work/remote-names"
  printf '%s\n' * | comm -23 "$work/remote-names" - > "$work/extra"

  if [[ -s $work/extra ]]; then
    fail 'Unexpected draft assets. Review the draft manually.'
  fi

  upload=()

  while read -r digest file; do
    if ! grep -Fxq "$digest  $file" "$work/remote"; then
      upload+=("./$file")
    fi
  done < "$work/expected"

  if (( ${#upload[@]} )); then
    gh release upload "${options[@]}" --clobber "${upload[@]}"
  fi
fi

read_release

if [[ $state != draft ]]; then
  fail 'Expected a draft before publication.'
fi

verify_uploads
check_tag

if [[ $tag_exists == no ]]; then
  # Create only. A concurrent tag creation must fail instead of moving a ref.
  gh api --method POST "$repo/git/refs" -f ref="$ref" -f sha="$GITHUB_SHA" --silent
  check_tag required
fi

edit=("${target[@]}" --prerelease --draft=false)

if [[ -n ${RELEASE_NOTES:-} ]]; then
  edit+=(--notes="$RELEASE_NOTES")
fi

gh release edit "${options[@]}" "${edit[@]}"
read_release

if [[ $state != published ]]; then
  fail 'GitHub did not confirm immutable publication.'
fi

verify_uploads
check_tag
echo "Published and verified immutable release $tag."
