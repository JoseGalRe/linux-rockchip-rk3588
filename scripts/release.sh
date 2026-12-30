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

: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}"
# Pass this credential only to the policy endpoint, never to child processes by default.
export -n RELEASE_ADMIN_READ_TOKEN
repo="repos/$GITHUB_REPOSITORY"
targets=$(realpath "$(dirname "$0")/../packages/targets")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

check_tag() {
  local remote
  remote=$(gh api "$repo/git/ref/tags/$TAG" | jq -er '.object.sha')

  if [[ $remote != "$VERIFIED_TAG" ]]; then
    fail 'Release tag changed after verification.'
  fi
}

check_policy() {
  local enabled
  : "${RELEASE_ADMIN_READ_TOKEN:?Missing read-only repository administration token}"
  enabled=$(GH_TOKEN="$RELEASE_ADMIN_READ_TOKEN" gh api "$repo/immutable-releases" | jq -r '.enabled == true')

  if [[ $enabled != true ]]; then
    fail 'GitHub did not confirm immutable releases are enabled.'
  fi
}

read_release() {
  # The list includes drafts for writers. Never treat a failed lookup as a missing tag.
  gh api --paginate --slurp "$repo/releases?per_page=100" |
    jq -er --arg tag "$TAG" '
      def state:
        if .draft == true then "draft"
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
  local series name version commit digest archive manifest package revision

  for series in 6.1 6.12; do
    read -r _ _ name version commit digest < <(awk -v s="$series" '$1 == s' "$targets")
    archive="linux-rockchip-rk3588-$commit.tar.gz"
    manifest="SHA256SUMS-$series"

    if [[ ! -f $manifest || -L $manifest ]]; then
      fail "Missing regular file $manifest."
    fi

    package=$(awk -v prefix="$name-$version-" 'index($2, prefix) == 1 {print $2}' "$manifest")
    revision=${package#"$name-$version-"}
    revision=${revision%-aarch64.pkg.tar.zst}

    if [[ ! $revision =~ ^[1-9][0-9]*$ ]]; then
      fail "Invalid kernel package in $manifest."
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
}

verify_uploads() {
  if ! cmp -s "$work/expected" "$work/remote"; then
    fail "Incomplete or mismatched assets for $TAG ($state). Published assets require a new version."
  fi
}

if [[ ${1:-} == inspect ]]; then
  read_release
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

: "${VERIFIED_TAG:?}" "${GITHUB_SHA:?}"
read_release
check_tag
options=("$TAG" --repo "$GITHUB_REPOSITORY")

if [[ $state == published ]]; then
  # Rebuilds can differ. Compare GitHub's asset digests with the original manifests.
  mkdir "$work/published"
  cd "$work/published"
  gh release download "${options[@]}" --pattern SHA256SUMS-6.1 --pattern SHA256SUMS-6.12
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

if (( ${#files[@]} != 12 )); then
  fail 'Expected exactly twelve build assets.'
fi

for file in "${files[@]}"; do
  if [[ ! -s $file || ! -f $file || -L $file ]]; then
    fail 'Expected nonempty regular build assets.'
  fi
done

check_manifests | sort > "$work/expected"
check_policy
check_tag
notes=${RELEASE_NOTES:-"ARM64 test build from $GITHUB_SHA. Packages are unsigned. Review device tests before use."}

if [[ $state == missing ]]; then
  gh release create "${options[@]}" --verify-tag --draft --prerelease \
    --title "Orange Pi 5 Plus · $TAG" --notes="$notes" ./*
else
  # Do not mix an offline signing session or obsolete files into an unsigned release.
  cut -d ' ' -f3 "$work/remote" | sort > "$work/remote-names"
  printf '%s\n' "${files[@]}" | comm -23 "$work/remote-names" - > "$work/extra"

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
check_policy
check_tag
edit=(--prerelease --draft=false)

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
