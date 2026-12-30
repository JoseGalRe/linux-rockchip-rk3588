#!/usr/bin/env bash
# Only the protected publish job may change a release.

set -euo pipefail
export LC_ALL=C

fail() {
  echo "$1" >&2
  exit 1
}

if [[ ! ${TAG:-} =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  fail 'Invalid release tag.'
fi

case ${SERIES:?} in
  6.1|6.12) selected=("$SERIES") ;;
  both) selected=(6.12 6.1) ;;
  *) fail 'Invalid kernel selection.' ;;
esac

: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}" "${GITHUB_SHA:?}"
repo="repos/$GITHUB_REPOSITORY"
ref="refs/tags/$TAG"
targets=$(realpath "$(dirname "$0")/../packages/targets")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

check_tag() {
  # Matching refs returns an empty array for an unused name. Ignore longer tag names.
  tag_exists=$(
    gh api "$repo/git/matching-refs/tags/$TAG" |
      jq -er --arg ref "$ref" --arg sha "$GITHUB_SHA" '
        if type != "array" then error("Invalid tag lookup") end |
        map(select(.ref == $ref)) |
        if length == 0 then "no"
        elif length == 1 and .[0].object.type == "commit" and .[0].object.sha == $sha then "yes"
        else error("Release tag conflicts with the signed commit")
        end
      '
  )

  if [[ $tag_exists == no && ( $state == published || ${1:-} == required ) ]]; then
    fail 'Expected a tag pointing to the signed commit.'
  fi
}

read_release() {
  # The list includes drafts for writers. Never treat a failed lookup as a missing tag.
  gh api --paginate --slurp "$repo/releases?per_page=100" |
    jq -er --arg tag "$TAG" --arg sha "$GITHUB_SHA" '
      def state:
        if .draft == true and .target_commitish != $sha then error("Draft targets a different commit")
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
  local series name version commit digest archive manifest revision upstream expected row

  if [[ $(awk 'END {print NR}' release-targets.txt) != "${#selected[@]}" ]]; then
    fail 'Release targets do not match the selected series.'
  fi

  for series in "${selected[@]}"; do
    row=$(awk -v s="$series" '$1 == s {print}' release-targets.txt)
    read -r _ upstream name version commit digest revision <<< "$row"
    expected=$(awk -v s="$series" '$1 == s {print $1, $2, $3}' "$targets")

    if [[ "$series $upstream $name" != "$expected" || $version != "$series".* ||
          ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! $commit =~ ^[a-f0-9]{40}$ ||
          ! $digest =~ ^[a-f0-9]{64}$ || ! $revision =~ ^[1-9][0-9]*$ ]]; then
      fail "Invalid release target for $series."
    fi

    archive="linux-rockchip-rk3588-$commit.tar.gz"
    manifest="SHA256SUMS-$series"

    if [[ ! -f $manifest || -L $manifest ]]; then
      fail "Missing regular file $manifest."
    fi

    # Check the exact paths before letting sha256sum open any of them.
    printf '%s\n' "$name-$version-$revision-aarch64.pkg.tar.zst" \
      "$name-headers-$version-$revision-aarch64.pkg.tar.zst" \
      "$archive" "recipe-$series.tar.gz" "config-$series" | sort > "$work/names"

    if ! awk '
      length($1) == 64 && /^[a-f0-9]+  [a-zA-Z0-9._-]+$/ {print $2; next}
      {exit 1}
    ' "$manifest" | sort | cmp -s "$work/names" -; then
      fail "Unexpected assets in $manifest."
    fi

    if ! grep -Fxq "$digest  $archive" "$manifest"; then
      fail "Unexpected source digest in $manifest."
    fi

    if [[ $state != published ]]; then
      sha256sum --strict --quiet --check "$manifest"
    fi

    cat "$manifest"
    sha256sum "$manifest"
  done

  sha256sum release-targets.txt
}

verify_uploads() {
  if ! cmp -s "$work/expected" "$work/remote"; then
    fail "Incomplete or mismatched assets for $TAG ($state). Published assets require a new version."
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
options=("$TAG" --repo "$GITHUB_REPOSITORY")

if [[ $state == published ]]; then
  # Rebuilds can differ. Compare GitHub's asset digests with the original manifests.
  mkdir "$work/published"
  cd "$work/published"
  patterns=(--pattern release-targets.txt)

  for series in "${selected[@]}"; do
    patterns+=(--pattern "SHA256SUMS-$series")
  done

  gh release download "${options[@]}" "${patterns[@]}"
  check_manifests | sort > "$work/expected"
  verify_uploads

  if [[ -n ${RELEASE_NOTES:-} ]]; then
    check_tag
    gh release edit "${options[@]}" --notes="$RELEASE_NOTES"
  fi

  echo "Verified immutable release $TAG."
  exit 0
fi

cd "$2"
shopt -s nullglob dotglob
files=(*)

if (( ${#files[@]} != 6 * ${#selected[@]} )); then
  fail 'Expected six build assets per selected kernel series.'
fi

for file in "${files[@]}"; do
  if [[ $file == release-targets.txt || ! -s $file || ! -f $file || -L $file ]]; then
    fail 'Expected nonempty regular build assets.'
  fi
done

printf '%s\n' "${RELEASE_TARGETS:?Missing resolved kernel sources}" > release-targets.txt
trap 'rm -f -- release-targets.txt; rm -rf -- "$work"' EXIT
check_manifests | sort > "$work/expected"
check_tag
notes=${RELEASE_NOTES:-"ARM64 test build from $GITHUB_SHA. Packages are unsigned. Review device tests before use."}

if [[ $state == missing ]]; then
  gh release create "${options[@]}" --target "$GITHUB_SHA" --draft --prerelease \
    --title "Orange Pi 5 Plus · $TAG" --notes="$notes" ./*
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

edit=(--target "$GITHUB_SHA" --prerelease --draft=false)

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
echo "Published and verified immutable release $TAG."
